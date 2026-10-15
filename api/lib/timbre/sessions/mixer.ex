defmodule Timbre.Sessions.Mixer do
  @moduledoc """
  Mixes several 16-bit mono PCM tracks into one. Pure; no processes, no
  database.

  Each track carries the offset, in milliseconds from the session start, at
  which its audio began. The mixer pads that much silence in front, sums
  sample by sample, and clamps to the 16-bit range, so three people talking
  over each other clip rather than wrap around into noise.
  """

  @type track :: %{offset_ms: non_neg_integer(), pcm: binary()}

  @max 32_767
  @min -32_768

  @doc "Mix `tracks` recorded at `sample_rate` into one PCM binary."
  @spec mix([track()], pos_integer()) :: binary()
  def mix([], _sample_rate), do: <<>>

  def mix(tracks, sample_rate) do
    lists =
      Enum.map(tracks, fn %{offset_ms: offset_ms, pcm: pcm} ->
        List.duplicate(0, div(offset_ms * sample_rate, 1000)) ++ to_samples(pcm)
      end)

    longest = lists |> Enum.map(&length/1) |> Enum.max()

    lists
    |> Enum.map(&(&1 ++ List.duplicate(0, longest - length(&1))))
    |> Enum.zip_with(&Enum.sum/1)
    |> Enum.map(&clamp/1)
    |> from_samples()
  end

  defp to_samples(pcm), do: for(<<s::little-signed-16 <- pcm>>, do: s)

  defp from_samples(samples), do: for(s <- samples, into: <<>>, do: <<s::little-signed-16>>)

  defp clamp(s) when s > @max, do: @max
  defp clamp(s) when s < @min, do: @min
  defp clamp(s), do: s
end
