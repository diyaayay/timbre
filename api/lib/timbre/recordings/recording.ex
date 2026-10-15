defmodule Timbre.Recordings.Recording do
  @moduledoc """
  A saved clip. The audio bytes live in the row; everything else is derived
  from them at insert time so the metadata can never disagree with the data.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Timbre.Recordings.Wav

  @mime "audio/wav"
  @max_title 120
  @default_title "Untitled recording"

  schema "recordings" do
    field :title, :string
    field :mime_type, :string
    field :sample_rate, :integer
    field :duration_ms, :integer
    field :byte_size, :integer
    field :data, :binary

    timestamps(type: :utc_datetime)
  end

  @doc "Build a changeset from a title and the raw WAV bytes."
  def changeset(recording, attrs) do
    recording
    |> cast(attrs, [:title, :data])
    |> validate_required([:data])
    |> update_change(:title, &String.trim/1)
    |> default_title()
    |> validate_length(:title, max: @max_title)
    |> put_wav_metadata()
  end

  defp default_title(changeset) do
    case get_field(changeset, :title) do
      t when t in [nil, ""] -> put_change(changeset, :title, @default_title)
      _ -> changeset
    end
  end

  # Sample rate, duration and size come from the bytes, not from the caller.
  defp put_wav_metadata(%{valid?: false} = changeset), do: changeset

  defp put_wav_metadata(changeset) do
    data = get_change(changeset, :data)

    case Wav.parse(data) do
      {:ok, %{sample_rate: sr, duration_ms: ms}} ->
        changeset
        |> put_change(:mime_type, @mime)
        |> put_change(:sample_rate, sr)
        |> put_change(:duration_ms, ms)
        |> put_change(:byte_size, byte_size(data))

      {:error, reason} ->
        add_error(changeset, :data, reason)
    end
  end
end
