defmodule Pinchflat.Media.StorageMigration do
  @moduledoc """
  Moves a source's existing on-disk files when its `media_storage_directory` changes.

  Files are relocated folder-agnostically: each file's path relative to the OLD base directory is
  preserved under the NEW base directory (so `<old>/Channel/video.mp4` becomes
  `<new>/Channel/video.mp4`). Each move is copy-verify-delete via `FilesystemUtils.mv_p!/2` (safe
  across filesystems), and each media item's filepath columns are updated in its own transaction so
  a mid-run failure leaves a consistent, re-runnable partial state.

  Files that don't live under the old base directory are left untouched.
  """

  use Pinchflat.Media.MediaQuery

  alias Pinchflat.Repo
  alias Pinchflat.Media
  alias Pinchflat.Sources.Source
  alias Pinchflat.Media.MediaItem
  alias Pinchflat.Utils.FilesystemUtils

  @doc """
  Relocates every file for the given source from `from_directory` to `to_directory`.

  Returns :ok
  """
  def migrate_source_files(%Source{} = source, from_directory, to_directory) do
    from = Path.expand(from_directory)
    to = Path.expand(to_directory)

    if from == to do
      :ok
    else
      MediaQuery.new()
      |> where(^MediaQuery.for_source(source))
      |> Repo.all()
      |> Enum.each(&migrate_media_item(&1, from, to))
    end
  end

  defp migrate_media_item(%MediaItem{} = media_item, from, to) do
    non_subtitle_keys = MediaItem.filepath_attributes() -- [:subtitle_filepaths]

    non_subtitle_changes =
      Map.new(non_subtitle_keys, fn key ->
        {key, relocate(Map.get(media_item, key), from, to)}
      end)

    subtitle_changes =
      Enum.map(media_item.subtitle_filepaths, fn [lang, path] -> [lang, relocate(path, from, to)] end)

    changes = Map.put(non_subtitle_changes, :subtitle_filepaths, subtitle_changes)

    Media.update_media_item(media_item, changes)
  end

  # Moves a single file under the new base, returning its new path. Files already outside the old
  # base (or nil) are returned unchanged.
  defp relocate(nil, _from, _to), do: nil

  defp relocate(path, from, to) do
    expanded = Path.expand(path)

    if under?(expanded, from) do
      new_path = Path.join(to, Path.relative_to(expanded, from))
      FilesystemUtils.mv_p!(expanded, new_path)
      new_path
    else
      path
    end
  end

  defp under?(path, dir), do: path == dir or String.starts_with?(path, dir <> "/")
end
