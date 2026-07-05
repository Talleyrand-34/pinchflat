defmodule Pinchflat.Downloading.ProgressCollector do
  @moduledoc """
  A `Collectable` used as the `:into` target of the yt-dlp download command. It buffers streamed
  stdout chunks into whole lines and broadcasts any recognized progress line (via
  `Pinchflat.Downloading.DownloadProgress`) for the given media item, in real time.

  Because it's the `:into` target, `System.cmd/3` returns this struct's accumulated buffer as the
  command "output" — but the command's real JSON result is written to a file via `--print-to-file`,
  so nothing here affects the download result. It's purely a progress tap.
  """

  alias Pinchflat.Downloading.DownloadProgress

  defstruct media_item_id: nil, buffer: ""

  @doc "Convenience constructor for the `:into` target."
  def new(media_item_id), do: %__MODULE__{media_item_id: media_item_id}

  @doc """
  Feeds a chunk of output through the collector, broadcasting any complete progress lines and
  returning the collector with unterminated remainder buffered. Exposed for testing and reused by
  the Collectable implementation.
  """
  def push(%__MODULE__{buffer: buffer} = collector, chunk) when is_binary(chunk) do
    {complete, remainder} = split_lines(buffer <> chunk)
    Enum.each(complete, &maybe_broadcast(collector.media_item_id, &1))

    %{collector | buffer: remainder}
  end

  defp split_lines(data) do
    parts = String.split(data, ~r/\r\n|\r|\n/)
    {complete, [remainder]} = Enum.split(parts, -1)
    {complete, remainder}
  end

  defp maybe_broadcast(media_item_id, line) do
    case DownloadProgress.parse_line(line) do
      {:ok, payload} -> DownloadProgress.broadcast(media_item_id, payload)
      :error -> :noop
    end
  end

  defimpl Collectable do
    alias Pinchflat.Downloading.ProgressCollector

    def into(collector) do
      collector_fun = fn
        acc, {:cont, chunk} -> ProgressCollector.push(acc, chunk)
        acc, :done -> acc
        _acc, :halt -> :ok
      end

      {collector, collector_fun}
    end
  end
end
