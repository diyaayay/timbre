defmodule Timbre.Repo.Migrations.AddTranscriptionToRecordings do
  use Ecto.Migration

  def change do
    alter table(:recordings) do
      add :transcript, :text
      add :summary, :text
      add :ai_title, :string
      # nil (never requested) | "pending" | "done" | "failed"
      add :transcription_status, :string
      add :transcription_error, :string
    end
  end
end
