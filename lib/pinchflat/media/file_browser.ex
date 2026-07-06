defmodule Pinchflat.Media.FileBrowser do
  @moduledoc """
  Read-only browsing of the media (downloads) directory for the Files page.

  Security: this is the only place in the app that turns user-supplied path input into filesystem
  access, so every path funnels through `safe_resolve/1`, which lexically confines the result to the
  media root (blocking `../` traversal). Symlinks are never listed, navigated, or served, so a
  symlink inside the root cannot be used to escape it.
  """

  @doc "The media/downloads root directory."
  def root, do: Application.get_env(:pinchflat, :media_directory)

  @doc """
  Resolves a user-supplied relative path against the media root, confined to the root.

  Returns {:ok, absolute_path} | {:error, :unsafe}
  """
  def safe_resolve(rel_path) do
    root = Path.expand(root())

    candidate =
      rel_path
      |> to_string()
      |> String.trim_leading("/")
      |> then(&Path.join(root, &1))
      |> Path.expand()

    if candidate == root or String.starts_with?(candidate, root <> "/") do
      {:ok, candidate}
    else
      {:error, :unsafe}
    end
  end

  @doc """
  Lists a directory (relative to the media root). Directories first, then files, each alphabetical.
  Symlinks are omitted. Entries: `%{name, rel_path, type: :dir | :file, size, mtime}`.

  Returns {:ok, %{rel_path, breadcrumbs, entries}} | {:error, :unsafe | :not_found | :not_a_directory}
  """
  def list(rel_path \\ "") do
    with {:ok, abs} <- safe_resolve(rel_path),
         {:dir, true} <- {:dir, File.dir?(abs)},
         {:ok, names} <- File.ls(abs) do
      entries =
        names
        |> Enum.map(&entry(abs, rel_path, &1))
        |> Enum.reject(&is_nil/1)
        |> Enum.sort_by(&{&1.type != :dir, String.downcase(&1.name)})

      {:ok, %{rel_path: normalize(rel_path), breadcrumbs: breadcrumbs(rel_path), entries: entries}}
    else
      {:error, :unsafe} -> {:error, :unsafe}
      {:dir, false} -> {:error, :not_a_directory}
      {:error, :enoent} -> {:error, :not_found}
      {:error, _} = err -> err
    end
  end

  @doc """
  Resolves a path for download/serving: it must be safe AND a regular file (not a dir or symlink).

  Returns {:ok, absolute_path} | {:error, :unsafe | :not_found}
  """
  def resolve_file(rel_path) do
    with {:ok, abs} <- safe_resolve(rel_path),
         {:ok, %File.Stat{type: :regular}} <- File.lstat(abs) do
      {:ok, abs}
    else
      {:error, :unsafe} -> {:error, :unsafe}
      _ -> {:error, :not_found}
    end
  end

  defp entry(abs, rel_path, name) do
    full = Path.join(abs, name)
    child_rel = normalize(Path.join(normalize(rel_path), name))

    case File.lstat(full) do
      # Never surface symlinks — prevents using them to escape the root.
      {:ok, %File.Stat{type: :symlink}} ->
        nil

      {:ok, %File.Stat{type: :directory, mtime: mtime}} ->
        %{name: name, rel_path: child_rel, type: :dir, size: nil, mtime: mtime}

      {:ok, %File.Stat{type: :regular, size: size, mtime: mtime}} ->
        %{name: name, rel_path: child_rel, type: :file, size: size, mtime: mtime}

      _ ->
        nil
    end
  end

  # Normalizes a relative path to "" (root) or "a/b" with no leading/trailing slashes.
  defp normalize(rel_path) do
    rel_path
    |> to_string()
    |> String.trim_leading("/")
    |> String.trim_trailing("/")
    |> case do
      "." -> ""
      other -> other
    end
  end

  # Builds breadcrumbs from root to the current dir. Each: %{label, rel_path}.
  defp breadcrumbs(rel_path) do
    segments =
      rel_path
      |> normalize()
      |> case do
        "" -> []
        p -> String.split(p, "/")
      end

    {crumbs, _} =
      Enum.map_reduce(segments, "", fn seg, acc ->
        rel = normalize(Path.join(acc, seg))
        {%{label: seg, rel_path: rel}, rel}
      end)

    [%{label: "downloads", rel_path: ""} | crumbs]
  end
end
