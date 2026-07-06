defmodule Pinchflat.Media.FileBrowserTest do
  use ExUnit.Case, async: false

  alias Pinchflat.Media.FileBrowser

  setup do
    # Work inside a unique subdir of the configured media root.
    base = Path.join(FileBrowser.root(), "browser_test_#{:rand.uniform(1_000_000)}")
    File.mkdir_p!(Path.join(base, "Channel A"))
    File.write!(Path.join([base, "Channel A", "video.mp4"]), "x")
    File.mkdir_p!(Path.join(base, "Channel B"))
    File.write!(Path.join(base, "top.txt"), "hi")

    rel = Path.relative_to(base, FileBrowser.root())
    on_exit(fn -> File.rm_rf!(base) end)
    %{base: base, rel: rel}
  end

  describe "safe_resolve/1 (path traversal guard)" do
    test "resolves a normal relative path within root", %{rel: rel} do
      assert {:ok, abs} = FileBrowser.safe_resolve(rel)
      assert String.starts_with?(abs, Path.expand(FileBrowser.root()))
    end

    test "rejects ../ escapes" do
      assert {:error, :unsafe} = FileBrowser.safe_resolve("../../etc/passwd")
      assert {:error, :unsafe} = FileBrowser.safe_resolve("a/../../..")
    end

    test "treats absolute-looking input as relative to root (no escape)" do
      assert {:ok, abs} = FileBrowser.safe_resolve("/etc/passwd")
      assert String.starts_with?(abs, Path.expand(FileBrowser.root()) <> "/")
      refute abs == "/etc/passwd"
    end

    test "internal ../ that stays within root is allowed", %{rel: rel} do
      assert {:ok, _} = FileBrowser.safe_resolve("#{rel}/Channel A/../Channel B")
    end
  end

  describe "list/1" do
    test "lists directories first then files, with metadata", %{rel: rel} do
      assert {:ok, %{entries: entries, breadcrumbs: crumbs}} = FileBrowser.list(rel)

      names = Enum.map(entries, & &1.name)
      assert names == ["Channel A", "Channel B", "top.txt"]

      assert Enum.at(entries, 0).type == :dir
      assert List.last(entries).type == :file
      assert List.last(entries).size == 2

      assert hd(crumbs) == %{label: "downloads", rel_path: ""}
    end

    test "omits symlinks", %{base: base, rel: rel} do
      File.ln_s!("/etc", Path.join(base, "escape_link"))

      assert {:ok, %{entries: entries}} = FileBrowser.list(rel)
      refute Enum.any?(entries, &(&1.name == "escape_link"))
    end

    test "rejects traversal and missing dirs" do
      assert {:error, :unsafe} = FileBrowser.list("../../")
      assert {:error, _} = FileBrowser.list("does/not/exist")
    end
  end

  describe "resolve_file/1" do
    test "resolves a regular file", %{rel: rel} do
      assert {:ok, _abs} = FileBrowser.resolve_file("#{rel}/top.txt")
    end

    test "rejects directories and traversal", %{rel: rel} do
      assert {:error, :not_found} = FileBrowser.resolve_file("#{rel}/Channel A")
      assert {:error, :unsafe} = FileBrowser.resolve_file("../../etc/passwd")
    end
  end
end
