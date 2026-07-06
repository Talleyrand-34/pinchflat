defmodule Pinchflat.Pages.DownloadsLive do
  use PinchflatWeb, :live_view

  alias Pinchflat.Media
  alias Pinchflat.Sources
  alias Pinchflat.Downloading.DownloadDashboard
  alias Pinchflat.Downloading.DownloadProgress
  alias Pinchflat.Downloading.DownloadingHelpers
  alias Pinchflat.Downloading.QueueControls

  @page_size 10

  def render(assigns) do
    ~H"""
    <div>
      <.flash_group flash={@flash} />
      <div class="flex flex-wrap items-center justify-between gap-4 mb-6">
        <div>
          <h2 class="text-title-md2 font-bold text-white">Downloads</h2>
          <p class="text-sm text-bodydark2 mt-1 max-w-xl">
            Play or stop downloading per source, queue more videos on demand, and watch progress live.
            Indexing keeps running in the background.
          </p>
        </div>
        <div class="flex flex-wrap items-center gap-2">
          <button
            phx-click="toggle_pause"
            class={[
              "inline-flex items-center gap-2 rounded-md border px-4 py-2 text-sm font-medium",
              if(@paused, do: "border-meta-6 text-meta-6", else: "border-meta-3 text-meta-3")
            ]}
          >
            <span class={["h-2 w-2 rounded-full", if(@paused, do: "bg-meta-6", else: "bg-meta-3 animate-pulse")]} />
            <%= if @paused do %>
              Paused · <span class="font-bold">Resume all</span>
            <% else %>
              Downloads running · <span class="font-bold">Pause all</span>
            <% end %>
          </button>

          <button
            phx-click="stop_all"
            data-confirm="Cancel every running and queued download? Media items are kept and can be re-queued."
            class="inline-flex items-center gap-1.5 rounded-md border border-strokedark px-4 py-2 text-sm font-medium text-bodydark1 hover:bg-meta-4"
          >
            <.icon name="hero-stop-circle" class="h-4 w-4" /> Stop all
          </button>

          <button
            phx-click="hard_reset"
            data-confirm="Hard reset: cancel ALL download jobs (including stuck ones) and restart the download engine. Use this if downloads are frozen."
            class="inline-flex items-center gap-1.5 rounded-md border border-meta-1 px-4 py-2 text-sm font-medium text-meta-1 hover:bg-meta-1/10"
          >
            <.icon name="hero-arrow-path" class="h-4 w-4" /> Hard reset
          </button>
        </div>
      </div>

      <form phx-change="global_search" phx-submit="global_search" class="relative mb-6">
        <span class="pointer-events-none absolute inset-y-0 left-0 flex items-center pl-3 text-bodydark2">
          <.icon name="hero-magnifying-glass" class="h-5 w-5" />
        </span>
        <input
          type="text"
          name="search"
          value={@global_search}
          phx-debounce="300"
          autocomplete="off"
          placeholder="Search downloaded videos across every source…"
          class="w-full rounded-md border border-strokedark bg-boxdark py-2.5 pl-10 pr-4 text-sm text-white placeholder:text-bodydark2 focus:border-primary focus:outline-none"
        />
      </form>

      <div :if={search_active?(@global_search)} class="rounded-sm border border-strokedark bg-boxdark mb-6">
        <div class="flex items-center gap-2 border-b border-strokedark px-5 py-3">
          <span class="text-sm font-bold uppercase tracking-wide text-white">Search results</span>
          <span class="text-sm text-bodydark2">
            · {length(@global_results)} downloaded {pluralize_video(length(@global_results))}
          </span>
        </div>
        <p :if={@global_results == []} class="px-5 py-4 text-sm text-bodydark2">
          No downloaded videos match “{@global_search}”.
        </p>
        <.link
          :for={file <- @global_results}
          navigate={~p"/sources/#{file.source_id}"}
          class="flex items-center justify-between gap-4 border-t border-strokedark px-5 py-3 first:border-t-0 hover:bg-meta-4"
        >
          <span class="min-w-0 flex-1 truncate text-sm text-white">{file.title}</span>
          <span class="flex-none text-sm text-bodydark2">{source_name(file.source)}</span>
          <span class="flex-none text-xs text-bodydark2 tabular-nums">{last_modified_label(file)}</span>
        </.link>
      </div>

      <div :if={not search_active?(@global_search)}>
        <div class="flex flex-wrap items-center justify-between gap-4 rounded-sm border border-strokedark bg-boxdark px-5 py-4 mb-6">
          <div>
            <p class="font-medium text-white">Download engine · parallel threads</p>
            <p class="text-sm text-bodydark2">
              Up to {@concurrency} {pluralize_word(@concurrency, "video")} download at once. Lowering this lets running
              downloads finish, then holds.
            </p>
          </div>
          <div class="flex items-center gap-3">
            <button
              phx-click="concurrency"
              phx-value-dir="dec"
              disabled={@concurrency <= @conc_min}
              class="flex h-9 w-9 items-center justify-center rounded-md border border-strokedark text-white text-xl disabled:opacity-40"
            >
              −
            </button>
            <div class="min-w-14 text-center">
              <div id="concurrency-value" class="text-title-md font-bold text-white tabular-nums">{@concurrency}</div>
              <div class="text-xs uppercase tracking-wide text-bodydark2">threads</div>
            </div>
            <button
              phx-click="concurrency"
              phx-value-dir="inc"
              disabled={@concurrency >= @conc_max}
              class="flex h-9 w-9 items-center justify-center rounded-md border border-strokedark text-white text-xl disabled:opacity-40"
            >
              +
            </button>
          </div>
        </div>

        <div :if={@global.active_count > 0} class="rounded-sm border border-strokedark bg-boxdark mb-6">
          <div class="flex items-center gap-2 border-b border-strokedark px-5 py-3">
            <.icon name="hero-arrow-path" class="text-meta-5 animate-spin" />
            <span class="text-sm font-bold uppercase tracking-wide text-meta-5">Downloading now</span>
            <span class="text-sm text-bodydark2">· {@global.active_count} of {@concurrency} slots active</span>
          </div>
          <div :for={file <- @active_downloads} class="px-5 py-3 border-t border-strokedark first:border-t-0">
            <div class="flex items-center justify-between gap-3 mb-1">
              <span class="truncate text-sm font-medium text-white">{file.title}</span>
              <span class="text-sm font-bold text-white tabular-nums">{progress_label(@progress, file.id)}</span>
            </div>
            <div class="h-1.5 w-full overflow-hidden rounded-full bg-meta-4">
              <div
                class="h-full rounded-full bg-meta-5 transition-all"
                style={"width: #{percent_from(@progress, file.id) || 3}%"}
              />
            </div>
          </div>
        </div>

        <div class="grid grid-cols-1 gap-4 md:grid-cols-4 mb-6">
          <.stat_card label="Videos on disk" value={localized(@global.downloaded_count)} />
          <.stat_card label="In download queue" value={localized(@global.pending_count)} />
          <.stat_card label="Downloading now" value={to_string(@global.active_count)} />
          <.stat_card label="Total on disk">
            <.readable_filesize byte_size={@global.size_bytes} />
          </.stat_card>
        </div>

        <h3 class="text-xl font-medium text-white mb-3">
          Sources <span class="text-bodydark2">· {length(@sources)}</span>
        </h3>

        <p :if={@sources == []} class="text-bodydark2">No sources yet.</p>

        <div class="flex flex-col gap-3">
          <div :for={source <- @sources} class="rounded-sm border border-strokedark bg-boxdark">
            <div class="flex flex-wrap items-center gap-4 px-5 py-4">
              <div class="min-w-0 flex-1">
                <div class="flex items-center gap-2">
                  <span class="truncate font-bold text-white">{source_name(source)}</span>
                  <% {label, text_class, dot_class} = source_status(assigns, source) %>
                  <span class={["inline-flex items-center gap-1 text-xs font-medium", text_class]}>
                    <span class={["h-1.5 w-1.5 rounded-full", dot_class]} /> {label}
                  </span>
                </div>
                <div class="text-sm text-bodydark2 mt-0.5">{source.collection_type}</div>
              </div>

              <div class="flex items-center gap-6">
                <.metric label="Queue" value={localized(source.pending_count)} />
                <.metric label="On disk" value={localized(source.downloaded_count)} />
                <.metric label="Size">
                  <.readable_filesize byte_size={source.media_size_bytes} />
                </.metric>
              </div>

              <div class="flex items-center gap-2 border-l border-strokedark pl-4">
                <button
                  phx-click="toggle_source"
                  phx-value-id={source.id}
                  class="inline-flex items-center gap-1.5 rounded-md border border-strokedark px-3 py-2 text-sm font-medium text-white min-w-20 justify-center"
                >
                  <%= if source.download_media do %>
                    <.icon name="hero-pause-solid" class="text-meta-6 h-4 w-4" /> Stop
                  <% else %>
                    <.icon name="hero-play-solid" class="text-meta-3 h-4 w-4" /> Start
                  <% end %>
                </button>

                <form id={"request-more-#{source.id}"} phx-submit="request_more" class="flex items-center gap-1">
                  <input type="hidden" name="source_id" value={source.id} />
                  <input
                    type="number"
                    name="amount"
                    min="1"
                    value="5"
                    class="w-16 rounded-md border border-strokedark bg-boxdark px-2 py-2 text-sm text-white"
                  />
                  <button class="inline-flex items-center gap-1 rounded-md bg-primary px-3 py-2 text-sm font-medium text-white">
                    <.icon name="hero-plus" class="h-4 w-4" /> Queue
                  </button>
                </form>

                <button
                  phx-click="toggle_expand"
                  phx-value-id={source.id}
                  class="flex h-9 w-9 items-center justify-center rounded-md border border-strokedark text-bodydark"
                >
                  <.icon
                    name={if(@expanded_id == source.id, do: "hero-chevron-up", else: "hero-chevron-down")}
                    class="h-4 w-4"
                  />
                </button>
              </div>
            </div>

            <div :if={@expanded_id == source.id} class="border-t border-strokedark px-5 py-4">
              <div class="flex flex-wrap items-center justify-between gap-3 mb-3">
                <div class="flex gap-1">
                  <button
                    :for={{tab_id, tab_label} <- tabs()}
                    phx-click="set_tab"
                    phx-value-tab={tab_id}
                    class={[
                      "rounded-md px-3 py-1.5 text-sm font-medium",
                      if(@tab == tab_id, do: "bg-meta-4 text-white", else: "text-bodydark2")
                    ]}
                  >
                    {tab_label}
                  </button>
                </div>
                <button
                  :if={source.error_count > 0}
                  phx-click="retry_errored"
                  phx-value-id={source.id}
                  class="inline-flex items-center gap-1.5 rounded-md border border-meta-1 px-3 py-1.5 text-sm font-medium text-meta-1 hover:bg-meta-1/10"
                >
                  <.icon name="hero-arrow-path" class="h-4 w-4" /> Retry all errored ({source.error_count})
                </button>
              </div>

              <form phx-change="search_files" phx-submit="search_files" class="relative mb-3">
                <span class="pointer-events-none absolute inset-y-0 left-0 flex items-center pl-3 text-bodydark2">
                  <.icon name="hero-magnifying-glass" class="h-4 w-4" />
                </span>
                <input
                  type="text"
                  name="search"
                  value={@expanded_search}
                  phx-debounce="300"
                  autocomplete="off"
                  placeholder="Search this source…"
                  class="w-full rounded-md border border-strokedark bg-boxdark py-2 pl-9 pr-4 text-sm text-white placeholder:text-bodydark2 focus:border-primary focus:outline-none"
                />
              </form>

              <p :if={@expanded_files == []} class="text-sm text-bodydark2">Nothing here.</p>

              <.table :if={@expanded_files != []} rows={@expanded_files} table_class="text-white">
                <:col :let={file} label="Title" class="max-w-md truncate">
                  {file.title}
                  <div
                    :if={MapSet.member?(@executing_ids, file.id)}
                    class="mt-1.5 h-1 max-w-xs overflow-hidden rounded-full bg-meta-4"
                  >
                    <div
                      class="h-full rounded-full bg-meta-5 transition-all"
                      style={"width: #{percent_from(@progress, file.id) || 3}%"}
                    />
                  </div>
                </:col>
                <:col :let={file} label="Uploaded">
                  {file.uploaded_at && Calendar.strftime(file.uploaded_at, "%Y-%m-%d")}
                </:col>
                <:col :let={file} label="Last modified">
                  <span class="text-sm text-bodydark2 tabular-nums">{last_modified_label(file)}</span>
                </:col>
                <:col :let={file} label="Status">
                  <% {status_label, status_class} = file_status(assigns, file) %>
                  <span class={["text-sm font-medium", status_class]}>{status_label}</span>
                </:col>
                <:col :let={file} :if={@tab == "other"} label="Error">
                  <span :if={file.last_error} class="text-sm text-meta-1" title={file.last_error}>
                    {truncate_error(file.last_error)}
                  </span>
                </:col>
                <:col :let={file} :if={@tab == "other"} label="" class="flex justify-end">
                  <button
                    :if={file.last_error && is_nil(file.media_filepath) && not file.prevent_download}
                    phx-click="retry_one"
                    phx-value-id={file.id}
                    class="inline-flex items-center gap-1 rounded-md border border-strokedark px-2.5 py-1.5 text-sm font-medium text-white hover:bg-meta-4"
                  >
                    <.icon name="hero-arrow-path" class="h-4 w-4" /> Retry
                  </button>
                </:col>
              </.table>

              <button
                :if={@expanded_has_more}
                phx-click="load_more_files"
                class="mt-3 w-full rounded-md border border-strokedark px-4 py-2 text-sm font-medium text-bodydark1 hover:bg-meta-4"
              >
                Load more
              </button>
            </div>
          </div>
        </div>
      </div>
    </div>
    """
  end

  attr :label, :string, required: true
  attr :value, :string, default: nil
  slot :inner_block

  defp stat_card(assigns) do
    ~H"""
    <div class="flex flex-col items-center justify-center rounded-sm border border-strokedark bg-boxdark px-7.5 py-6 shadow-default">
      <span class="text-md font-medium">{@label}</span>
      <h4 class="text-title-md font-bold text-white">{@value}{render_slot(@inner_block)}</h4>
    </div>
    """
  end

  attr :label, :string, required: true
  attr :value, :string, default: nil
  slot :inner_block

  defp metric(assigns) do
    ~H"""
    <div class="text-center min-w-14">
      <div class="font-bold text-white tabular-nums">{@value}{render_slot(@inner_block)}</div>
      <div class="text-xs uppercase tracking-wide text-bodydark2">{@label}</div>
    </div>
    """
  end

  defp tabs, do: [{"all", "All"}, {"downloaded", "Downloaded"}, {"pending", "Queued"}, {"other", "Other"}]

  def mount(_params, _session, socket) do
    if connected?(socket) do
      PinchflatWeb.Endpoint.subscribe("job:state")
      PinchflatWeb.Endpoint.subscribe(DownloadProgress.topic())
    end

    {min, max} = QueueControls.concurrency_bounds()

    socket
    |> assign(
      conc_min: min,
      conc_max: max,
      progress: %{},
      expanded_id: nil,
      tab: "all",
      expanded_files: [],
      expanded_limit: @page_size,
      expanded_has_more: false,
      expanded_search: "",
      global_search: "",
      global_results: []
    )
    |> load_settings()
    |> refresh()
    |> then(&{:ok, &1})
  end

  # ── Global controls ────────────────────────────────────────────────────────

  def handle_event("toggle_pause", _params, %{assigns: %{paused: paused}} = socket) do
    if paused, do: QueueControls.resume(), else: QueueControls.pause()

    {:noreply, socket |> load_settings() |> refresh()}
  end

  def handle_event("stop_all", _params, socket) do
    {:ok, count} = QueueControls.stop_all()

    {:noreply,
     socket
     |> put_flash(:info, "Stopped #{count} download #{pluralize_word(count, "job")}")
     |> load_settings()
     |> refresh()}
  end

  def handle_event("hard_reset", _params, socket) do
    {:ok, count} = QueueControls.hard_reset()

    {:noreply,
     socket
     |> put_flash(
       :info,
       "Hard reset: cleared #{count} download #{pluralize_word(count, "job")} and restarted the engine"
     )
     |> load_settings()
     |> refresh()}
  end

  def handle_event("concurrency", %{"dir" => dir}, %{assigns: assigns} = socket) do
    delta = if dir == "inc", do: 1, else: -1
    {:ok, _} = QueueControls.set_concurrency(assigns.concurrency + delta)

    {:noreply, load_settings(socket)}
  end

  # ── Per-source controls ────────────────────────────────────────────────────

  def handle_event("toggle_source", %{"id" => id}, socket) do
    source = Sources.get_source!(id)
    Sources.update_source(source, %{download_media: !source.download_media})

    {:noreply, refresh(socket)}
  end

  def handle_event("request_more", %{"source_id" => id, "amount" => amount}, socket) do
    with {n, _} <- Integer.parse(to_string(amount)), true <- n > 0 do
      source = Sources.get_source!(id)
      {:ok, count} = DownloadingHelpers.enqueue_next_pending_download_tasks(source, n)

      {:noreply, socket |> put_flash(:info, request_more_flash(source, count)) |> refresh()}
    else
      _ -> {:noreply, socket}
    end
  end

  def handle_event("toggle_expand", %{"id" => id}, %{assigns: %{expanded_id: expanded_id}} = socket) do
    new_id = if to_string(expanded_id) == id, do: nil, else: String.to_integer(id)

    {:noreply, socket |> assign(expanded_id: new_id) |> reset_expanded_paging(tab: "all", expanded_search: "")}
  end

  def handle_event("set_tab", %{"tab" => tab}, socket) do
    {:noreply, reset_expanded_paging(socket, tab: tab)}
  end

  def handle_event("search_files", %{"search" => term}, socket) do
    {:noreply, reset_expanded_paging(socket, expanded_search: term)}
  end

  def handle_event("load_more_files", _params, %{assigns: %{expanded_limit: limit}} = socket) do
    {:noreply, socket |> assign(expanded_limit: limit + @page_size) |> load_expanded_files()}
  end

  def handle_event("global_search", %{"search" => term}, socket) do
    {:noreply, socket |> assign(global_search: term) |> load_global_results()}
  end

  def handle_event("retry_errored", %{"id" => id}, socket) do
    source = Sources.get_source!(id)
    {:ok, count} = DownloadingHelpers.retry_errored_downloads_for(source)

    {:noreply, socket |> put_flash(:info, retry_errored_flash(source, count)) |> refresh()}
  end

  def handle_event("retry_one", %{"id" => id}, socket) do
    id |> Media.get_media_item!() |> DownloadingHelpers.retry_download()

    {:noreply, socket |> put_flash(:info, "Retrying download") |> refresh()}
  end

  # ── Live updates ───────────────────────────────────────────────────────────

  def handle_info(%{topic: "job:state", event: "change"}, socket) do
    {:noreply, refresh(socket)}
  end

  def handle_info(%{topic: topic, event: "progress", payload: payload}, socket) do
    if topic == DownloadProgress.topic() do
      progress = Map.put(socket.assigns.progress, payload.media_item_id, payload)
      {:noreply, assign(socket, progress: progress)}
    else
      {:noreply, socket}
    end
  end

  # ── Data loading ───────────────────────────────────────────────────────────

  defp load_settings(socket) do
    assign(socket,
      concurrency: QueueControls.current_concurrency(),
      paused: Pinchflat.Settings.get!(:downloads_paused)
    )
  end

  defp refresh(socket) do
    executing_ids = DownloadingHelpers.executing_media_item_ids()
    executing_set = MapSet.new(executing_ids)
    stats = DownloadDashboard.global_stats()

    socket
    |> assign(
      sources: DownloadDashboard.list_source_stats(),
      executing_ids: executing_set,
      active_downloads: DownloadDashboard.list_active_downloads(executing_ids),
      global: Map.put(stats, :active_count, MapSet.size(executing_set))
    )
    |> load_expanded_files()
  end

  # Resets the paging window (back to the first page) while applying any assign changes, then
  # reloads the expanded file list. Used whenever the tab or search term changes.
  defp reset_expanded_paging(socket, changes) do
    socket
    |> assign(Keyword.merge([expanded_limit: @page_size], changes))
    |> load_expanded_files()
  end

  defp load_global_results(%{assigns: %{global_search: term}} = socket) do
    results = if String.trim(term) == "", do: [], else: DownloadDashboard.search_downloaded(term)
    assign(socket, global_results: results)
  end

  defp load_expanded_files(%{assigns: %{expanded_id: nil}} = socket) do
    assign(socket, expanded_files: [], expanded_has_more: false)
  end

  defp load_expanded_files(%{assigns: %{expanded_id: id, tab: tab} = assigns} = socket) do
    %{rows: rows, has_more: has_more} =
      DownloadDashboard.list_media_for(id, tab, limit: assigns.expanded_limit, search: assigns.expanded_search)

    assign(socket, expanded_files: rows, expanded_has_more: has_more)
  end

  defp request_more_flash(source, 0), do: "No more un-downloaded videos to queue from #{source_name(source)}"

  defp request_more_flash(source, count) do
    "Queued #{count} more #{pluralize_video(count)} from #{source_name(source)}"
  end

  defp pluralize_video(1), do: "video"
  defp pluralize_video(_), do: "videos"

  defp retry_errored_flash(source, 0), do: "No errored videos to retry from #{source_name(source)}"

  defp retry_errored_flash(source, count) do
    "Retrying #{count} errored #{pluralize_video(count)} from #{source_name(source)}"
  end

  # ── View helpers ───────────────────────────────────────────────────────────

  defp source_name(source), do: source.custom_name || source.collection_name

  defp search_active?(term), do: String.trim(to_string(term)) != ""

  defp last_modified_label(%{updated_at: nil}), do: "—"
  defp last_modified_label(%{updated_at: dt}), do: Calendar.strftime(dt, "%Y-%m-%d %H:%M")

  defp truncate_error(nil), do: ""

  defp truncate_error(error) do
    error = error |> to_string() |> String.replace(~r/\s+/, " ") |> String.trim()
    if String.length(error) > 80, do: String.slice(error, 0, 80) <> "…", else: error
  end

  # Thousands-separated integer string for the stat cards / metrics.
  defp localized(n) do
    n
    |> to_string()
    |> String.reverse()
    |> String.replace(~r/(\d{3})(?=\d)/, "\\1,")
    |> String.reverse()
  end

  defp pluralize_word(1, word), do: word
  defp pluralize_word(_, word), do: word <> "s"

  defp progress_label(progress, file_id) do
    case percent_from(progress, file_id) do
      nil -> "…"
      pct -> "#{round(pct)}%"
    end
  end

  defp percent_from(progress, file_id) do
    case Map.get(progress, file_id) do
      %{percent: pct} -> pct
      _ -> nil
    end
  end

  defp source_status(%{paused: true}, _source), do: {"Paused", "text-meta-6", "bg-meta-6"}

  defp source_status(_assigns, source) do
    if source.download_media,
      do: {"Downloading", "text-meta-3", "bg-meta-3"},
      else: {"Stopped", "text-bodydark2", "bg-bodydark2"}
  end

  defp file_status(assigns, file) do
    cond do
      not is_nil(file.media_filepath) -> {"Downloaded", "text-meta-3"}
      MapSet.member?(assigns.executing_ids, file.id) -> {"Downloading", "text-meta-5"}
      not is_nil(file.last_error) -> {"Error", "text-meta-1"}
      file.prevent_download -> {"Ignored", "text-bodydark2"}
      true -> {"Queued", "text-meta-6"}
    end
  end
end
