defmodule Timbre.Sessions do
  @moduledoc "Shared sessions: create a link, look it up, record the merged result."

  import Ecto.Query

  alias Timbre.Repo
  alias Timbre.Sessions.Session

  def create_session do
    Repo.insert(%Session{slug: generate_slug()})
  end

  def get_session_by_slug(slug), do: Repo.one(from s in Session, where: s.slug == ^slug)

  def get_session_by_slug!(slug), do: Repo.get_by!(Session, slug: slug)

  @doc "Record the merged recording against the session and close it."
  def mark_mixed(slug, recording) do
    slug
    |> get_session_by_slug!()
    |> Ecto.Changeset.change(status: "mixed", recording_id: recording.id)
    |> Repo.update()
  end

  # Ten URL-safe characters: enough to be unguessable for a demo link.
  defp generate_slug do
    :crypto.strong_rand_bytes(8) |> Base.url_encode64(padding: false) |> String.slice(0, 10)
  end
end
