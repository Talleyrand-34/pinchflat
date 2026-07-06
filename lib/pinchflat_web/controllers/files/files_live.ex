defmodule PinchflatWeb.Files.FilesLive do
  use PinchflatWeb, :live_view

  alias Pinchflat.Media.FileBrowser

  @empty %{rel_path: "", breadcrumbs: [%{label: "downloads", rel_path: ""}], entries: []}

  def mount(_params, _session, socket) do
    {:ok, load(socket, "")}
  end

  def handle_event("navigate", %{"path" => path}, socket) do
    {:noreply, load(socket, path)}
  end

  defp load(socket, path) do
    case FileBrowser.list(path) do
      {:ok, listing} -> assign(socket, listing: listing, error: nil)
      {:error, reason} -> assign(socket, listing: @empty, error: reason)
    end
  end

  def render(assigns) do
    ~H"""
    <.card body_class="p-0">
      <:header>
        <div class="flex flex-wrap items-center justify-between gap-3">
          <nav class="flex flex-wrap items-center gap-1.5 text-sm">
            <% last = length(@listing.breadcrumbs) - 1 %>
            <span :for={{crumb, idx} <- Enum.with_index(@listing.breadcrumbs)} class="flex items-center gap-1.5">
              <.icon :if={idx > 0} name="hero-chevron-right-mini" class="h-4 w-4 text-bodydark2" />
              <button
                :if={idx < last}
                phx-click="navigate"
                phx-value-path={crumb.rel_path}
                class="flex items-center gap-1.5 text-bodydark2 hover:text-white"
              >
                <.icon :if={idx == 0} name="hero-folder" class="h-4 w-4" />{crumb.label}
              </button>
              <span :if={idx == last} class="flex items-center gap-1.5 font-medium text-white">
                <.icon :if={idx == 0} name="hero-folder" class="h-4 w-4" />{crumb.label}
              </span>
            </span>
          </nav>
          <span class="text-sm text-bodydark2">{summary(@listing.entries)}</span>
        </div>
      </:header>

      <p :if={@error == :unsafe} class="px-6 py-16 text-center text-meta-1">That location isn't available.</p>
      <p :if={@error != :unsafe and @listing.entries == []} class="px-6 py-16 text-center text-bodydark2">
        This folder is empty
      </p>

      <div :if={@listing.entries != []} class="overflow-x-auto">
        <table class="w-full text-left">
          <thead>
            <tr class="bg-meta-4 text-xs font-semibold uppercase tracking-wide text-bodydark1">
              <th class="px-5 py-3 sm:px-6">Name</th>
              <th class="px-5 py-3">Type</th>
              <th class="px-5 py-3 text-right">Size</th>
              <th class="px-5 py-3 text-right sm:px-6">Modified</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={entry <- @listing.entries} class="border-t border-strokedark hover:bg-meta-4/40">
              <td class="max-w-xs truncate px-5 py-3 sm:px-6">
                <button
                  :if={entry.type == :dir}
                  phx-click="navigate"
                  phx-value-path={entry.rel_path}
                  class="flex items-center gap-3 font-medium text-white hover:text-primary"
                >
                  <.icon name="hero-folder" class="flex-none text-primary" />
                  <span class="truncate">{entry.name}</span>
                </button>
                <a
                  :if={entry.type == :file}
                  href={~p"/files/download?#{[path: entry.rel_path]}"}
                  target="_blank"
                  class="flex items-center gap-3 text-white hover:text-primary"
                >
                  <.icon name="hero-document" class="flex-none text-bodydark2" />
                  <span class="truncate">{entry.name}</span>
                </a>
              </td>
              <td class="px-5 py-3 text-bodydark2">{if entry.type == :dir, do: "Folder", else: "File"}</td>
              <td class="px-5 py-3 text-right text-bodydark2">
                <.readable_filesize :if={entry.type == :file} byte_size={entry.size} />
                <span :if={entry.type == :dir}>—</span>
              </td>
              <td class="px-5 py-3 text-right text-bodydark2 sm:px-6">{mtime_label(entry.mtime)}</td>
            </tr>
          </tbody>
        </table>
      </div>
    </.card>
    """
  end

  defp summary(entries) do
    folders = Enum.count(entries, &(&1.type == :dir))
    files = Enum.count(entries, &(&1.type == :file))
    "#{folders} folder#{if folders == 1, do: "", else: "s"} · #{files} file#{if files == 1, do: "", else: "s"}"
  end

  defp mtime_label({{y, m, d}, {_h, _mi, _s}}) do
    :io_lib.format("~4..0B-~2..0B-~2..0B", [y, m, d]) |> to_string()
  end

  defp mtime_label(_), do: ""
end
