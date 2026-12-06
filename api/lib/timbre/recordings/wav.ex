defmodule Timbre.Recordings.Wav do
  @moduledoc """
  Reads the header of a RIFF/WAVE file and derives the facts the API stores:
  sample rate and duration. Only 16-bit mono integer PCM is accepted, because
  that is the one format the browser produces and the session mixer consumes.

  The header is a sequence of chunks, each `<<id::4-bytes, size::little-32,
  body::size-bytes>>`. We walk them until we have seen `fmt ` and `data`, so
  files with extra chunks (`LIST`, `fact`) still parse.
  """

  @type info :: %{sample_rate: pos_integer(), duration_ms: non_neg_integer()}

  @pcm 1
  @channels 1
  @bits 16

  @spec parse(binary()) :: {:ok, info()} | {:error, String.t()}
  def parse(<<"RIFF", _riff_size::little-32, "WAVE", chunks::binary>>) do
    with {:ok, fmt, data_size} <- walk(chunks, nil, nil),
         :ok <- supported?(fmt) do
      bytes_per_second = fmt.sample_rate * @channels * div(@bits, 8)
      {:ok, %{sample_rate: fmt.sample_rate, duration_ms: div(data_size * 1000, bytes_per_second)}}
    end
  end

  def parse(_), do: {:error, "not a RIFF/WAVE file"}

  @doc """
  Wrap raw 16-bit mono PCM in a canonical 44-byte WAV header. The server-side
  twin of the Rust encoder, used for the mixed output of a session.
  """
  @spec encode(binary(), pos_integer()) :: binary()
  def encode(pcm, sample_rate) do
    block_align = @channels * div(@bits, 8)
    data_size = byte_size(pcm)

    <<"RIFF", 36 + data_size::little-32, "WAVE", "fmt ", 16::little-32, @pcm::little-16,
      @channels::little-16, sample_rate::little-32, sample_rate * block_align::little-32,
      block_align::little-16, @bits::little-16, "data", data_size::little-32>> <> pcm
  end

  # Stop as soon as both chunks are known; the data body itself is not read.
  defp walk(_rest, fmt, data_size) when is_map(fmt) and is_integer(data_size),
    do: {:ok, fmt, data_size}

  defp walk(
         <<"fmt ", size::little-32, format::little-16, channels::little-16,
           sample_rate::little-32, _byte_rate::little-32, _block_align::little-16,
           bits::little-16, rest::binary>>,
         nil,
         data_size
       )
       when size >= 16 do
    fmt = %{format: format, channels: channels, sample_rate: sample_rate, bits: bits}
    walk(skip(rest, size - 16), fmt, data_size)
  end

  # The header may claim more data than the file holds (truncated upload);
  # the duration should describe the bytes we actually have.
  defp walk(<<"data", size::little-32, body::binary>>, fmt, nil),
    do: walk(<<>>, fmt, min(size, byte_size(body)))

  defp walk(<<_id::binary-4, size::little-32, rest::binary>>, fmt, data_size),
    do: walk(skip(rest, size), fmt, data_size)

  defp walk(_, _, _), do: {:error, "missing fmt or data chunk"}

  # Chunk bodies are padded to an even length; a chunk may also claim more
  # bytes than remain in a truncated file, in which case there is nothing left.
  defp skip(bin, n) do
    n = n + rem(n, 2)
    if byte_size(bin) > n, do: binary_part(bin, n, byte_size(bin) - n), else: <<>>
  end

  defp supported?(%{format: @pcm, channels: @channels, bits: @bits, sample_rate: sr})
       when sr > 0,
       do: :ok

  defp supported?(fmt),
    do:
      {:error,
       "unsupported WAV format: expected 16-bit mono PCM, got " <>
         "format=#{fmt.format} channels=#{fmt.channels} bits=#{fmt.bits}"}
end
