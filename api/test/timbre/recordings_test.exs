defmodule Timbre.RecordingsTest do
  use Timbre.DataCase, async: false

  import Timbre.WavFixtures
  alias Timbre.Recordings
  alias Timbre.Recordings.Recording

  describe "create_recording/1" do
    test "derives metadata from the bytes" do
      wav = one_second_wav()

      assert {:ok, %Recording{} = rec} =
               Recordings.create_recording(%{"title" => "Hello", "data" => wav})

      assert rec.title == "Hello"
      assert rec.mime_type == "audio/wav"
      assert rec.sample_rate == 48_000
      assert rec.duration_ms == 1_000
      assert rec.byte_size == byte_size(wav)
      assert rec.data == wav
    end

    test "fills in a title when none is given" do
      assert {:ok, rec} = Recordings.create_recording(%{"data" => wav()})
      assert rec.title == "Untitled recording"

      assert {:ok, rec} = Recordings.create_recording(%{"title" => "   ", "data" => wav()})
      assert rec.title == "Untitled recording"
    end

    test "rejects a missing body" do
      assert {:error, changeset} = Recordings.create_recording(%{"title" => "x"})
      assert %{data: ["can't be blank"]} = errors_on(changeset)
    end

    test "rejects bytes that are not 16-bit mono WAV" do
      assert {:error, changeset} = Recordings.create_recording(%{"data" => "not audio"})
      assert %{data: ["not a RIFF/WAVE file"]} = errors_on(changeset)

      assert {:error, changeset} =
               Recordings.create_recording(%{"data" => wav([0, 0], channels: 2)})

      assert %{data: [msg]} = errors_on(changeset)
      assert msg =~ "expected 16-bit mono PCM"
    end

    test "rejects an over-long title" do
      long = String.duplicate("a", 121)

      assert {:error, changeset} =
               Recordings.create_recording(%{"title" => long, "data" => wav()})

      assert %{title: [_]} = errors_on(changeset)
    end
  end

  describe "list_recordings/0" do
    test "returns metadata only, newest first" do
      {:ok, first} = Recordings.create_recording(%{"title" => "first", "data" => wav()})
      {:ok, second} = Recordings.create_recording(%{"title" => "second", "data" => wav()})

      assert [%{id: id2, title: "second"}, %{id: id1, title: "first"}] =
               Recordings.list_recordings()

      assert id1 == first.id and id2 == second.id

      [row | _] = Recordings.list_recordings()
      refute Map.has_key?(row, :data)

      assert Map.keys(row) |> Enum.sort() ==
               [:byte_size, :duration_ms, :id, :inserted_at, :mime_type, :sample_rate, :title]
    end

    test "is empty when nothing is saved" do
      assert Recordings.list_recordings() == []
    end
  end

  describe "get_recording!/1 and delete_recording/1" do
    test "round-trips and deletes" do
      {:ok, rec} = Recordings.create_recording(%{"data" => one_second_wav()})
      assert Recordings.get_recording!(rec.id).data == one_second_wav()

      assert {:ok, _} = Recordings.delete_recording(rec)
      assert_raise Ecto.NoResultsError, fn -> Recordings.get_recording!(rec.id) end
    end
  end
end
