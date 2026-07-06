defmodule Pinchflat.Downloading.DownloadDashboard do
  @moduledoc """
  Read-model aggregates for the Downloads dashboard page.

  Provides global stat-card numbers and per-source counts (downloaded / pending / error /
  ignored) plus on-disk size in a single query. Generalizes the aggregate query that powers
  the sources index table (`PinchflatWeb.Sources.SourceLive.IndexTableLive.sources_query/0`).
  """
  use Pinchflat.Media.MediaQuery

  import Ecto.Query, warn: false

  alias Pinchflat.Repo
  alias Pinchflat.Sources.Source
  alias Pinchflat.Media.MediaItem

  @doc """
  Global stat-card numbers for the dashboard.

  Returns %{downloaded_count: integer, size_bytes: integer, pending_count: integer}
  """
  def global_stats do
    downloaded_query = where(MediaQuery.new(), ^MediaQuery.downloaded())

    pending_query =
      MediaQuery.new()
      |> MediaQuery.require_assoc(:media_profile)
      |> where(^dynamic([m], ^MediaQuery.pending() and is_nil(m.last_error)))

    %{
      downloaded_count: Repo.aggregate(downloaded_query, :count, :id),
      size_bytes: Repo.aggregate(downloaded_query, :sum, :media_size_bytes) || 0,
      pending_count: Repo.aggregate(pending_query, :count, :id)
    }
  end

  @doc """
  Per-source aggregate rows for the dashboard, one per non-deleted source. Each row is the
  `Source` struct merged with `downloaded_count`, `pending_count`, `error_count`,
  `ignored_count`, and `media_size_bytes` (all coalesced to 0), with `:media_profile` preloaded.

  Returns [%Source{...merged counts}, ...]
  """
  def list_source_stats do
    not_downloaded = undownloaded()

    downloaded_subquery =
      from(m in MediaItem,
        select: %{downloaded_count: count(m.id), source_id: m.source_id, media_size_bytes: sum(m.media_size_bytes)},
        where: ^MediaQuery.downloaded(),
        group_by: m.source_id
      )

    # "Queued" excludes items whose last attempt errored so the dashboard buckets don't overlap
    # (errored-but-undownloaded items are surfaced in the error bucket instead).
    pending_subquery =
      from(m in MediaItem,
        inner_join: s in assoc(m, :source),
        inner_join: mp in assoc(s, :media_profile),
        select: %{pending_count: count(m.id), source_id: m.source_id},
        where: ^dynamic([m], ^MediaQuery.pending() and is_nil(m.last_error)),
        group_by: m.source_id
      )

    error_subquery =
      from(m in MediaItem,
        select: %{error_count: count(m.id), source_id: m.source_id},
        where: ^dynamic(^MediaQuery.errored() and ^not_downloaded and not (^MediaQuery.download_prevented())),
        group_by: m.source_id
      )

    ignored_subquery =
      from(m in MediaItem,
        select: %{ignored_count: count(m.id), source_id: m.source_id},
        where: ^dynamic(^MediaQuery.ignored() and ^not_downloaded),
        group_by: m.source_id
      )

    from(s in Source,
      as: :source,
      inner_join: mp in assoc(s, :media_profile),
      left_join: d in subquery(downloaded_subquery),
      on: d.source_id == s.id,
      left_join: p in subquery(pending_subquery),
      on: p.source_id == s.id,
      left_join: e in subquery(error_subquery),
      on: e.source_id == s.id,
      left_join: i in subquery(ignored_subquery),
      on: i.source_id == s.id,
      where: is_nil(s.marked_for_deletion_at) and is_nil(mp.marked_for_deletion_at),
      order_by: [asc: fragment("? COLLATE NOCASE", s.custom_name), asc: s.id],
      preload: [media_profile: mp],
      select: map(s, ^Source.__schema__(:fields)),
      select_merge: %{
        downloaded_count: coalesce(d.downloaded_count, 0),
        pending_count: coalesce(p.pending_count, 0),
        error_count: coalesce(e.error_count, 0),
        ignored_count: coalesce(i.ignored_count, 0),
        media_size_bytes: coalesce(d.media_size_bytes, 0)
      }
    )
    |> Repo.all()
  end

  @doc """
  Lists the media items currently downloading (by id), with just the fields the active-downloads
  banner needs. Order is stable by id.

  Returns [%{id: integer, title: String.t()}, ...]
  """
  def list_active_downloads([]), do: []

  def list_active_downloads(ids) when is_list(ids) do
    MediaQuery.new()
    |> where([m], m.id in ^ids)
    |> order_by([m], asc: m.id)
    |> select([m], %{id: m.id, title: m.title})
    |> Repo.all()
  end

  @doc """
  Lists media items for a source filtered by dashboard tab, most-recently-modified first (by
  `updated_at`). Tabs: `"all"`, `"downloaded"`, `"pending"` (queued, excludes errored),
  `"other"` (errored or ignored).

  Options:
    * `:limit` (default 10) — page size.
    * `:search` — optional FTS5 term; filters within the tab.

  Returns `%{rows: [%MediaItem{}, ...], has_more: boolean}`. `has_more` is derived by fetching
  one extra row (limit + 1) so we avoid a count scan over large sources.
  """
  def list_media_for(source_id, tab, opts \\ []) do
    limit = Keyword.get(opts, :limit, 10)
    search = Keyword.get(opts, :search)

    rows =
      MediaQuery.new()
      |> MediaQuery.require_assoc(:media_profile)
      |> where(^dynamic(^MediaQuery.for_source(source_id) and ^tab_filter(tab)))
      |> maybe_search(search)
      |> order_by([mi], desc: mi.updated_at, desc: mi.id)
      |> limit(^(limit + 1))
      |> Repo.all()

    %{rows: Enum.take(rows, limit), has_more: length(rows) > limit}
  end

  @doc """
  Full-text search across downloaded media items in every source, most-recently-modified first.
  Used by the global search box on the dashboard. Preloads `:source` for linking.

  Returns [%MediaItem{}, ...]
  """
  def search_downloaded(term, opts \\ []) do
    limit = Keyword.get(opts, :limit, 50)

    MediaQuery.new()
    |> where(^MediaQuery.downloaded())
    |> maybe_search(term)
    |> order_by([mi], desc: mi.updated_at, desc: mi.id)
    |> limit(^limit)
    |> preload(:source)
    |> Repo.all()
  end

  defp maybe_search(query, term) when is_binary(term) do
    case String.trim(term) do
      "" -> query
      _ -> query |> MediaQuery.require_assoc(:media_items_search_index) |> where(^MediaQuery.matches_search_term(term))
    end
  end

  defp maybe_search(query, _term), do: query

  defp tab_filter("downloaded"), do: MediaQuery.downloaded()
  defp tab_filter("pending"), do: dynamic([m], ^MediaQuery.pending() and is_nil(m.last_error))

  defp tab_filter("other") do
    dynamic(
      [m],
      ^undownloaded() and (^MediaQuery.ignored() or (^MediaQuery.errored() and not (^MediaQuery.download_prevented())))
    )
  end

  defp tab_filter(_all), do: dynamic([m], true)

  # Media items that are not yet on disk (is_nil(media_filepath)).
  defp undownloaded, do: dynamic([mi], is_nil(mi.media_filepath))
end
