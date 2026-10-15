defmodule Timbre.SessionsTest do
  use Timbre.DataCase, async: false

  import Timbre.WavFixtures
  alias Timbre.{Recordings, Sessions}

  test "create_session/0 makes an open session with an unguessable slug" do
    {:ok, a} = Sessions.create_session()
    {:ok, b} = Sessions.create_session()

    assert a.status == "open"
    assert String.length(a.slug) == 10
    refute a.slug == b.slug
    assert Sessions.get_session_by_slug(a.slug).id == a.id
    assert Sessions.get_session_by_slug("nope") == nil
  end

  test "mark_mixed/2 closes the session and links the recording" do
    {:ok, session} = Sessions.create_session()
    {:ok, recording} = Recordings.create_recording(%{"title" => "mix", "data" => wav()})

    {:ok, mixed} = Sessions.mark_mixed(session.slug, recording)
    assert mixed.status == "mixed"
    assert mixed.recording_id == recording.id
  end
end
