defmodule TimbreWeb.SessionChannelTest do
  use TimbreWeb.ChannelCase, async: false

  alias Timbre.{Recordings, Sessions}

  # 100 ms of a constant value at 48 kHz, as 16-bit PCM.
  defp pcm_ms(ms, value), do: :binary.copy(<<value::little-signed-16>>, 48 * ms)

  defp join_session(slug, name) do
    {:ok, reply, socket} =
      socket(TimbreWeb.UserSocket, nil, %{})
      |> subscribe_and_join(TimbreWeb.SessionChannel, "session:#{slug}", %{"name" => name})

    {reply, socket}
  end

  setup do
    {:ok, session} = Sessions.create_session()
    %{slug: session.slug}
  end

  test "joining an open session returns an id and the required rate", %{slug: slug} do
    {reply, _socket} = join_session(slug, "Diya")
    assert %{participant_id: id, sample_rate: 48_000} = reply
    assert is_binary(id)
  end

  test "presence announces who is in the room", %{slug: slug} do
    {_reply, _socket} = join_session(slug, "Diya")
    assert_push "presence_state", state
    assert [%{metas: [%{name: "Diya"}]}] = Map.values(state)
  end

  test "rejects unknown and already mixed sessions, and the wrong rate", %{slug: slug} do
    assert {:error, %{reason: "no such session"}} =
             socket(TimbreWeb.UserSocket, nil, %{})
             |> subscribe_and_join(TimbreWeb.SessionChannel, "session:nope", %{})

    assert {:error, %{reason: reason}} =
             socket(TimbreWeb.UserSocket, nil, %{})
             |> subscribe_and_join(TimbreWeb.SessionChannel, "session:#{slug}", %{
               "sample_rate" => 44_100
             })

    assert reason =~ "48000"

    {:ok, rec} = Recordings.create_recording(%{"data" => Timbre.WavFixtures.wav()})
    {:ok, _} = Sessions.mark_mixed(slug, rec)

    assert {:error, %{reason: "this session has already been mixed"}} =
             socket(TimbreWeb.UserSocket, nil, %{})
             |> subscribe_and_join(TimbreWeb.SessionChannel, "session:#{slug}", %{})
  end

  test "finish mixes every participant's audio into one saved recording", %{slug: slug} do
    {_, alice} = join_session(slug, "Alice")
    {_, bob} = join_session(slug, "Bob")

    push(alice, "chunk", {:binary, pcm_ms(100, 1_000)})
    push(bob, "chunk", {:binary, pcm_ms(100, 2_000)})
    # Let the casts land before finishing.
    _ = :sys.get_state(GenServer.whereis({:via, Registry, {Timbre.Sessions.Registry, slug}}))

    ref = push(alice, "finish", %{})
    assert_reply ref, :ok
    assert_broadcast "mixed", %{data: %{id: id, title: title}}

    assert title =~ "Alice" and title =~ "Bob"
    recording = Recordings.get_recording!(id)
    assert recording.sample_rate == 48_000
    # Both streamed 100 ms starting at the same moment: ~100 ms, summed.
    assert recording.duration_ms in 100..105
    # Read from the middle: the two first chunks reach the server a moment
    # apart, so the very start of the mix can hold one voice alone.
    <<_header::binary-44, _::binary-size(48 * 50 * 2), middle::little-signed-16, _::binary>> =
      recording.data

    assert middle == 3_000

    assert Sessions.get_session_by_slug(slug).status == "mixed"
  end

  test "a second finish after the mix reports it instead of crashing", %{slug: slug} do
    {_, alice} = join_session(slug, "Alice")
    {_, bob} = join_session(slug, "Bob")
    push(alice, "chunk", {:binary, pcm_ms(10, 100)})
    _ = :sys.get_state(GenServer.whereis({:via, Registry, {Timbre.Sessions.Registry, slug}}))

    assert_reply push(alice, "finish", %{}), :ok
    ref = push(bob, "finish", %{})
    assert_reply ref, :error, %{reason: "this session has already been mixed"}
  end

  test "finish with no audio is an error and keeps the session open", %{slug: slug} do
    {_, socket} = join_session(slug, "Alone")
    ref = push(socket, "finish", %{})
    assert_reply ref, :error, %{reason: reason}
    assert reason =~ "nobody has streamed"
    assert Sessions.get_session_by_slug(slug).status == "open"
  end
end
