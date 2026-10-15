defmodule Timbre.Repo.Migrations.CreateRecordings do
  use Ecto.Migration

  def change do
    create table(:recordings) do
      add :title, :string, null: false
      add :mime_type, :string, null: false
      add :sample_rate, :integer, null: false
      add :duration_ms, :integer, null: false
      add :byte_size, :integer, null: false
      add :data, :binary, null: false

      timestamps(type: :utc_datetime)
    end

    create index(:recordings, [:inserted_at])
  end
end
