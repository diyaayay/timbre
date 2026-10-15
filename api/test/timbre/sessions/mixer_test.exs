defmodule Timbre.Sessions.MixerTest do
  use ExUnit.Case, async: true

  alias Timbre.Sessions.Mixer

  # 1 kHz sample rate in these tests so 1 ms is exactly one sample.
  @sr 1_000

  defp pcm(samples), do: for(s <- samples, into: <<>>, do: <<s::little-signed-16>>)
  defp samples(pcm), do: for(<<s::little-signed-16 <- pcm>>, do: s)

  test "sums aligned tracks sample by sample" do
    out =
      Mixer.mix(
        [%{offset_ms: 0, pcm: pcm([1, 2, 3])}, %{offset_ms: 0, pcm: pcm([10, 20, 30])}],
        @sr
      )

    assert samples(out) == [11, 22, 33]
  end

  test "pads a late track with silence by its offset" do
    out =
      Mixer.mix([%{offset_ms: 0, pcm: pcm([1, 1, 1, 1])}, %{offset_ms: 2, pcm: pcm([5, 5])}], @sr)

    assert samples(out) == [1, 1, 6, 6]
  end

  test "output is as long as the longest padded track" do
    out = Mixer.mix([%{offset_ms: 0, pcm: pcm([1])}, %{offset_ms: 3, pcm: pcm([7, 7])}], @sr)
    assert samples(out) == [1, 0, 0, 7, 7]
  end

  test "clamps instead of wrapping" do
    loud = pcm([30_000, -30_000])
    out = Mixer.mix([%{offset_ms: 0, pcm: loud}, %{offset_ms: 0, pcm: loud}], @sr)
    assert samples(out) == [32_767, -32_768]
  end

  test "a single track passes through unchanged" do
    assert Mixer.mix([%{offset_ms: 0, pcm: pcm([4, -4])}], @sr) == pcm([4, -4])
  end

  test "no tracks is no audio" do
    assert Mixer.mix([], @sr) == <<>>
  end
end
