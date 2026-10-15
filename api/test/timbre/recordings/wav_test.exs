defmodule Timbre.Recordings.WavTest do
  # Pure binary parsing, no database.
  use ExUnit.Case, async: true

  import Timbre.WavFixtures
  alias Timbre.Recordings.Wav

  test "reads sample rate and duration from a canonical header" do
    assert {:ok, %{sample_rate: 48_000, duration_ms: 1_000}} = Wav.parse(one_second_wav())
  end

  test "duration follows the sample rate" do
    # 8_000 samples at 16 kHz is half a second.
    assert {:ok, %{sample_rate: 16_000, duration_ms: 500}} =
             Wav.parse(wav(List.duplicate(0, 8_000), sample_rate: 16_000))
  end

  test "an empty data chunk is zero milliseconds" do
    assert {:ok, %{duration_ms: 0}} = Wav.parse(wav([]))
  end

  test "walks past extra chunks before data" do
    # Splice a LIST chunk between fmt and data, as some encoders do.
    <<head::binary-36, data_chunk::binary>> = one_second_wav()
    list = <<"LIST", 4::little-32, "INFO">>
    assert {:ok, %{duration_ms: 1_000}} = Wav.parse(head <> list <> data_chunk)
  end

  test "rejects stereo" do
    assert {:error, msg} = Wav.parse(wav([0, 0], channels: 2))
    assert msg =~ "channels=2"
  end

  test "rejects 8-bit and float formats" do
    assert {:error, _} = Wav.parse(wav([0], bits: 8))
    assert {:error, _} = Wav.parse(wav([0], format: 3))
  end

  test "rejects things that are not WAV" do
    assert {:error, "not a RIFF/WAVE file"} = Wav.parse("hello")
    assert {:error, "not a RIFF/WAVE file"} = Wav.parse(<<>>)
    assert {:error, "not a RIFF/WAVE file"} = Wav.parse(<<"RIFF", 0::32, "AVI ">>)
  end

  test "a truncated file reports the duration of the bytes it actually has" do
    # Header claims one second; keep only the first half of the samples.
    full = one_second_wav()
    truncated = binary_part(full, 0, 44 + 48_000)
    assert {:ok, %{duration_ms: 500}} = Wav.parse(truncated)
  end

  test "a malformed fmt chunk size is an error, not a crash" do
    <<"RIFF", size::little-32, "WAVE", "fmt ", 16::little-32, rest::binary>> = wav()
    bad = <<"RIFF", size::little-32, "WAVE", "fmt ", 4::little-32>> <> rest
    assert {:error, _} = Wav.parse(bad)
  end

  test "rejects a header with no data chunk" do
    <<head::binary-36, _::binary>> = one_second_wav()
    assert {:error, "missing fmt or data chunk"} = Wav.parse(head)
  end
end
