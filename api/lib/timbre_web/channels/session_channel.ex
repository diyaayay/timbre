defmodule TimbreWeb.SessionChannel do
  @moduledoc """
  `session:<slug>`. Each participant joins with a name and streams binary
  frames of 16-bit mono PCM at 48 kHz. Any participant can `finish`, which
  mixes everything received and broadcasts the saved recording to the room.
  """
  use TimbreWeb, :channel

  alias Timbre.Sessions
  alias Timbre.Sessions.Server
  alias TimbreWeb.Presence

  @impl true
  def join("session:" <> slug, params, socket) do
    name = params |> Map.get("name", "") |> String.trim()
    name = if name == "", do: "Guest", else: String.slice(name, 0, 40)

    with %{status: "open"} <- Sessions.get_session_by_slug(slug) || {:error, :not_found},
         :ok <- check_sample_rate(params["sample_rate"]) do
      :ok = Server.ensure_started(slug)
      participant_id = Base.url_encode64(:crypto.strong_rand_bytes(6), padding: false)
      :ok = Server.join(slug, participant_id, name)
      send(self(), :after_join)

      {:ok, %{participant_id: participant_id, sample_rate: Server.sample_rate()},
       assign(socket, slug: slug, participant_id: participant_id, name: name)}
    else
      %{status: "mixed"} -> {:error, %{reason: "this session has already been mixed"}}
      {:error, :not_found} -> {:error, %{reason: "no such session"}}
      {:error, :sample_rate} -> {:error, %{reason: "stream at #{Server.sample_rate()} Hz"}}
    end
  end

  @impl true
  def handle_info(:after_join, socket) do
    {:ok, _} = Presence.track(socket, socket.assigns.participant_id, %{name: socket.assigns.name})
    push(socket, "presence_state", Presence.list(socket))
    {:noreply, socket}
  end

  @impl true
  def handle_in("chunk", {:binary, pcm}, socket) do
    Server.push(socket.assigns.slug, socket.assigns.participant_id, pcm)
    {:noreply, socket}
  end

  # Anything but a binary frame on "chunk" is a client bug; ignore it rather
  # than crash the channel and drop the participant.
  def handle_in("chunk", _not_binary, socket), do: {:noreply, socket}

  def handle_in("finish", _params, socket) do
    case Server.finish(socket.assigns.slug) do
      {:ok, recording} ->
        broadcast!(socket, "mixed", TimbreWeb.RecordingJSON.show(%{recording: recording}))
        {:reply, :ok, socket}

      {:error, :empty} ->
        {:reply, {:error, %{reason: "nobody has streamed any audio yet"}}, socket}

      {:error, :already_finished} ->
        {:reply, {:error, %{reason: "this session has already been mixed"}}, socket}

      {:error, _changeset} ->
        {:reply, {:error, %{reason: "could not save the mixed recording"}}, socket}
    end
  end

  defp check_sample_rate(rate) when rate in [nil, 48_000], do: :ok
  defp check_sample_rate(_), do: {:error, :sample_rate}
end
