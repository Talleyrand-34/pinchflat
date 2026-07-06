defmodule Pinchflat.Downloading.DownloadWatchdogWorkerTest do
  use Pinchflat.DataCase

  import Pinchflat.MediaFixtures

  alias Pinchflat.Repo
  alias Pinchflat.Downloading.DownloadWatchdogWorker
  alias Pinchflat.Downloading.MediaDownloadWorker

  defp insert_executing_job(media_item_id, attempted_at) do
    %Oban.Job{
      worker: Oban.Worker.to_string(MediaDownloadWorker),
      queue: "media_fetching",
      state: "executing",
      args: %{"id" => media_item_id},
      attempted_at: attempted_at
    }
    |> Repo.insert!()
  end

  test "flags a freeze when a download job has been executing past the stall threshold" do
    media_item = media_item_fixture(media_filepath: nil)
    insert_executing_job(media_item.id, DateTime.add(DateTime.utc_now(), -10 * 60, :second))

    assert {:frozen, [stalled]} = DownloadWatchdogWorker.frozen_download_analysis()
    assert stalled.media_item_id == media_item.id
    # perform swallows the result and always returns :ok
    assert :ok = DownloadWatchdogWorker.perform(%Oban.Job{args: %{}})
  end

  test "reports :ok when nothing has stalled" do
    media_item = media_item_fixture(media_filepath: nil)
    insert_executing_job(media_item.id, DateTime.utc_now())

    assert :ok = DownloadWatchdogWorker.frozen_download_analysis()
  end
end
