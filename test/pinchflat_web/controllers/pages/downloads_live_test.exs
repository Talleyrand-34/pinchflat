defmodule PinchflatWeb.Pages.DownloadsLiveTest do
  use PinchflatWeb.ConnCase

  import Phoenix.LiveViewTest
  import Pinchflat.MediaFixtures
  import Pinchflat.SourcesFixtures

  alias Pinchflat.Settings
  alias Pinchflat.Sources
  alias Pinchflat.Pages.DownloadsLive
  alias Pinchflat.Downloading.MediaDownloadWorker

  defmodule ObanStub do
    def pause_queue(_opts), do: :ok
    def resume_queue(_opts), do: :ok
    def scale_queue(_opts), do: :ok
  end

  setup do
    # Stub Oban so pause/scale don't hit the manual-mode queue.
    Application.put_env(:pinchflat, :oban_module, ObanStub)
    on_exit(fn -> Application.delete_env(:pinchflat, :oban_module) end)
    :ok
  end

  describe "initial rendering" do
    test "renders the dashboard shell", %{conn: conn} do
      {:ok, _view, html} = live_isolated(conn, DownloadsLive, session: %{})

      assert html =~ "Videos on disk"
      assert html =~ "In download queue"
      assert html =~ "parallel threads"
    end

    test "lists sources with their names", %{conn: conn} do
      source = source_fixture(custom_name: "My Cool Channel")
      _mi = media_item_fixture(source_id: source.id, media_filepath: nil)

      {:ok, _view, html} = live_isolated(conn, DownloadsLive, session: %{})

      assert html =~ "My Cool Channel"
    end
  end

  describe "per-source controls" do
    test "toggling a source flips download_media", %{conn: conn} do
      source = source_fixture(download_media: true)
      {:ok, view, _html} = live_isolated(conn, DownloadsLive, session: %{})

      view |> element("button[phx-value-id='#{source.id}'][phx-click='toggle_source']") |> render_click()

      assert Sources.get_source!(source.id).download_media == false
    end

    test "request more enqueues download jobs for pending items", %{conn: conn} do
      source = source_fixture()
      media_item = media_item_fixture(source_id: source.id, media_filepath: nil)
      {:ok, view, _html} = live_isolated(conn, DownloadsLive, session: %{})

      render_submit(element(view, "#request-more-#{source.id}"), %{source_id: source.id, amount: 5})

      assert_enqueued(worker: MediaDownloadWorker, args: %{"id" => media_item.id, "force" => true})
    end
  end

  describe "global controls" do
    test "pause all persists the paused flag", %{conn: conn} do
      {:ok, view, _html} = live_isolated(conn, DownloadsLive, session: %{})

      view |> element("button[phx-click='toggle_pause']") |> render_click()

      assert Settings.get!(:downloads_paused) == true
    end

    test "increasing concurrency persists the new value", %{conn: conn} do
      Settings.set(download_concurrency: 2)
      {:ok, view, _html} = live_isolated(conn, DownloadsLive, session: %{})

      view |> element("button[phx-click='concurrency'][phx-value-dir='inc']") |> render_click()

      assert Settings.get!(:download_concurrency) == 3
    end
  end
end
