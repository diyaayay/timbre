defmodule Timbre.TranscriptionTest do
  use Timbre.DataCase, async: false

  import Timbre.WavFixtures
  alias Timbre.{Recordings, Transcription}

  test "run/1 stores transcript, summary and title on success" do
    {:ok, rec} = Recordings.create_recording(%{"data" => one_second_wav()})
    {:ok, done} = Transcription.run(rec.id)

    assert done.transcription_status == "done"
    assert done.transcript =~ "fake transcript"
    assert done.ai_title == "Fake title"
    assert done.summary =~ "Summary of:"
    assert done.transcription_error == nil
  end

  test "run/1 records a failure instead of raising" do
    {:ok, rec} = Recordings.create_recording(%{"data" => wav([])})
    {:ok, failed} = Transcription.run(rec.id)

    assert failed.transcription_status == "failed"
    assert failed.transcription_error == "no audio to transcribe"
    assert failed.transcript == nil
  end

  test "run/1 keeps the transcript when only the summary fails" do
    # The fake fails to summarise transcripts that start with "unsummarisable";
    # it produces that transcript for a clip of exactly 1000 samples.
    {:ok, rec} = Recordings.create_recording(%{"data" => wav(List.duplicate(0, 1000))})
    {:ok, failed} = Transcription.run(rec.id)

    assert failed.transcription_status == "failed"
    assert failed.transcript =~ "unsummarisable"
    assert failed.summary == nil
  end

  test "request/1 is idempotent while a job is pending" do
    {:ok, rec} = Recordings.create_recording(%{"data" => one_second_wav()})
    {:ok, pending} = Transcription.request(rec)
    {:ok, again} = Transcription.request(pending)

    assert again.transcription_status == "pending"
    assert length(Task.Supervisor.children(Timbre.TaskSupervisor)) <= 1
    await_background_jobs()
  end

  test "a provider that raises leaves the recording failed, not pending" do
    {:ok, rec} = Recordings.create_recording(%{"data" => wav(List.duplicate(0, 1002))})
    {:ok, _pending} = Transcription.request(rec)
    await_background_jobs()

    failed = Recordings.get_recording!(rec.id)
    assert failed.transcription_status == "failed"
    assert failed.transcription_error =~ "provider exploded"
  end

  test "request/1 marks the recording pending and the work completes in the background" do
    {:ok, rec} = Recordings.create_recording(%{"data" => one_second_wav()})
    {:ok, pending} = Transcription.request(rec)
    assert pending.transcription_status == "pending"

    await_background_jobs()
    assert Recordings.get_recording!(rec.id).transcription_status == "done"
  end

  test "the list carries the transcription fields" do
    {:ok, rec} = Recordings.create_recording(%{"data" => one_second_wav()})
    {:ok, _} = Transcription.run(rec.id)

    assert [%{transcription_status: "done", ai_title: "Fake title"}] =
             Recordings.list_recordings()
  end
end
