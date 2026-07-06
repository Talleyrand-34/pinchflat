defmodule Pinchflat.Downloading.QueueControls do
  @moduledoc """
  Runtime control of the media-download Oban queue for the downloads dashboard.

  Wraps `Oban.pause_queue/1`, `Oban.resume_queue/1`, and `Oban.scale_queue/1` for the
  `:media_fetching` queue and persists the corresponding values to `Settings` so they survive
  restarts (re-applied on boot by `Pinchflat.Boot.PostBootStartupTasks`).

  NOTE: the `:media_fetching` queue also carries `MediaQualityUpgradeWorker`, so pausing here
  also holds the daily quality-upgrade jobs. This is acceptable and surfaced in the UI copy.
  """

  require Logger
  import Ecto.Query, warn: false

  alias Pinchflat.Settings
  alias Pinchflat.Downloading.MediaDownloadWorker

  @queue :media_fetching
  @min_concurrency 1
  # Oban states a download job can be in before it reaches a terminal state.
  @active_states ~w(available scheduled executing retryable)

  @doc "The Oban queue the dashboard controls."
  def queue, do: @queue

  @doc "Allowed concurrency bounds, as {min, max}. There is no maximum (`:infinity`)."
  def concurrency_bounds, do: {@min_concurrency, :infinity}

  @doc """
  Pauses all downloads (holds the media_fetching queue). In-flight jobs finish; nothing new
  starts. Persists `downloads_paused: true`.

  Returns :ok
  """
  def pause do
    :ok = oban().pause_queue(queue: @queue)
    {:ok, _} = Settings.set(downloads_paused: true)
    :ok
  end

  @doc """
  Resumes all downloads. Persists `downloads_paused: false`.

  Returns :ok
  """
  def resume do
    :ok = oban().resume_queue(queue: @queue)
    {:ok, _} = Settings.set(downloads_paused: false)
    :ok
  end

  @doc """
  Sets the parallel-download concurrency (clamped to the allowed bounds), applying it live via
  `Oban.scale_queue/1` and persisting `download_concurrency`.

  Returns {:ok, applied_value}
  """
  def set_concurrency(n) when is_integer(n) do
    clamped = max(n, @min_concurrency)
    :ok = oban().scale_queue(queue: @queue, limit: clamped)
    {:ok, _} = Settings.set(download_concurrency: clamped)
    {:ok, clamped}
  end

  @doc """
  Stops all downloads NOW by cancelling every non-terminal download job (queued, scheduled,
  executing, retryable). Unlike `pause/0`, this also cancels in-flight downloads instead of letting
  them finish. Media items are untouched and can be re-queued later.

  Returns {:ok, cancelled_count}
  """
  def stop_all do
    {:ok, cancel_active_download_jobs()}
  end

  @doc """
  Hard-resets a wedged download engine: cancels every non-terminal download job (clearing any
  orphaned "executing" jobs left by a restart that fill the queue), then re-initializes the queue
  producer (pause→resume) and re-applies the concurrency limit so downloads start flowing again.

  Use this when downloads appear frozen. Returns {:ok, cancelled_count}
  """
  def hard_reset do
    count = cancel_active_download_jobs()

    # Re-initialize the queue producer to drop any stale executing-slot tracking, then resume.
    :ok = oban().pause_queue(queue: @queue)
    :ok = oban().resume_queue(queue: @queue)
    {:ok, _} = Settings.set(downloads_paused: false)
    {:ok, _} = set_concurrency(current_concurrency())

    Logger.warning("[queue_controls] Hard reset downloads: cancelled #{count} job(s) and restarted the engine")
    {:ok, count}
  end

  defp cancel_active_download_jobs do
    worker = Oban.Worker.to_string(MediaDownloadWorker)
    query = from(j in Oban.Job, where: j.worker == ^worker and j.state in @active_states)

    case oban().cancel_all_jobs(query) do
      {:ok, count} when is_integer(count) -> count
      count when is_integer(count) -> count
      _ -> 0
    end
  end

  @doc """
  Re-applies persisted queue state on boot. Seeds `download_concurrency` from the env-configured
  queue limit when it hasn't been set yet, then applies concurrency + pause state to Oban.

  Returns :ok
  """
  def apply_persisted_state do
    concurrency = Settings.get!(:download_concurrency) || env_configured_limit()
    {:ok, _} = set_concurrency(concurrency)

    if Settings.get!(:downloads_paused), do: pause(), else: resume()

    :ok
  end

  @doc """
  The effective current concurrency: the persisted value, or the env-configured limit when unset.

  Returns integer()
  """
  def current_concurrency do
    Settings.get!(:download_concurrency) || env_configured_limit()
  end

  @doc """
  The media_fetching queue limit configured via env/config at boot. Falls back to the min
  concurrency if the queue isn't configured (e.g. the test env doesn't define `queues`).
  """
  def env_configured_limit do
    :pinchflat
    |> Application.get_env(Oban, [])
    |> Keyword.get(:queues, [])
    |> Keyword.get(@queue, @min_concurrency)
  end

  defp oban, do: Application.get_env(:pinchflat, :oban_module, Oban)
end
