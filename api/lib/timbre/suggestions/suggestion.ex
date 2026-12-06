defmodule Timbre.Suggestions.Suggestion do
  @moduledoc """
  One run of the effects assistant: what was asked, what the model answered,
  what the run cost, and whether the person who asked found it useful.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @ratings ~w(up down)

  schema "suggestions" do
    belongs_to :recording, Timbre.Recordings.Recording

    field :instruction, :string
    field :model, :string
    field :outcome, :string
    field :plan, :map
    field :error, :string
    field :turns, :integer
    field :prompt_tokens, :integer
    field :completion_tokens, :integer
    field :duration_ms, :integer
    field :rating, :string

    timestamps(type: :utc_datetime)
  end

  @doc "A run as it finished. Written by the server, never from a request."
  def run_changeset(suggestion, attrs) do
    suggestion
    |> cast(attrs, [
      :recording_id,
      :instruction,
      :model,
      :outcome,
      :plan,
      :error,
      :turns,
      :prompt_tokens,
      :completion_tokens,
      :duration_ms
    ])
    |> validate_required([:instruction, :model, :outcome, :turns, :duration_ms])
    |> validate_inclusion(:outcome, ~w(ok failed))
  end

  @doc "The one field a visitor may set."
  def rating_changeset(suggestion, attrs) do
    suggestion
    |> cast(attrs, [:rating])
    |> validate_required([:rating])
    |> validate_inclusion(:rating, @ratings, message: "must be up or down")
  end
end
