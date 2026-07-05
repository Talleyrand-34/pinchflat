# Demo seed for the Downloads dashboard (dev). Inserts sources + media items in varied states
# via direct Repo inserts so no indexing/yt-dlp side effects are triggered. Safe to re-run: it
# clears prior demo rows first. Not part of the app; used for local/Playwright verification.
alias Pinchflat.Repo
alias Pinchflat.Sources.Source
alias Pinchflat.Media
alias Pinchflat.Profiles

import Ecto.Query

# Clean previous demo data (by our marker prefix on collection_id)
demo_prefix = "DEMO-"
demo_source_ids = Repo.all(from s in Source, where: like(s.collection_id, ^"#{demo_prefix}%"), select: s.id)
Repo.delete_all(from m in Pinchflat.Media.MediaItem, where: m.source_id in ^demo_source_ids)
Repo.delete_all(from s in Source, where: s.id in ^demo_source_ids)

{:ok, profile} =
  case Repo.one(from p in Profiles.MediaProfile, where: p.name == "Demo Profile", limit: 1) do
    nil -> Profiles.create_media_profile(%{name: "Demo Profile", output_path_template: "{{title}}.{{ext}}"})
    p -> {:ok, p}
  end

make_source = fn name, type, download_media ->
  {:ok, source} =
    %Source{}
    |> Source.changeset(
      %{
        collection_name: name,
        collection_id: "#{demo_prefix}#{:rand.uniform(1_000_000)}",
        collection_type: type,
        custom_name: name,
        original_url: "https://www.youtube.com/@#{String.replace(name, " ", "")}",
        media_profile_id: profile.id,
        index_frequency_minutes: 0,
        download_media: download_media,
        enabled: true
      },
      :pre_insert
    )
    |> Repo.insert()

  source
end

mk_item = fn source, title, attrs ->
  base = %{
    title: title,
    media_id: Base.encode16(:crypto.strong_rand_bytes(6)),
    original_url: "https://www.youtube.com/watch?v=#{Base.url_encode64(:crypto.strong_rand_bytes(6))}",
    livestream: false,
    short_form_content: false,
    source_id: source.id,
    uploaded_at: DateTime.add(DateTime.utc_now(), -:rand.uniform(300), :day)
  }

  {:ok, _} = Media.create_media_item(Map.merge(base, attrs))
end

fireship = make_source.("Fireship Lab", "channel", true)
analog = make_source.("The Analog Archive", "playlist", false)
deepfield = make_source.("Deep Field Astronomy", "channel", true)

# Fireship: downloaded + pending + error
for i <- 1..6, do: mk_item.(fireship, "Downloaded video #{i}", %{media_filepath: "/video/f#{i}.mp4", media_size_bytes: 1_200_000_000 + i * 5_000_000})
for i <- 1..3, do: mk_item.(fireship, "Queued video #{i}", %{media_filepath: nil})
mk_item.(fireship, "Broken download", %{media_filepath: nil, last_error: "HTTP Error 403"})

# Analog Archive (stopped): all downloaded
for i <- 1..4, do: mk_item.(analog, "Roll #{i}", %{media_filepath: "/video/a#{i}.mp4", media_size_bytes: 400_000_000})

# Deep Field: pending + ignored
for i <- 1..5, do: mk_item.(deepfield, "Nebula #{i}", %{media_filepath: nil})
mk_item.(deepfield, "Members-only stream", %{media_filepath: nil, prevent_download: true})

IO.puts("Seeded demo dashboard data: #{Repo.aggregate(from(s in Source, where: like(s.collection_id, ^"#{demo_prefix}%")), :count)} sources")
