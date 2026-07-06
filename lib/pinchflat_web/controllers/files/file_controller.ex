defmodule PinchflatWeb.Files.FileController do
  use PinchflatWeb, :controller

  alias Pinchflat.Media.FileBrowser

  def index(conn, _params) do
    render(conn, :index)
  end

  @doc """
  Serves a file from within the media root for download/preview. The path is confined to the root
  and must be a regular file (see `FileBrowser.resolve_file/1`).
  """
  def download(conn, %{"path" => path}) do
    case FileBrowser.resolve_file(path) do
      {:ok, abs} ->
        conn
        |> put_resp_content_type(MIME.from_path(abs))
        |> send_file(200, abs)

      {:error, _reason} ->
        conn |> put_status(:not_found) |> text("Not found")
    end
  end

  def download(conn, _params), do: conn |> put_status(:bad_request) |> text("Missing path")
end
