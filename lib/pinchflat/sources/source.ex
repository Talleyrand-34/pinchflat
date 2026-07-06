defmodule Pinchflat.Sources.Source do
  @moduledoc """
  The Source schema.
  """

  use Ecto.Schema
  import Ecto.Changeset
  import Pinchflat.Utils.ChangesetUtils

  alias __MODULE__
  alias Pinchflat.Repo
  alias Pinchflat.Tasks.Task
  alias Pinchflat.Media.MediaItem
  alias Pinchflat.Profiles.MediaProfile
  alias Pinchflat.Metadata.SourceMetadata

  @allowed_fields ~w(
    enabled
    collection_name
    collection_id
    collection_type
    custom_name
    description
    nfo_filepath
    poster_filepath
    fanart_filepath
    banner_filepath
    series_directory
    index_frequency_minutes
    fast_index
    cookie_behaviour
    download_media
    last_indexed_at
    original_url
    download_cutoff_date
    retention_period_days
    title_filter_regex
    media_profile_id
    output_path_template_override
    media_storage_directory
    media_urls
    prune_removed_videos
    marked_for_deletion_at
    min_duration_seconds
    max_duration_seconds
  )a

  # Expensive API calls are made when a source is inserted/updated so
  # we want to ensure that the source is valid before making the call.
  # This way, we check that the other attributes are valid before ensuring
  # that all fields are valid. This is still only one DB insert but it's
  # a two-stage validation process to fail fast before the API call.
  @initially_required_fields ~w(
    index_frequency_minutes
    fast_index
    download_media
    original_url
    media_profile_id
  )a

  @pre_insert_required_fields @initially_required_fields ++
                                ~w(
                                  uuid
                                  custom_name
                                  collection_name
                                  collection_id
                                  collection_type
                                )a

  schema "sources" do
    field :enabled, :boolean, default: true
    # This is _not_ used as the primary key or internally in the database
    # relations. This is only used to prevent an enumeration attack on the streaming
    # and RSS feed endpoints since those _must_ be public (ie: no basic auth)
    field :uuid, Ecto.UUID

    field :custom_name, :string
    field :description, :string
    field :collection_name, :string
    field :collection_id, :string
    field :collection_type, Ecto.Enum, values: [:channel, :playlist, :videos]
    field :index_frequency_minutes, :integer, default: 60 * 24
    field :fast_index, :boolean, default: false
    field :cookie_behaviour, Ecto.Enum, values: [:disabled, :when_needed, :all_operations], default: :disabled
    field :download_media, :boolean, default: true
    field :last_indexed_at, :utc_datetime
    # Only download media items that were published after this date
    field :download_cutoff_date, :date
    field :retention_period_days, :integer
    field :original_url, :string
    field :title_filter_regex, :string
    field :output_path_template_override, :string
    # For a `:videos` source: the user-supplied newline-separated list of individual video URLs.
    field :media_urls, :string
    # For a `:videos` source: when true, saving a shorter list deletes the media items (and files)
    # whose URL is no longer present. When false, removed links keep their downloaded files.
    field :prune_removed_videos, :boolean, default: false
    # Optional per-source base directory (absolute path, confined to :media_directory). When set,
    # all of this source's outputs are written under it instead of the global media directory.
    field :media_storage_directory, :string

    field :min_duration_seconds, :integer
    field :max_duration_seconds, :integer

    field :series_directory, :string
    field :nfo_filepath, :string
    field :poster_filepath, :string
    field :fanart_filepath, :string
    field :banner_filepath, :string

    field :marked_for_deletion_at, :utc_datetime

    belongs_to :media_profile, MediaProfile

    has_one :metadata, SourceMetadata, on_replace: :update

    has_many :tasks, Task
    has_many :media_items, MediaItem, foreign_key: :source_id

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(source, attrs, validation_stage) do
    source
    |> cast(attrs, @allowed_fields)
    |> force_fast_index_off_for_videos()
    |> dynamic_default(:custom_name, fn cs -> get_field(cs, :collection_name) end)
    |> dynamic_default(:uuid, fn _ -> Ecto.UUID.generate() end)
    |> then(&validate_required(&1, required_fields_for(&1, validation_stage)))
    |> validate_title_regex()
    |> validate_min_and_max_durations()
    |> validate_and_confine_storage_directory()
    |> validate_media_urls()
    |> validate_number(:retention_period_days, greater_than_or_equal_to: 0)
    # Ensures it ends with `.{{ ext }}` or `.%(ext)s` or similar (with a little wiggle room)
    |> validate_format(:output_path_template_override, MediaProfile.ext_regex(), message: "must end with .{{ ext }}")
    |> validate_original_url_format()
    |> cast_assoc(:metadata, with: &SourceMetadata.changeset/2, required: false)
    |> unique_constraint([:collection_id, :media_profile_id, :title_filter_regex], error_key: :original_url)
  end

  # A `:videos` source has no single collection URL — `original_url` is synthesized server-side, so
  # it isn't required at the fail-fast `:initial` stage; instead the URL list is required.
  defp required_fields_for(changeset, validation_stage) do
    base = if validation_stage == :initial, do: @initially_required_fields, else: @pre_insert_required_fields

    if get_field(changeset, :collection_type) == :videos do
      (base -- [:original_url]) ++ [:media_urls]
    else
      base
    end
  end

  # Splits a `:videos` source's raw URL list into individual URLs (URLs never contain whitespace).
  def parse_media_urls(%Source{media_urls: text}), do: parse_media_urls(text)
  def parse_media_urls(text) when is_binary(text), do: String.split(text, ~r/\s+/, trim: true)
  def parse_media_urls(_), do: []

  @doc false
  def index_frequency_when_fast_indexing do
    # 30 days in minutes
    60 * 24 * 30
  end

  @doc false
  def fast_index_frequency do
    # minutes
    10
  end

  @doc false
  def filepath_attributes do
    ~w(nfo_filepath fanart_filepath poster_filepath banner_filepath)a
  end

  @doc false
  def json_exluded_fields do
    ~w(__meta__ __struct__ metadata tasks media_items)a
  end

  def youtube_channel_or_playlist_regex do
    # Validate that the original URL is not a video URL
    # Also matches if the string does NOT contain youtube.com or youtu.be. This preserves my tenuous support
    # for non-youtube sources.
    ~r<^(?:(?!youtube\.com/(watch|shorts|embed)|youtu\.be).)*$>
  end

  defp validate_title_regex(%{changes: %{title_filter_regex: regex}} = changeset) when is_binary(regex) do
    case Ecto.Adapters.SQL.query(Repo, "SELECT regexp_like('', ?)", [regex]) do
      {:ok, _} -> changeset
      _ -> add_error(changeset, :title_filter_regex, "is invalid")
    end
  end

  defp validate_title_regex(changeset), do: changeset

  # The channel/playlist regex rejects individual-video URLs, so it must not run for `:videos`.
  defp validate_original_url_format(changeset) do
    if get_field(changeset, :collection_type) == :videos do
      changeset
    else
      validate_format(changeset, :original_url, youtube_channel_or_playlist_regex(),
        message: "must be a channel or playlist URL"
      )
    end
  end

  # For a `:videos` source, require at least one line and that each line is a http(s):// URL.
  defp validate_media_urls(changeset) do
    if get_field(changeset, :collection_type) == :videos do
      urls = changeset |> get_field(:media_urls) |> parse_media_urls()

      cond do
        urls == [] -> add_error(changeset, :media_urls, "add at least one video URL")
        Enum.all?(urls, &(&1 =~ ~r{^https?://}i)) -> changeset
        true -> add_error(changeset, :media_urls, "every line must be a http:// or https:// URL")
      end
    else
      changeset
    end
  end

  # A `:videos` source has no RSS feed, so fast indexing can never work — force it off.
  defp force_fast_index_off_for_videos(changeset) do
    if get_field(changeset, :collection_type) == :videos do
      put_change(changeset, :fast_index, false)
    else
      changeset
    end
  end

  # The storage directory is a SUBFOLDER under the downloads base (`:media_directory`). We store the
  # relative subpath (e.g. "Music/Podcasts"), confined so it can't escape the base via `../`. A blank
  # value (or the base itself) clears the override, reverting to the base directory.
  defp validate_and_confine_storage_directory(changeset) do
    case get_change(changeset, :media_storage_directory) do
      nil ->
        changeset

      dir ->
        case confine_subdir(dir) do
          {:ok, nil} -> put_change(changeset, :media_storage_directory, nil)
          {:ok, sub} -> put_change(changeset, :media_storage_directory, sub)
          {:error, _} -> add_error(changeset, :media_storage_directory, "must be inside the downloads directory")
        end
    end
  end

  defp confine_subdir(dir) do
    root = Path.expand(Application.get_env(:pinchflat, :media_directory))

    case String.trim(to_string(dir)) do
      "" ->
        {:ok, nil}

      trimmed ->
        candidate = root |> Path.join(String.trim_leading(trimmed, "/")) |> Path.expand()

        cond do
          candidate == root -> {:ok, nil}
          String.starts_with?(candidate, root <> "/") -> {:ok, Path.relative_to(candidate, root)}
          true -> {:error, :unsafe}
        end
    end
  end

  defp validate_min_and_max_durations(changeset) do
    min_duration = get_change(changeset, :min_duration_seconds)
    max_duration = get_change(changeset, :max_duration_seconds)

    case {min_duration, max_duration} do
      {min, max} when is_nil(min) or is_nil(max) -> changeset
      {min, max} when min >= max -> add_error(changeset, :max_duration_seconds, "must be greater than minumum duration")
      _ -> changeset
    end
  end

  defimpl Jason.Encoder, for: Source do
    def encode(value, opts) do
      value
      |> Repo.preload(:media_profile)
      |> Map.drop(Source.json_exluded_fields())
      |> Jason.Encode.map(opts)
    end
  end
end
