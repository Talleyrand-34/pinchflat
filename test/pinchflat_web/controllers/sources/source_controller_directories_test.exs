defmodule PinchflatWeb.Sources.SourceControllerDirectoriesTest do
  use PinchflatWeb.ConnCase

  @media_root Application.compile_env(:pinchflat, :media_directory)

  setup do
    File.mkdir_p!(Path.join(@media_root, "PickerA/Nested"))
    File.mkdir_p!(Path.join(@media_root, "PickerB"))

    on_exit(fn ->
      File.rm_rf!(Path.join(@media_root, "PickerA"))
      File.rm_rf!(Path.join(@media_root, "PickerB"))
    end)

    :ok
  end

  describe "GET /sources/directories" do
    test "lists sub-directories under the downloads base", %{conn: conn} do
      resp = conn |> get(~p"/sources/directories") |> json_response(200)

      names = Enum.map(resp["dirs"], & &1["name"])
      assert "PickerA" in names
      assert "PickerB" in names
      assert resp["path"] == ""
    end

    test "navigates into a subdirectory with breadcrumbs", %{conn: conn} do
      resp = conn |> get(~p"/sources/directories?#{%{path: "PickerA"}}") |> json_response(200)

      assert resp["path"] == "PickerA"
      assert Enum.map(resp["dirs"], & &1["name"]) == ["Nested"]
      assert Enum.map(resp["breadcrumbs"], & &1["label"]) == ["downloads", "PickerA"]
    end

    test "confines traversal to the base (falls back to root)", %{conn: conn} do
      resp = conn |> get(~p"/sources/directories?#{%{path: "../../etc"}}") |> json_response(200)

      assert resp["path"] == ""
    end
  end
end
