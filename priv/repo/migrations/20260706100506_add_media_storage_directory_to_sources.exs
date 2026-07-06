defmodule Pinchflat.Repo.Migrations.AddMediaStorageDirectoryToSources do
  use Ecto.Migration

  def change do
    alter table(:sources) do
      add :media_storage_directory, :string
    end
  end
end
