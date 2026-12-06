defmodule Timbre.Repo.Migrations.CreateSuggestions do
  use Ecto.Migration

  def change do
    create table(:suggestions) do
      # A suggestion outlives its recording: the log is about the model.
      add :recording_id, references(:recordings, on_delete: :nilify_all)
      add :instruction, :text, null: false
      add :model, :string, null: false
      # "ok" | "failed"
      add :outcome, :string, null: false
      add :plan, :map
      add :error, :text
      add :turns, :integer, null: false
      add :prompt_tokens, :integer, null: false
      add :completion_tokens, :integer, null: false
      add :duration_ms, :integer, null: false
      # nil (not rated) | "up" | "down"
      add :rating, :string

      timestamps(type: :utc_datetime)
    end

    create index(:suggestions, [:rating])
  end
end
