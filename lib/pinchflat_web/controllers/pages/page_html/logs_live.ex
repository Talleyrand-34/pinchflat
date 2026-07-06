defmodule Pinchflat.Pages.LogsLive do
  use PinchflatWeb, :live_view

  alias Pinchflat.Utils.LogReader

  @poll_interval 2000

  def mount(_params, _session, socket) do
    if connected?(socket), do: schedule_poll()

    socket
    |> assign(lines: LogReader.tail(), filter: "all", live: true)
    |> then(&{:ok, &1})
  end

  def handle_info(:poll, socket) do
    if socket.assigns.live do
      schedule_poll()
      {:noreply, assign(socket, lines: LogReader.tail())}
    else
      {:noreply, socket}
    end
  end

  def handle_event("filter", %{"level" => level}, socket) do
    {:noreply, assign(socket, filter: level)}
  end

  def handle_event("toggle_live", _params, socket) do
    live = !socket.assigns.live
    if live, do: schedule_poll()
    {:noreply, assign(socket, live: live, lines: if(live, do: LogReader.tail(), else: socket.assigns.lines))}
  end

  def handle_event("clear", _params, socket) do
    {:noreply, assign(socket, lines: [])}
  end

  defp schedule_poll, do: Process.send_after(self(), :poll, @poll_interval)

  def render(assigns) do
    assigns = assign(assigns, :counts, counts(assigns.lines))
    assigns = assign(assigns, :visible, filter_lines(assigns.lines, assigns.filter))

    ~H"""
    <.card body_class="p-0">
      <:header>
        <div class="flex flex-wrap items-center justify-between gap-3">
          <div class="flex gap-1 rounded-lg bg-boxdark-2 p-1">
            <button
              :for={{key, label} <- [{"all", "All"}, {"info", "Info"}, {"warn", "Warn"}, {"error", "Error"}]}
              phx-click="filter"
              phx-value-level={key}
              class={[
                "inline-flex items-center gap-2 rounded-md px-3 py-1.5 text-sm font-medium",
                if(@filter == key, do: "bg-meta-4 text-white", else: "text-bodydark2 hover:text-white")
              ]}
            >
              {label}
              <span class="rounded-full bg-boxdark px-1.5 text-xs text-bodydark2">{@counts[key]}</span>
            </button>
          </div>

          <div class="flex items-center gap-2">
            <button
              phx-click="toggle_live"
              class="inline-flex items-center gap-2 rounded-lg border border-strokedark px-3 py-1.5 text-sm font-medium text-bodydark1 hover:bg-meta-4"
            >
              <span class={["h-2 w-2 rounded-full", if(@live, do: "bg-meta-3 animate-pulse", else: "bg-bodydark2")]} />
              {if @live, do: "Live · pause", else: "Paused · resume"}
            </button>
            <button
              phx-click="clear"
              class="inline-flex items-center rounded-lg border border-strokedark p-2 text-bodydark1 hover:bg-meta-4"
              title="Clear view"
            >
              <.icon name="hero-trash" class="h-4 w-4" />
            </button>
            <.link
              href={~p"/download_logs"}
              class="inline-flex items-center gap-2 rounded-lg border border-strokedark px-3 py-1.5 text-sm font-medium text-bodydark1 hover:bg-meta-4"
            >
              <.icon name="hero-arrow-down-tray" class="h-4 w-4" /> Download
            </.link>
          </div>
        </div>
      </:header>

      <p :if={@visible == []} class="px-6 py-16 text-center text-bodydark2">No log lines</p>

      <div :if={@visible != []} class="max-h-[70vh] overflow-auto px-2 py-2 font-mono text-sm">
        <div :for={line <- @visible} class="flex items-start gap-3 rounded px-3 py-1 hover:bg-meta-4/40">
          <span class="flex-none text-bodydark2">{line.time}</span>
          <span class={["w-14 flex-none font-bold uppercase", level_class(line.level)]}>{line.level}</span>
          <span class="break-all text-bodydark1">{line.message}</span>
        </div>
      </div>
    </.card>
    """
  end

  defp counts(lines) do
    %{
      "all" => length(lines),
      "info" => Enum.count(lines, &(&1.level == :info)),
      "warn" => Enum.count(lines, &(&1.level == :warn)),
      "error" => Enum.count(lines, &(&1.level == :error))
    }
  end

  defp filter_lines(lines, "all"), do: lines
  defp filter_lines(lines, "info"), do: Enum.filter(lines, &(&1.level == :info))
  defp filter_lines(lines, "warn"), do: Enum.filter(lines, &(&1.level == :warn))
  defp filter_lines(lines, "error"), do: Enum.filter(lines, &(&1.level == :error))

  defp level_class(:error), do: "text-meta-1"
  defp level_class(:warn), do: "text-meta-6"
  defp level_class(:info), do: "text-meta-5"
  defp level_class(_), do: "text-bodydark2"
end
