defmodule Timbre.Sessions.Server do
  @moduledoc """
  One process per live session. Buffers each participant's PCM in memory
  along with the moment they started streaming, and on `finish` hands the
  buffers to the mixer and saves the result as a recording.

  Started on demand under `Timbre.Sessions.Supervisor` and found through
  `Timbre.Sessions.Registry` by slug, so the channel never holds a pid.
  Memory is bounded: a participant's buffer stops growing at `@max_ms`.
  """
  use GenServer, restart: :temporary

  alias Timbre.Recordings
  alias Timbre.Sessions
  alias Timbre.Sessions.Mixer

  @sample_rate 48_000
  @bytes_per_ms div(@sample_rate * 2, 1000)
  @max_ms 10 * 60 * 1000
  # A session with no traffic for this long is abandoned; drop its buffers.
  # The database row stays open, so the link still works and starts fresh.
  @idle_ms 30 * 60 * 1000

  def sample_rate, do: @sample_rate

  # -- client -----------------------------------------------------------------

  def start_link(slug), do: GenServer.start_link(__MODULE__, slug, name: via(slug))

  @doc "Start the server for `slug` if it is not already running."
  def ensure_started(slug) do
    case DynamicSupervisor.start_child(Timbre.Sessions.Supervisor, {__MODULE__, slug}) do
      {:ok, _pid} -> :ok
      {:error, {:already_started, _pid}} -> :ok
    end
  end

  def join(slug, participant_id, name),
    do: GenServer.call(via(slug), {:join, participant_id, name})

  @doc "Append a binary of 16-bit mono PCM for a participant."
  def push(slug, participant_id, pcm) when is_binary(pcm),
    do: GenServer.cast(via(slug), {:push, participant_id, pcm})

  @doc "Mix everything received so far and save it. Stops the server."
  def finish(slug) do
    GenServer.call(via(slug), :finish, 60_000)
  catch
    # Someone else's finish stopped the server first; the `mixed` broadcast
    # is already on its way to everyone, including this caller.
    :exit, {:noproc, _} -> {:error, :already_finished}
  end

  defp via(slug), do: {:via, Registry, {Timbre.Sessions.Registry, slug}}

  # -- server -----------------------------------------------------------------

  @impl true
  def init(slug) do
    {:ok, %{slug: slug, started_at: nil, participants: %{}}, @idle_ms}
  end

  @impl true
  def handle_info(:timeout, state), do: {:stop, :normal, state}

  @impl true
  def handle_call({:join, id, name}, _from, state) do
    participant = %{name: name, offset_ms: nil, chunks: [], bytes: 0}

    {:reply, :ok,
     put_in(state, [:participants, id], Map.get(state.participants, id, participant)), @idle_ms}
  end

  def handle_call(:finish, _from, state) do
    tracks =
      for {_id, %{offset_ms: offset, chunks: chunks}} <- state.participants, offset != nil do
        %{offset_ms: offset, pcm: chunks |> Enum.reverse() |> IO.iodata_to_binary()}
      end

    result =
      case tracks do
        [] ->
          {:error, :empty}

        _ ->
          pcm = Mixer.mix(tracks, @sample_rate)
          wav = Timbre.Recordings.Wav.encode(pcm, @sample_rate)
          names = state.participants |> Map.values() |> Enum.map(& &1.name) |> Enum.join(", ")

          with {:ok, recording} <-
                 Recordings.create_recording(%{"title" => "Session with #{names}", "data" => wav}),
               {:ok, _session} <- Sessions.mark_mixed(state.slug, recording) do
            {:ok, recording}
          end
      end

    {:stop, :normal, result, state}
  end

  @impl true
  def handle_cast({:push, id, pcm}, state) do
    case state.participants[id] do
      nil ->
        {:noreply, state, @idle_ms}

      %{bytes: bytes} when bytes >= @max_ms * @bytes_per_ms ->
        {:noreply, state, @idle_ms}

      participant ->
        now = System.monotonic_time(:millisecond)
        started_at = state.started_at || now

        participant = %{
          participant
          | offset_ms: participant.offset_ms || now - started_at,
            chunks: [pcm | participant.chunks],
            bytes: participant.bytes + byte_size(pcm)
        }

        {:noreply,
         %{
           state
           | started_at: started_at,
             participants: Map.put(state.participants, id, participant)
         }, @idle_ms}
    end
  end
end
