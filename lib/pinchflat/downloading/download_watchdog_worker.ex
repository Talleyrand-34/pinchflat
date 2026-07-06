defmodule Pinchflat.Downloading.DownloadWatchdogWorker do
  @moduledoc """
  Periodic watchdog that detects a frozen download engine and prints an analysis to the log.

  Downloads can wedge when jobs are orphaned by a restart (they stay `executing` in the DB with no
  running process, filling the queue), when a yt-dlp child hangs, or when YouTube starts returning
  429s. This worker runs on a cron and, if any download job has been `executing` past the stall
  threshold with nothing completing, logs a structured analysis so the freeze is visible in the Logs
  page / journal. It never changes state — recovery is the user's call (the "Hard reset downloads"
  button on the dashboard).
  """

  use Oban.Worker, queue: :local_data, tags: ["downloads", "watchdog"]

  require Logger
  import Ecto.Query, warn: false

  alias Pinchflat.Repo
  alias Pinchflat.Media.MediaItem
  alias Pinchflat.Downloading.MediaDownloadWorker

  # A download job executing longer than this with nothing else completing is treated as stalled.
  @stall_minutes 5

  @impl Oban.Worker
  def perform(_job) do
    case frozen_download_analysis() do
      {:frozen, stalled} -> log_analysis(stalled)
      :ok -> :ok
    end

    :ok
  end

  @doc """
  Returns `{:frozen, [stalled_job, ...]}` when one or more download jobs have been `executing` past
  the stall threshold, otherwise `:ok`. Each stalled entry: `%{id, attempted_at, media_item_id}`.
  """
  def frozen_download_analysis do
    worker = Oban.Worker.to_string(MediaDownloadWorker)
    cutoff = DateTime.add(DateTime.utc_now(), -@stall_minutes * 60, :second)

    stalled =
      Repo.all(
        from(j in Oban.Job,
          where: j.worker == ^worker and j.state == "executing" and j.attempted_at < ^cutoff,
          order_by: [asc: j.attempted_at],
          select: %{id: j.id, attempted_at: j.attempted_at, media_item_id: j.args["id"]}
        )
      )

    if stalled == [], do: :ok, else: {:frozen, stalled}
  end

  defp log_analysis(stalled) do
    now = DateTime.utc_now()

    lines =
      Enum.map(stalled, fn j ->
        minutes = div(DateTime.diff(now, j.attempted_at, :second), 60)

        "  - job ##{j.id} · media_item ##{j.media_item_id} (#{media_title(j.media_item_id)}) · executing for #{minutes}m"
      end)

    Logger.warning("""
    [download-watchdog] Downloads appear FROZEN: #{length(stalled)} job(s) have been executing for over #{@stall_minutes}m with nothing completing.
    Likely causes: orphaned jobs left by a restart (executing with no process), a wedged yt-dlp child, or YouTube 429 rate-limiting.
    Fix: use "Hard reset downloads" on the Downloads page to clear stuck jobs and restart the engine.
    Stalled jobs:
    #{Enum.join(lines, "\n")}
    """)
  end

  defp media_title(nil), do: "?"

  defp media_title(media_item_id) do
    case Repo.get(MediaItem, media_item_id) do
      %MediaItem{title: title} when is_binary(title) -> title
      _ -> "?"
    end
  end
end
