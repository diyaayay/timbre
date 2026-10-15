defmodule Timbre.Recordings do
  @moduledoc """
  The recordings context: everything the rest of the app may do with saved
  clips. Controllers call this; nothing else touches `Timbre.Repo` directly.
  """

  import Ecto.Query

  alias Timbre.Repo
  alias Timbre.Recordings.Recording

  @metadata_fields [:id, :title, :mime_type, :sample_rate, :duration_ms, :byte_size, :inserted_at]

  @doc """
  All recordings, newest first, without the audio bytes. Listing must stay
  cheap however many megabytes the table holds.
  """
  def list_recordings do
    Recording
    |> select([r], map(r, ^@metadata_fields))
    |> order_by([r], desc: r.inserted_at, desc: r.id)
    |> Repo.all()
  end

  @doc "One recording including its bytes. Raises if it does not exist."
  def get_recording!(id), do: Repo.get!(Recording, id)

  @doc "Save a clip from `%{\"title\" => ..., \"data\" => wav_binary}`."
  def create_recording(attrs) do
    %Recording{}
    |> Recording.changeset(attrs)
    |> Repo.insert()
  end

  @doc "Remove a recording and its bytes."
  def delete_recording(%Recording{} = recording), do: Repo.delete(recording)
end
