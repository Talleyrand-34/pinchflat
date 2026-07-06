defmodule Pinchflat.Downloading.DownloadingHelpersTest do
  use Pinchflat.DataCase

  import Pinchflat.MediaFixtures
  import Pinchflat.SourcesFixtures
  import Pinchflat.ProfilesFixtures

  alias Pinchflat.Tasks
  alias Pinchflat.Downloading.DownloadingHelpers
  alias Pinchflat.Downloading.MediaDownloadWorker

  describe "enqueue_pending_download_tasks/1" do
    test "enqueues a job for each pending media item" do
      source = source_fixture()
      media_item = media_item_fixture(source_id: source.id, media_filepath: nil)

      assert :ok = DownloadingHelpers.enqueue_pending_download_tasks(source)

      assert_enqueued(worker: MediaDownloadWorker, args: %{"id" => media_item.id})
    end

    test "does not enqueue a job for media items with a filepath" do
      source = source_fixture()
      _media_item = media_item_fixture(source_id: source.id, media_filepath: "some/filepath.mp4")

      assert :ok = DownloadingHelpers.enqueue_pending_download_tasks(source)

      refute_enqueued(worker: MediaDownloadWorker)
    end

    test "attaches a task to each enqueued job" do
      source = source_fixture()
      media_item = media_item_fixture(source_id: source.id, media_filepath: nil)

      assert [] = Tasks.list_tasks_for(media_item)

      assert :ok = DownloadingHelpers.enqueue_pending_download_tasks(source)

      assert [_] = Tasks.list_tasks_for(media_item)
    end

    test "does not create a job if the source is set to not download" do
      source = source_fixture(download_media: false)

      assert :ok = DownloadingHelpers.enqueue_pending_download_tasks(source)

      refute_enqueued(worker: MediaDownloadWorker)
    end

    test "does not attach tasks if the source is set to not download" do
      source = source_fixture(download_media: false)
      media_item = media_item_fixture(source_id: source.id, media_filepath: nil)

      assert :ok = DownloadingHelpers.enqueue_pending_download_tasks(source)
      assert [] = Tasks.list_tasks_for(media_item)
    end

    test "can pass job options" do
      source = source_fixture()
      media_item = media_item_fixture(source_id: source.id, media_filepath: nil)

      assert :ok = DownloadingHelpers.enqueue_pending_download_tasks(source, priority: 1)

      assert_enqueued(worker: MediaDownloadWorker, args: %{"id" => media_item.id}, priority: 1)
    end
  end

  describe "executing_media_item_ids/0" do
    test "returns ids of media items with an executing download job" do
      source = source_fixture()
      media_item = media_item_fixture(source_id: source.id, media_filepath: nil)
      {:ok, task} = MediaDownloadWorker.kickoff_with_task(media_item)
      set_job_state(task.job_id, "executing")

      assert DownloadingHelpers.executing_media_item_ids() == [media_item.id]
    end

    test "ignores non-executing download jobs" do
      source = source_fixture()
      media_item = media_item_fixture(source_id: source.id, media_filepath: nil)
      {:ok, task} = MediaDownloadWorker.kickoff_with_task(media_item)
      set_job_state(task.job_id, "available")

      assert DownloadingHelpers.executing_media_item_ids() == []
    end
  end

  describe "enqueue_next_pending_download_tasks/3" do
    test "enqueues at most `limit` pending items and reports the count" do
      source = source_fixture()
      for _ <- 1..3, do: media_item_fixture(source_id: source.id, media_filepath: nil)

      assert {:ok, 2} = DownloadingHelpers.enqueue_next_pending_download_tasks(source, 2)

      assert length(all_enqueued(worker: MediaDownloadWorker)) == 2
    end

    test "enqueues with force so it works even when the source is stopped" do
      source = source_fixture(download_media: false)
      media_item = media_item_fixture(source_id: source.id, media_filepath: nil)

      assert {:ok, 1} = DownloadingHelpers.enqueue_next_pending_download_tasks(source, 5)

      assert_enqueued(worker: MediaDownloadWorker, args: %{"id" => media_item.id, "force" => true})
    end

    test "returns a zero count when there are no pending items" do
      source = source_fixture()
      _downloaded = media_item_fixture(source_id: source.id, media_filepath: "/video/a.mp4")

      assert {:ok, 0} = DownloadingHelpers.enqueue_next_pending_download_tasks(source, 5)
      refute_enqueued(worker: MediaDownloadWorker)
    end
  end

  describe "dequeue_pending_download_tasks/1" do
    test "deletes all pending tasks for a source's media items" do
      source = source_fixture()
      media_item = media_item_fixture(source_id: source.id, media_filepath: nil)

      DownloadingHelpers.enqueue_pending_download_tasks(source)
      assert_enqueued(worker: MediaDownloadWorker, args: %{"id" => media_item.id})

      assert :ok = DownloadingHelpers.dequeue_pending_download_tasks(source)

      refute_enqueued(worker: MediaDownloadWorker)
      assert [] = Tasks.list_tasks_for(media_item)
    end
  end

  describe "kickoff_download_if_pending/1" do
    setup do
      media_item = media_item_fixture(media_filepath: nil)

      {:ok, media_item: media_item}
    end

    test "enqueues a download job", %{media_item: media_item} do
      assert {:ok, _} = DownloadingHelpers.kickoff_download_if_pending(media_item)

      assert_enqueued(worker: MediaDownloadWorker, args: %{"id" => media_item.id})
    end

    test "creates and returns a download task record", %{media_item: media_item} do
      assert {:ok, task} = DownloadingHelpers.kickoff_download_if_pending(media_item)

      assert [found_task] = Tasks.list_tasks_for(media_item, "MediaDownloadWorker")
      assert task.id == found_task.id
    end

    test "does not enqueue a download job if the source does not allow it" do
      source = source_fixture(%{download_media: false})
      media_item = media_item_fixture(source_id: source.id, media_filepath: nil)

      assert {:error, :should_not_download} = DownloadingHelpers.kickoff_download_if_pending(media_item)

      refute_enqueued(worker: MediaDownloadWorker)
    end

    test "does not enqueue a download job if the media item does not match the format rules" do
      profile = media_profile_fixture(%{livestream_behaviour: :exclude})
      source = source_fixture(%{media_profile_id: profile.id})
      media_item = media_item_fixture(source_id: source.id, media_filepath: nil, livestream: true)

      assert {:error, :should_not_download} = DownloadingHelpers.kickoff_download_if_pending(media_item)

      refute_enqueued(worker: MediaDownloadWorker)
    end

    test "can pass job options" do
      media_item = media_item_fixture(media_filepath: nil)

      assert {:ok, _} = DownloadingHelpers.kickoff_download_if_pending(media_item, priority: 1)

      assert_enqueued(worker: MediaDownloadWorker, args: %{"id" => media_item.id}, priority: 1)
    end
  end

  describe "kickoff_redownload_for_existing_media/1" do
    test "enqueues a download job for each downloaded media item" do
      source = source_fixture()
      media_item = media_item_fixture(source_id: source.id, media_filepath: "some/filepath.mp4")

      assert [{:ok, _}] = DownloadingHelpers.kickoff_redownload_for_existing_media(source)

      assert_enqueued(worker: MediaDownloadWorker, args: %{"id" => media_item.id})
    end

    test "doesn't enqueue jobs for media that should be ignored" do
      source = source_fixture()
      other_source = source_fixture()
      _not_downloaded = media_item_fixture(source_id: source.id, media_filepath: nil)
      _other_source = media_item_fixture(source_id: other_source.id, media_filepath: "some/filepath.mp4")

      _download_prevented =
        media_item_fixture(source_id: source.id, media_filepath: "some/filepath.mp4", prevent_download: true)

      assert [] = DownloadingHelpers.kickoff_redownload_for_existing_media(source)

      refute_enqueued(worker: MediaDownloadWorker)
    end
  end

  describe "retry_errored_downloads_for/1" do
    test "enqueues forced jobs only for errored, undownloaded, non-prevented items" do
      source = source_fixture()
      errored = media_item_fixture(source_id: source.id, media_filepath: nil, last_error: "boom")
      _clean = media_item_fixture(source_id: source.id, media_filepath: nil, last_error: nil)
      _downloaded = media_item_fixture(source_id: source.id, media_filepath: "/v/a.mp4", last_error: "boom")

      _prevented =
        media_item_fixture(source_id: source.id, media_filepath: nil, last_error: "boom", prevent_download: true)

      assert {:ok, 1} = DownloadingHelpers.retry_errored_downloads_for(source)

      assert_enqueued(worker: MediaDownloadWorker, args: %{"id" => errored.id, "force" => true})
    end
  end

  describe "retry_download/1" do
    test "enqueues a forced job for the given media item" do
      source = source_fixture()
      media_item = media_item_fixture(source_id: source.id, media_filepath: nil, last_error: "boom")

      assert {:ok, _task} = DownloadingHelpers.retry_download(media_item)

      assert_enqueued(worker: MediaDownloadWorker, args: %{"id" => media_item.id, "force" => true})
    end
  end

  defp set_job_state(job_id, state) do
    Oban.Job
    |> where([j], j.id == ^job_id)
    |> Repo.update_all(set: [state: state])
  end
end
