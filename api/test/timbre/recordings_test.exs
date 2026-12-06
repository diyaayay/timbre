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

    test "numbers untitled takes from 1" do
      assert {:ok, rec} = Recordings.create_recording(%{"data" => wav()})
      assert rec.title == "Recording 1"

      # Whitespace counts as blank.
      assert {:ok, rec} = Recordings.create_recording(%{"title" => "   ", "data" => wav()})
      assert rec.title == "Recording 2"
    end

    test "suffixes duplicate titles instead of rejecting them" do
      titles =
        for _ <- 1..3 do
          {:ok, rec} = Recordings.create_recording(%{"title" => "take", "data" => wav()})
          rec.title
        end

      assert titles == ["take", "take 2", "take 3"]
    end

    test "fills a gap left by a deleted suffix before going higher" do
      {:ok, _} = Recordings.create_recording(%{"title" => "take", "data" => wav()})
      {:ok, second} = Recordings.create_recording(%{"title" => "take", "data" => wav()})
      {:ok, _} = Recordings.create_recording(%{"title" => "take", "data" => wav()})
      {:ok, _} = Recordings.delete_recording(second)

      {:ok, rec} = Recordings.create_recording(%{"title" => "take", "data" => wav()})
      assert rec.title == "take 2"
    end

    test "a typed title that looks like a default does not collide with it" do
      {:ok, _} = Recordings.create_recording(%{"title" => "Recording 1", "data" => wav()})
      {:ok, rec} = Recordings.create_recording(%{"data" => wav()})
      assert rec.title == "Recording 2"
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
      # Everything the UI needs, never the audio bytes.
      refute Map.has_key?(row, :data)

      assert Map.keys(row) |> Enum.sort() == [
               :ai_title,
               :byte_size,
               :duration_ms,
               :id,
               :inserted_at,
               :mime_type,
               :sample_rate,
               :summary,
               :title,
               :transcript,
               :transcription_error,
               :transcription_status
             ]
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

  describe "fetch_recording/1 and fetch_metadata/1" do
    test "return the recording, with and without its bytes" do
      {:ok, rec} = Recordings.create_recording(%{"title" => "take", "data" => wav()})

      assert {:ok, %Recording{data: data}} = Recordings.fetch_recording(rec.id)
      assert data == rec.data

      assert {:ok, metadata} = Recordings.fetch_metadata(rec.id)
      assert metadata.title == "take"
      refute Map.has_key?(metadata, :data)
    end

    test "report a miss instead of raising" do
      assert Recordings.fetch_recording(999_999) == {:error, :not_found}
      assert Recordings.fetch_metadata(999_999) == {:error, :not_found}
    end

    # Past 64 bits the database raises instead of finding nothing.
    test "treat an id too large to store as a miss" do
      huge = 100_000_000_000_000_000_000_000_000_000

      assert Recordings.fetch_recording(huge) == {:error, :not_found}
      assert Recordings.fetch_metadata(huge) == {:error, :not_found}
      assert_raise Ecto.NoResultsError, fn -> Recordings.get_recording!(huge) end
      assert_raise Ecto.NoResultsError, fn -> Recordings.get_recording!("#{huge}") end
      assert_raise Ecto.NoResultsError, fn -> Recordings.get_recording!(0) end
    end
  end
end
