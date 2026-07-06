defmodule Pinchflat.Repo.Migrations.AddVideoListToSources do
  use Ecto.Migration

  def change do
    alter table(:sources) do
      add :media_urls, :text
      add :prune_removed_videos, :boolean, default: false, null: false
    end
  end
end
