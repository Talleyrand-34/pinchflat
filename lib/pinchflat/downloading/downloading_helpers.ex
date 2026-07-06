defmodule Pinchflat.Downloading.DownloadingHelpers do
  @moduledoc """
  Methods for helping download media

  Many of these methods are made to be kickoff or be consumed by workers.
  """

  require Logger

  use Pinchflat.Media.MediaQuery

  alias Pinchflat.Repo
  alias Pinchflat.Media
  alias Pinchflat.Tasks
  alias Pinchflat.Tasks.TasksQuery
  alias Pinchflat.Sources.Source
  alias Pinchflat.Media.MediaItem
  alias Pinchflat.Downloading.MediaDownloadWorker

  @doc """
  Starts tasks for downloading media for any of a sources _pending_ media items.
  Jobs are not enqueued if the source is set to not download media. This will return :ok.

  NOTE: this starts a download for each media item that is pending,
  not just the ones that were indexed in this job run. This should ensure
  that any stragglers are caught if, for some reason, they weren't enqueued
  or somehow got de-queued.

  Returns :ok
  """
  def enqueue_pending_download_tasks(source, job_opts \\ [])

  def enqueue_pending_download_tasks(%Source{download_media: true} = source, job_opts) do
    source
    |> Media.list_pending_media_items_for()
    |> Enum.each(&MediaDownloadWorker.kickoff_with_task(&1, %{}, job_opts))
  end

  def enqueue_pending_download_tasks(%Source{download_media: false}, _job_opts) do
    :ok
  end

  @doc """
  Returns the ids of media items whose download job is currently executing. Powers the downloads
  dashboard's "downloading now" banner and the per-item "Downloading" status. Sourced from Oban
  job state (there is no downloading flag on the media item itself).

  Returns [integer()]
  """
  def executing_media_item_ids do
    worker = Oban.Worker.to_string(MediaDownloadWorker)

    TasksQuery.new()
    |> join(:inner, [t], j in assoc(t, :job))
    |> where([t, j], j.state == "executing" and j.worker == ^worker and not is_nil(t.media_item_id))
    |> select([t], t.media_item_id)
    |> Repo.all()
  end

  @doc """
  Enqueues download jobs for up to `limit` of a source's pending media items, oldest upload
  first. Powers the downloads dashboard's "request N more" action: it downloads exactly the
  next N un-downloaded uploads on demand, using `force: true` so it works even when the source
  is otherwise stopped (`download_media: false`). Oban uniqueness makes re-requesting items that
  are already queued a safe no-op.

  Returns {:ok, count} where count is the number of jobs actually enqueued.
  """
  def enqueue_next_pending_download_tasks(%Source{} = source, limit, job_opts \\ [])
      when is_integer(limit) and limit > 0 do
    items = Media.list_pending_media_items_for(source, limit: limit)
    Enum.each(items, &MediaDownloadWorker.kickoff_with_task(&1, %{"force" => true}, job_opts))

    {:ok, length(items)}
  end

  @doc """
  Deletes ALL pending tasks for a source's media items.

  Returns :ok
  """
  def dequeue_pending_download_tasks(%Source{} = source) do
    source
    |> Media.list_pending_media_items_for()
    |> Enum.each(&Tasks.delete_pending_tasks_for/1)
  end

  @doc """
  Takes a single media item and enqueues a download job if the media should be
  downloaded, based on the source's download settings and whether media is
  considered pending.

  Returns {:ok, %Task{}} | {:error, :should_not_download} | {:error, any()}
  """
  def kickoff_download_if_pending(%MediaItem{} = media_item, job_opts \\ []) do
    media_item = Repo.preload(media_item, :source)

    if media_item.source.download_media && Media.pending_download?(media_item) do
      Logger.info("Kicking off download for media item ##{media_item.id} (#{media_item.media_id})")

      MediaDownloadWorker.kickoff_with_task(media_item, %{}, job_opts)
    else
      {:error, :should_not_download}
    end
  end

  @doc """
  For a given source, enqueues download jobs for all media items _that have already been downloaded_.

  This is useful for when a source's download settings have changed and you want to run through all
  existing media and retry the download. For instance, if the source didn't originally download thumbnails
  and you've changed the source to download them, you can use this to download all the thumbnails for
  existing media items.

  NOTE: does not delete existing files whatsoever. Does not overwrite the existing media file if it exists
  at the location it expects. Will cause a full redownload of everything if the output template has changed

  NOTE: unrelated to the MediaQualityUpgradeWorker, which is for redownloading media items for quality upgrades
  or improved sponsorblock segments

  Returns [{:ok, %Task{}} | {:error, any()}]
  """
  def kickoff_redownload_for_existing_media(%Source{} = source) do
    MediaQuery.new()
    |> MediaQuery.require_assoc(:media_profile)
    |> where(
      ^dynamic(
        [m, s, mp],
        ^MediaQuery.for_source(source) and
          ^MediaQuery.downloaded() and
          not (^MediaQuery.download_prevented())
      )
    )
    |> Repo.all()
    |> Enum.map(&MediaDownloadWorker.kickoff_with_task/1)
  end

  @doc """
  Re-enqueues download jobs for every media item of a source whose last download attempt errored
  and which is still un-downloaded and not download-prevented. Powers the downloads dashboard's
  "retry all errored" action. Uses `force: true` so it works even when the source is stopped.

  Returns {:ok, count} where count is the number of jobs enqueued.
  """
  def retry_errored_downloads_for(%Source{} = source) do
    items =
      MediaQuery.new()
      |> where(
        ^dynamic(
          [m],
          ^MediaQuery.for_source(source) and
            ^MediaQuery.errored() and
            is_nil(m.media_filepath) and
            not (^MediaQuery.download_prevented())
        )
      )
      |> Repo.all()

    Enum.each(items, &MediaDownloadWorker.kickoff_with_task(&1, %{"force" => true}))

    {:ok, length(items)}
  end

  @doc """
  Re-enqueues a download job for a single media item, forcing the download even when the source is
  stopped. Powers the downloads dashboard's per-item "retry" action.

  Returns {:ok, %Task{}} | {:error, any()}
  """
  def retry_download(%MediaItem{} = media_item) do
    MediaDownloadWorker.kickoff_with_task(media_item, %{"force" => true})
  end
end
