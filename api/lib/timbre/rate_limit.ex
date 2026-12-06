defmodule Timbre.RateLimit do
  @moduledoc """
  Fixed-window request counters in an ETS table.

  A key gets `limit` hits per window; the window is the clock divided by its
  length, so every caller agrees on where it starts without storing anything
  per key beyond a count. A fixed window can let through up to twice the
  limit across a boundary, which is fine for protecting a quota and not
  worth a sliding window's bookkeeping.

  The counts live in this node's memory. That fits one container; several
  nodes would each count separately.
  """
  use GenServer

  @table __MODULE__
  @sweep_every :timer.minutes(1)

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc """
  Count one request against a configured bucket, for one client.

  Each bucket has two limits, set in config: one per client, so a single
  caller cannot take every slot, and one for the whole server, so the day's
  quota cannot be spent whatever the clients look like. The client's limit
  is checked first, so a client that is already over its own does not also
  use up the shared one.
  """
  def check(bucket, client) do
    limits = Application.fetch_env!(:timbre, __MODULE__) |> Keyword.fetch!(bucket)
    {client_limit, client_window} = Keyword.fetch!(limits, :per_client)
    {total_limit, total_window} = Keyword.fetch!(limits, :total)

    with :ok <- hit({bucket, client}, client_limit, client_window) do
      hit({bucket, :total}, total_limit, total_window)
    end
  end

  @doc "How long a refused caller has to wait, in words."
  def wait(seconds) when seconds < 90, do: "#{seconds} seconds"
  def wait(seconds) when seconds < 5400, do: "#{round(seconds / 60)} minutes"
  def wait(seconds), do: "#{round(seconds / 3600)} hours"

  @doc """
  Count one hit against `key`. Returns `:ok` while the key is within `limit`
  for the current window, otherwise `{:error, seconds}` with the time until
  the window ends.
  """
  def hit(key, limit, window_ms, now \\ System.system_time(:millisecond)) do
    window = div(now, window_ms)
    expires = (window + 1) * window_ms

    # Atomic, so concurrent requests cannot both read the same count.
    count = :ets.update_counter(@table, {key, window}, {2, 1}, {{key, window}, 0, expires})

    if count <= limit, do: :ok, else: {:error, max(ceil((expires - now) / 1000), 1)}
  end

  @impl true
  def init(_opts) do
    :ets.new(@table, [:named_table, :public, write_concurrency: true])
    schedule_sweep()
    {:ok, nil}
  end

  @impl true
  def handle_info(:sweep, state) do
    sweep(System.system_time(:millisecond))
    schedule_sweep()
    {:noreply, state}
  end

  @doc false
  # Without this every client that ever called would keep a row forever.
  def sweep(now) do
    :ets.select_delete(@table, [{{:_, :_, :"$1"}, [{:"=<", :"$1", now}], [true]}])
  end

  defp schedule_sweep, do: Process.send_after(self(), :sweep, @sweep_every)
end
