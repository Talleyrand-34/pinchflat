defmodule Pinchflat.Media.StorageMigrationTest do
  use Pinchflat.DataCase

  import Pinchflat.MediaFixtures
  import Pinchflat.SourcesFixtures

  alias Pinchflat.Repo
  alias Pinchflat.Media.MediaItem
  alias Pinchflat.Media.StorageMigration

  setup do
    base = Path.join(System.tmp_dir!(), "pf_migrate_#{System.unique_integer([:positive])}")
    from = Path.join(base, "old")
    to = Path.join(base, "new")

    on_exit(fn -> File.rm_rf!(base) end)

    %{from: from, to: to}
  end

  defp write!(path, contents) do
    path |> Path.dirname() |> File.mkdir_p!()
    File.write!(path, contents)
    path
  end

  describe "migrate_source_files/3" do
    test "moves every filepath kind and rewrites the columns", %{from: from, to: to} do
      source = source_fixture()

      media = write!(Path.join([from, "Channel", "video.mp4"]), "video-bytes")
      thumb = write!(Path.join([from, "Channel", "video-thumb.jpg"]), "thumb-bytes")
      sub = write!(Path.join([from, "Channel", "video.en.vtt"]), "sub-bytes")

      item =
        media_item_fixture(
          source_id: source.id,
          media_filepath: media,
          thumbnail_filepath: thumb,
          subtitle_filepaths: [["en", sub]]
        )

      assert :ok = StorageMigration.migrate_source_files(source, from, to)

      reloaded = Repo.get!(MediaItem, item.id)

      assert reloaded.media_filepath == Path.join([to, "Channel", "video.mp4"])
      assert reloaded.thumbnail_filepath == Path.join([to, "Channel", "video-thumb.jpg"])
      assert reloaded.subtitle_filepaths == [["en", Path.join([to, "Channel", "video.en.vtt"])]]

      # Files physically moved (new exists, old gone), contents intact.
      assert File.read!(reloaded.media_filepath) == "video-bytes"
      refute File.exists?(media)
    end

    test "leaves files that live outside the old base untouched", %{from: from, to: to} do
      source = source_fixture()
      elsewhere = write!(Path.join(System.tmp_dir!(), "pf_outside_#{System.unique_integer([:positive])}.mp4"), "x")
      item = media_item_fixture(source_id: source.id, media_filepath: elsewhere)

      assert :ok = StorageMigration.migrate_source_files(source, from, to)

      reloaded = Repo.get!(MediaItem, item.id)
      assert reloaded.media_filepath == elsewhere
      assert File.exists?(elsewhere)

      File.rm!(elsewhere)
    end

    test "is a no-op when from and to are the same", %{from: from} do
      source = source_fixture()
      media = write!(Path.join([from, "video.mp4"]), "bytes")
      item = media_item_fixture(source_id: source.id, media_filepath: media)

      assert :ok = StorageMigration.migrate_source_files(source, from, from)

      assert Repo.get!(MediaItem, item.id).media_filepath == media
      assert File.exists?(media)
    end
  end
end
