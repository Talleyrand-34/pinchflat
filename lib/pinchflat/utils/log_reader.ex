defmodule Pinchflat.Utils.LogReader do
  @moduledoc """
  Reads and parses the tail of the application log file for the Logs console.

  The log file is only written in environments configured with a file logger backend (production
  via `:log_path`). When no file is configured/present this returns an empty list, which the UI
  surfaces as a "No log lines" empty state.
  """

  # Only read the last chunk of the file so a large log doesn't blow up memory.
  @tail_bytes 131_072

  @doc "Path to the configured log file, or nil."
  def log_path, do: Application.get_env(:pinchflat, :log_path)

  @doc """
  Returns up to the last `n` parsed log lines (oldest first). Each: `%{level, time, message, raw}`.
  """
  def tail(n \\ 250) do
    path = log_path()

    if is_binary(path) and File.exists?(path) do
      path |> read_tail_bytes() |> String.split("\n", trim: true) |> Enum.take(-n) |> Enum.map(&parse_line/1)
    else
      []
    end
  end

  defp read_tail_bytes(path) do
    with {:ok, %File.Stat{size: size}} <- File.stat(path),
         {:ok, io} <- File.open(path, [:read, :binary]) do
      start = max(0, size - @tail_bytes)
      {:ok, data} = :file.pread(io, start, size - start)
      File.close(io)
      data
    else
      _ -> ""
    end
  end

  @doc "Parses one raw log line into `%{level, time, message, raw}`."
  def parse_line(line) do
    %{level: parse_level(line), time: parse_time(line), message: parse_message(line), raw: line}
  end

  defp parse_level(line) do
    cond do
      String.contains?(line, "[error]") -> :error
      String.contains?(line, "[warning]") or String.contains?(line, "[warn]") -> :warn
      String.contains?(line, "[info]") or String.contains?(line, "[notice]") -> :info
      true -> :debug
    end
  end

  defp parse_time(line) do
    case Regex.run(~r/(\d{2}:\d{2}:\d{2})/, line) do
      [_, t] -> t
      _ -> ""
    end
  end

  # Strip the leading timestamp + `[level]` marker (and an optional `| ` separator) to get the message.
  defp parse_message(line) do
    case String.split(line, ~r/\[(debug|info|notice|warning|warn|error)\]\s*\|?\s*/, parts: 2) do
      [_prefix, msg] -> msg
      _ -> line
    end
  end
end
