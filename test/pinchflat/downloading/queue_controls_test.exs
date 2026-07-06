defmodule Pinchflat.Downloading.QueueControlsTest do
  use Pinchflat.DataCase

  alias Pinchflat.Settings
  alias Pinchflat.Downloading.QueueControls

  # Stub Oban so we can assert on the queue ops without a running queue (test env is
  # `testing: :manual`). Records calls by messaging the test process.
  defmodule ObanStub do
    def pause_queue(opts), do: relay({:pause, opts})
    def resume_queue(opts), do: relay({:resume, opts})
    def scale_queue(opts), do: relay({:scale, opts})

    def cancel_all_jobs(_query) do
      relay(:cancel_all)
      {:ok, 3}
    end

    defp relay(msg) do
      case Application.get_env(:pinchflat, :oban_stub_pid) do
        pid when is_pid(pid) -> send(pid, msg)
        _ -> :noop
      end

      :ok
    end
  end

  setup do
    Application.put_env(:pinchflat, :oban_module, ObanStub)
    Application.put_env(:pinchflat, :oban_stub_pid, self())

    on_exit(fn ->
      Application.delete_env(:pinchflat, :oban_module)
      Application.delete_env(:pinchflat, :oban_stub_pid)
    end)

    :ok
  end

  describe "stop_all/0" do
    test "cancels active download jobs and reports the count" do
      assert {:ok, 3} = QueueControls.stop_all()
      assert_received :cancel_all
    end
  end

  describe "hard_reset/0" do
    test "cancels jobs, re-initializes the queue, and rescales" do
      assert {:ok, 3} = QueueControls.hard_reset()

      assert_received :cancel_all
      assert_received {:pause, [queue: :media_fetching]}
      assert_received {:resume, [queue: :media_fetching]}
      assert_received {:scale, [queue: :media_fetching, limit: _]}
      assert Settings.get!(:downloads_paused) == false
    end
  end

  describe "pause/0 and resume/0" do
    test "pause holds the queue and persists downloads_paused: true" do
      assert :ok = QueueControls.pause()
      assert_received {:pause, [queue: :media_fetching]}
      assert Settings.get!(:downloads_paused) == true
    end

    test "resume resumes the queue and persists downloads_paused: false" do
      Settings.set(downloads_paused: true)

      assert :ok = QueueControls.resume()
      assert_received {:resume, [queue: :media_fetching]}
      assert Settings.get!(:downloads_paused) == false
    end
  end

  describe "set_concurrency/1" do
    test "scales the queue and persists the value" do
      assert {:ok, 4} = QueueControls.set_concurrency(4)
      assert_received {:scale, [queue: :media_fetching, limit: 4]}
      assert Settings.get!(:download_concurrency) == 4
    end

    test "clamps up to the minimum but has no maximum" do
      {min, :infinity} = QueueControls.concurrency_bounds()

      assert {:ok, ^min} = QueueControls.set_concurrency(0)
      assert {:ok, 500} = QueueControls.set_concurrency(500)
    end
  end

  describe "apply_persisted_state/0" do
    test "seeds concurrency from the env limit when unset and applies pause state" do
      env_limit = QueueControls.env_configured_limit()
      assert Settings.get!(:download_concurrency) == nil

      assert :ok = QueueControls.apply_persisted_state()

      assert_received {:scale, [queue: :media_fetching, limit: ^env_limit]}
      # not paused by default → resume
      assert_received {:resume, [queue: :media_fetching]}
      assert Settings.get!(:download_concurrency) == env_limit
    end

    test "re-applies a persisted paused + concurrency state" do
      Settings.set(download_concurrency: 5)
      Settings.set(downloads_paused: true)

      assert :ok = QueueControls.apply_persisted_state()
      assert_received {:scale, [queue: :media_fetching, limit: 5]}
      assert_received {:pause, [queue: :media_fetching]}
    end
  end
end
