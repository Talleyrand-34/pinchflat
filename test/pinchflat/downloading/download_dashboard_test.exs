defmodule Pinchflat.Downloading.DownloadDashboardTest do
  use Pinchflat.DataCase

  alias Pinchflat.Downloading.DownloadDashboard

  import Pinchflat.MediaFixtures
  import Pinchflat.SourcesFixtures

  setup do
    source = source_fixture()

    # 2 downloaded (on disk, with sizes)
    _dl1 = media_item_fixture(source_id: source.id, media_filepath: "/video/a.mp4", media_size_bytes: 100)
    _dl2 = media_item_fixture(source_id: source.id, media_filepath: "/video/b.mp4", media_size_bytes: 250)
    # 3 pending (undownloaded, no error, not prevented)
    for _ <- 1..3, do: media_item_fixture(source_id: source.id, media_filepath: nil)
    # 1 errored (undownloaded, has last_error)
    _err = media_item_fixture(source_id: source.id, media_filepath: nil, last_error: "boom")
    # 1 ignored (undownloaded, prevent_download)
    _ign = media_item_fixture(source_id: source.id, media_filepath: nil, prevent_download: true)

    %{source: source}
  end

  describe "global_stats/0" do
    test "counts downloaded, size, and pending (excluding errored)" do
      stats = DownloadDashboard.global_stats()

      assert stats.downloaded_count == 2
      assert stats.size_bytes == 350
      # 3 clean pending; errored + ignored excluded
      assert stats.pending_count == 3
    end
  end

  describe "list_source_stats/0" do
    test "returns per-source non-overlapping bucket counts and size", %{source: source} do
      row = Enum.find(DownloadDashboard.list_source_stats(), &(&1.id == source.id))

      assert row.downloaded_count == 2
      assert row.pending_count == 3
      assert row.error_count == 1
      assert row.ignored_count == 1
      assert row.media_size_bytes == 350
      assert row.media_profile.id == source.media_profile_id
    end

    test "excludes sources marked for deletion" do
      deleted = source_fixture(marked_for_deletion_at: DateTime.utc_now())

      ids = Enum.map(DownloadDashboard.list_source_stats(), & &1.id)
      refute deleted.id in ids
    end
  end
end
