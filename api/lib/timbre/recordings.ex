defmodule Timbre.Recordings do
  @moduledoc """
  The recordings context: everything the rest of the app may do with saved
  clips. Controllers call this; nothing else touches `Timbre.Repo` directly.
  """

  import Ecto.Query

  alias Timbre.Repo
  alias Timbre.Recordings.Recording

  @metadata_fields [
    :id,
    :title,
    :mime_type,
    :sample_rate,
    :duration_ms,
    :byte_size,
    :inserted_at,
    :transcript,
    :summary,
    :ai_title,
    :transcription_status,
    :transcription_error
  ]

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

  @doc "One recording including its bytes, for callers that expect a miss."
  def fetch_recording(id) do
    case Repo.get(Recording, id) do
      nil -> {:error, :not_found}
      recording -> {:ok, recording}
    end
  end

  @doc "One recording's metadata, without the audio bytes."
  def fetch_metadata(id) do
    query = from r in Recording, where: r.id == ^id, select: map(r, ^@metadata_fields)

    case Repo.one(query) do
      nil -> {:error, :not_found}
      metadata -> {:ok, metadata}
    end
  end

  @doc """
  Save a clip from `%{"title" => ..., "data" => wav_binary}`.

  Titles are unique. A title that is already taken gets the first free
  numeric suffix, so saving "take" three times yields "take", "take 2",
  "take 3". Untitled takes are always numbered: "Recording 1",
  "Recording 2". The unique index catches the rare race between the check
  and the insert, which surfaces as a changeset error rather than a crash.
  """
  def create_recording(attrs) do
    changeset = Recording.changeset(%Recording{}, attrs)

    # Only look for a free title once the bytes have passed validation;
    # a rejected upload should not cost database round trips.
    changeset =
      if changeset.valid?,
        do: Ecto.Changeset.update_change(changeset, :title, &unique_title/1),
        else: changeset

    Repo.insert(changeset)
  end

  defp unique_title(title) do
    if title == Recording.default_title(),
      do: first_free(title, 1, &"#{&1} #{&2}"),
      else: first_free(title, 1, fn base, n -> if n == 1, do: base, else: "#{base} #{n}" end)
  end

  defp first_free(base, n, format) do
    candidate = format.(base, n)
    taken? = Repo.exists?(from r in Recording, where: r.title == ^candidate)
    if taken?, do: first_free(base, n + 1, format), else: candidate
  end

  @doc "Remove a recording and its bytes."
  def delete_recording(%Recording{} = recording), do: Repo.delete(recording)
end
