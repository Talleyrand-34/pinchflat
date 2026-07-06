defmodule Pinchflat.Media.StorageMigrationWorker do
  @moduledoc false

  use Oban.Worker,
    queue: :local_data,
    tags: ["sources", "local_data"]

  require Logger

  alias __MODULE__
  alias Pinchflat.Tasks
  alias Pinchflat.Sources
  alias Pinchflat.Media.StorageMigration

  @doc """
  Kicks off a storage migration for a source, moving its files from `from_directory` to
  `to_directory`. Tracked as a task so it surfaces in the source's Tasks tab.

  Returns {:ok, %Task{}} | {:error, %Ecto.Changeset{}}
  """
  def kickoff_with_task(source, from_directory, to_directory, opts \\ []) do
    %{id: source.id, from_directory: from_directory, to_directory: to_directory}
    |> StorageMigrationWorker.new(opts)
    |> Tasks.create_job_with_task(source)
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"id" => source_id, "from_directory" => from, "to_directory" => to}}) do
    source = Sources.get_source!(source_id)

    Logger.info("Migrating storage for source ##{source.id}: #{from} -> #{to}")
    StorageMigration.migrate_source_files(source, from, to)

    :ok
  end
end
