defmodule Timbre.Repo.Migrations.CreateSessions do
  use Ecto.Migration

  def change do
    create table(:sessions) do
      add :slug, :string, null: false
      add :status, :string, null: false, default: "open"
      add :recording_id, references(:recordings, on_delete: :nilify_all)

      timestamps(type: :utc_datetime)
    end

    create unique_index(:sessions, [:slug])
  end
end
