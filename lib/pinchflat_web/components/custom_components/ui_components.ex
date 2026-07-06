defmodule PinchflatWeb.CustomComponents.UIComponents do
  @moduledoc """
  Shared presentational building blocks for the redesigned UI: cards, status badges/pills, page
  headers, breadcrumbs, avatars, and stat cards. These encode the app's design language (existing
  TailAdmin tokens, rounder corners) so pages stay visually consistent.
  """
  use Phoenix.Component, global_prefixes: ~w(x-)

  alias PinchflatWeb.CoreComponents

  @doc """
  A rounded surface card. Optional `:header` slot renders a bordered header area.

  ## Examples

      <.card>Body</.card>

      <.card body_class="p-0">
        <:header>
          <div class="flex items-center justify-between">…</div>
        </:header>
        <table>…</table>
      </.card>
  """
  attr :class, :string, default: ""
  attr :body_class, :string, default: "p-5 sm:p-6"
  attr :rest, :global
  slot :header
  slot :inner_block, required: true

  def card(assigns) do
    ~H"""
    <div class={["rounded-xl border border-strokedark bg-boxdark shadow-default", @class]} {@rest}>
      <div :if={@header != []} class="border-b border-strokedark px-5 py-4 sm:px-6">
        {render_slot(@header)}
      </div>
      <div class={@body_class}>{render_slot(@inner_block)}</div>
    </div>
    """
  end

  @doc """
  A titled form/detail section: a card with a title header and a body that divides its direct
  children into evenly-padded rows (matching the prototype's grouped settings sections). Put
  `.input` fields (or definition rows) directly inside.

  ## Examples

      <.field_section title="Downloading" subtitle="How media is fetched">
        <.input field={f[:download_media]} type="toggle" label="Download media" help="…" />
      </.field_section>
  """
  attr :title, :string, required: true
  attr :subtitle, :string, default: nil
  attr :class, :string, default: ""
  attr :rest, :global
  slot :aside
  slot :inner_block, required: true

  def field_section(assigns) do
    ~H"""
    <.card class={@class} body_class="p-0">
      <:header>
        <div class="flex items-center justify-between gap-4">
          <div class="min-w-0">
            <h3 class="font-bold text-white">{@title}</h3>
            <p :if={@subtitle} class="mt-0.5 text-sm text-bodydark2">{@subtitle}</p>
          </div>
          <div :if={@aside != []} class="flex-none text-sm text-bodydark2">{render_slot(@aside)}</div>
        </div>
      </:header>
      <div class="divide-y divide-strokedark px-5 sm:px-6 [&>*]:py-4" {@rest}>
        {render_slot(@inner_block)}
      </div>
    </.card>
    """
  end

  @doc """
  A status pill / badge.

  Variants: `success` (green), `info` (blue), `warning` (amber), `danger` (red), `neutral` (gray).
  Set `dot` to prefix a colored dot.

  ## Examples

      <.badge variant="success">Downloaded</.badge>
      <.badge variant="neutral" dot>Stopped</.badge>
  """
  attr :variant, :string, default: "neutral", values: ~w(success info warning danger neutral)
  attr :dot, :boolean, default: false
  attr :class, :string, default: ""
  slot :inner_block, required: true

  def badge(assigns) do
    ~H"""
    <span class={[
      "inline-flex items-center gap-1.5 rounded-full px-2.5 py-1 text-xs font-medium whitespace-nowrap",
      badge_bg(@variant),
      badge_text(@variant),
      @class
    ]}>
      <span :if={@dot} class={["h-1.5 w-1.5 rounded-full", badge_solid(@variant)]} />
      {render_slot(@inner_block)}
    </span>
    """
  end

  defp badge_bg("success"), do: "bg-meta-3/15"
  defp badge_bg("info"), do: "bg-meta-5/15"
  defp badge_bg("warning"), do: "bg-meta-6/15"
  defp badge_bg("danger"), do: "bg-meta-1/15"
  defp badge_bg(_), do: "bg-bodydark2/15"

  defp badge_text("success"), do: "text-meta-3"
  defp badge_text("info"), do: "text-meta-5"
  defp badge_text("warning"), do: "text-meta-6"
  defp badge_text("danger"), do: "text-meta-1"
  defp badge_text(_), do: "text-bodydark2"

  defp badge_solid("success"), do: "bg-meta-3"
  defp badge_solid("info"), do: "bg-meta-5"
  defp badge_solid("warning"), do: "bg-meta-6"
  defp badge_solid("danger"), do: "bg-meta-1"
  defp badge_solid(_), do: "bg-bodydark2"

  @doc """
  A page header: small context label + bold title, with an optional `:actions` slot on the right.

  ## Examples

      <.page_header title="Sources" context="Library">
        <:actions><.link navigate={~p"/sources/new"}>New source</.link></:actions>
      </.page_header>
  """
  attr :title, :string, required: true
  attr :context, :string, default: nil
  attr :subtitle, :string, default: nil
  attr :class, :string, default: ""
  slot :actions

  def page_header(assigns) do
    ~H"""
    <div class={["mb-6 flex flex-wrap items-end justify-between gap-4", @class]}>
      <div class="min-w-0">
        <p :if={@context} class="text-sm font-medium text-bodydark2">{@context}</p>
        <h2 class="text-title-md2 font-bold text-white">{@title}</h2>
        <p :if={@subtitle} class="mt-1 text-sm text-bodydark2">{@subtitle}</p>
      </div>
      <div :if={@actions != []} class="flex items-center gap-3">{render_slot(@actions)}</div>
    </div>
    """
  end

  @doc """
  A breadcrumb trail. `crumbs` is a list of `%{label:, href: (nil for the current/last)}`.

  ## Examples

      <.breadcrumb crumbs={[%{label: "downloads", href: ~p"/files"}, %{label: "Fireship Lab", href: nil}]} />
  """
  attr :crumbs, :list, required: true
  attr :class, :string, default: ""

  def breadcrumb(assigns) do
    ~H"""
    <nav class={["flex flex-wrap items-center gap-1.5 text-sm", @class]}>
      <span :for={{crumb, idx} <- Enum.with_index(@crumbs)} class="flex items-center gap-1.5">
        <CoreComponents.icon :if={idx > 0} name="hero-chevron-right-mini" class="h-4 w-4 text-bodydark2" />
        <.link :if={crumb.href} navigate={crumb.href} class="text-bodydark2 hover:text-white">
          {crumb.label}
        </.link>
        <span :if={!crumb.href} class="font-medium text-white">{crumb.label}</span>
      </span>
    </nav>
    """
  end

  @doc """
  A small square avatar showing initials on a colored background.

  ## Examples

      <.avatar initials="FL" color="#F5A524" />
  """
  attr :initials, :string, required: true
  attr :color, :string, default: "#3C50E0"
  attr :size, :string, default: "h-11 w-11 text-sm"
  attr :class, :string, default: ""

  def avatar(assigns) do
    ~H"""
    <span
      class={["flex flex-none items-center justify-center rounded-lg font-bold text-white", @size, @class]}
      style={"background-color: #{@color}"}
    >
      {@initials}
    </span>
    """
  end

  @doc """
  A dashboard stat card: colored icon tile + big value + label.

  Tints: `primary`, `success`, `warning`, `info`, `secondary` (matching the badge palette).

  ## Examples

      <.stat_tile icon="hero-arrow-down-tray" tint="success" value="1,313" label="Videos on disk" />
  """
  attr :icon, :string, required: true
  attr :tint, :string, default: "primary", values: ~w(primary success warning info secondary)
  attr :value, :string, default: nil
  attr :label, :string, required: true
  attr :class, :string, default: ""
  slot :inner_block

  def stat_tile(assigns) do
    ~H"""
    <div class={["rounded-xl border border-strokedark bg-boxdark p-5 shadow-default sm:p-6", @class]}>
      <span class={["mb-4 flex h-11 w-11 items-center justify-center rounded-lg", tint_bg(@tint)]}>
        <CoreComponents.icon name={@icon} class={tint_text(@tint)} />
      </span>
      <div class="text-title-md font-bold text-white tabular-nums">
        {@value}{render_slot(@inner_block)}
      </div>
      <div class="mt-1 text-sm text-bodydark2">{@label}</div>
    </div>
    """
  end

  # Literal class strings so Tailwind's JIT scanner picks them up (no interpolation).
  defp tint_bg("success"), do: "bg-meta-3/15"
  defp tint_bg("warning"), do: "bg-meta-6/15"
  defp tint_bg("info"), do: "bg-meta-5/15"
  defp tint_bg("secondary"), do: "bg-secondary/15"
  defp tint_bg(_), do: "bg-primary/15"

  defp tint_text("success"), do: "text-meta-3"
  defp tint_text("warning"), do: "text-meta-6"
  defp tint_text("info"), do: "text-meta-5"
  defp tint_text("secondary"), do: "text-secondary"
  defp tint_text(_), do: "text-primary"
end
