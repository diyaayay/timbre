defmodule Timbre.Sessions.Session do
  @moduledoc """
  A shareable room. The slug is the link. `status` is `"open"` while people
  can join and stream, `"mixed"` once the merged recording exists.
  """

  use Ecto.Schema

  schema "sessions" do
    field :slug, :string
    field :status, :string, default: "open"
    belongs_to :recording, Timbre.Recordings.Recording

    timestamps(type: :utc_datetime)
  end
end
