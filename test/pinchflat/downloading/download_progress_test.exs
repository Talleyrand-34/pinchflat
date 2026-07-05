defmodule Pinchflat.Downloading.DownloadProgressTest do
  use Pinchflat.DataCase

  alias Pinchflat.Downloading.DownloadProgress
  alias Pinchflat.Downloading.ProgressCollector

  describe "parse_line/1" do
    test "parses a well-formed progress line" do
      line = "PFPROG| 42.3%|1.20MiB/s|00:05"

      assert {:ok, %{percent: 42.3, speed: "1.20MiB/s", eta: "00:05"}} = DownloadProgress.parse_line(line)
    end

    test "handles leading yt-dlp noise before the marker" do
      assert {:ok, %{percent: 100.0}} = DownloadProgress.parse_line("[download] PFPROG|100%|5MiB/s|00:00")
    end

    test "returns :error for non-progress lines" do
      assert :error = DownloadProgress.parse_line("[download] Destination: foo.mp4")
      assert :error = DownloadProgress.parse_line("PFPROG|NA|NA|NA")
      assert :error = DownloadProgress.parse_line("")
    end
  end

  describe "ProgressCollector broadcasting" do
    setup do
      PinchflatWeb.Endpoint.subscribe(DownloadProgress.topic())
      :ok
    end

    test "broadcasts one progress event per complete line, keyed by media_item_id" do
      collector = ProgressCollector.new(42)

      collector = ProgressCollector.push(collector, "PFPROG| 10.0%|1MiB/s|00:09\nPFPROG| 20.0%|1MiB/s|00:08\n")

      assert_receive %Phoenix.Socket.Broadcast{
        topic: _,
        event: "progress",
        payload: %{media_item_id: 42, percent: 10.0}
      }

      assert_receive %Phoenix.Socket.Broadcast{event: "progress", payload: %{media_item_id: 42, percent: 20.0}}
      # buffer is empty after two complete lines
      assert collector.buffer == ""
    end

    test "buffers partial lines until they complete across chunks" do
      collector =
        ProgressCollector.new(7)
        |> ProgressCollector.push("PFPROG| 55.")

      # nothing broadcast yet - line is incomplete
      refute_receive %Phoenix.Socket.Broadcast{event: "progress"}, 50

      ProgressCollector.push(collector, "5%|2MiB/s|00:03\n")

      assert_receive %Phoenix.Socket.Broadcast{event: "progress", payload: %{media_item_id: 7, percent: 55.5}}
    end
  end
end
