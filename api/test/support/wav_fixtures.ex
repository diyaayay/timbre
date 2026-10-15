defmodule Timbre.WavFixtures do
  @moduledoc "Builds small WAV binaries for tests, mirroring the Rust encoder."

  @doc """
  A canonical 44-byte-header WAV. `samples` are 16-bit integers.
  Options: `:sample_rate` (48_000), `:channels` (1), `:bits` (16),
  `:format` (1 = PCM).
  """
  def wav(samples \\ [0, 0, 0, 0], opts \\ []) do
    sample_rate = Keyword.get(opts, :sample_rate, 48_000)
    channels = Keyword.get(opts, :channels, 1)
    bits = Keyword.get(opts, :bits, 16)
    format = Keyword.get(opts, :format, 1)

    data = for s <- samples, into: <<>>, do: <<s::little-signed-16>>
    block_align = channels * div(bits, 8)

    fmt =
      <<format::little-16, channels::little-16, sample_rate::little-32,
        sample_rate * block_align::little-32, block_align::little-16, bits::little-16>>

    body =
      <<"WAVE", "fmt ", 16::little-32>> <> fmt <> <<"data", byte_size(data)::little-32>> <> data

    <<"RIFF", byte_size(body)::little-32>> <> body
  end

  @doc "One second of silence at 48 kHz: 48_000 samples."
  def one_second_wav, do: wav(List.duplicate(0, 48_000))
end
