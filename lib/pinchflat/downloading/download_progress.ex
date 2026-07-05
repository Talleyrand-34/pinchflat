defmodule Pinchflat.Downloading.DownloadProgress do
  @moduledoc """
  Live download-progress plumbing for the downloads dashboard.

  yt-dlp is asked to emit machine-readable progress lines (see `progress_template/0`) which are
  parsed here and broadcast on the `"download_progress"` PubSub topic, keyed by media_item_id.
  This is best-effort telemetry: if parsing fails or yt-dlp emits nothing, downloads still work
  and the dashboard falls back to a plain "downloading" state.
  """

  @topic "download_progress"

  # Marker so we can pick our progress lines out of arbitrary yt-dlp stdout/stderr.
  @marker "PFPROG"

  @doc "The PubSub topic dashboard LiveViews subscribe to for progress updates."
  def topic, do: @topic

  @doc """
  The `--progress-template` value passed to yt-dlp for the download action. Pipe-delimited and
  prefixed with a marker so it's unambiguous to parse: `PFPROG|<percent>|<speed>|<eta>`.
  """
  def progress_template do
    "download:#{@marker}|%(progress._percent_str)s|%(progress._speed_str)s|%(progress._eta_str)s"
  end

  @doc """
  Parses a single line of yt-dlp output. Returns `{:ok, map}` for a recognized progress line,
  `:error` otherwise.

  Returns {:ok, %{percent: float, speed: String.t(), eta: String.t()}} | :error
  """
  def parse_line(line) when is_binary(line) do
    case String.split(String.trim(line), "|") do
      [prefix, percent, speed, eta] ->
        if String.ends_with?(prefix, @marker) do
          case parse_percent(percent) do
            {:ok, pct} -> {:ok, %{percent: pct, speed: String.trim(speed), eta: String.trim(eta)}}
            :error -> :error
          end
        else
          :error
        end

      _ ->
        :error
    end
  end

  @doc """
  Broadcasts a progress update for a media item. `payload` should be the map returned by
  `parse_line/1`; the media_item_id is merged in.

  Returns :ok
  """
  def broadcast(media_item_id, payload) do
    PinchflatWeb.Endpoint.broadcast(@topic, "progress", Map.put(payload, :media_item_id, media_item_id))
  end

  # yt-dlp's `_percent_str` looks like " 42.3%" (may have leading spaces, NA, or ANSI). Extract
  # the numeric portion.
  defp parse_percent(str) do
    case Regex.run(~r/([\d.]+)\s*%/, str) do
      [_, num] ->
        case Float.parse(num) do
          {val, _} -> {:ok, val}
          :error -> :error
        end

      _ ->
        :error
    end
  end
end
