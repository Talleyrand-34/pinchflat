defmodule Pinchflat.Repo.Migrations.AddDownloadControlsToSettings do
  use Ecto.Migration

  def change do
    alter table(:settings) do
      # Persisted downloads-dashboard controls. `download_concurrency` is nullable; when nil the
      # boot task seeds it from the env-configured media_fetching queue limit.
      add :download_concurrency, :integer
      add :downloads_paused, :boolean, default: false, null: false
    end
  end
end
