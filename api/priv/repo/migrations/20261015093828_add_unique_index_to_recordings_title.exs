defmodule Timbre.Repo.Migrations.AddUniqueIndexToRecordingsTitle do
  use Ecto.Migration

  # Titles are how people tell takes apart, so the context suffixes
  # duplicates ("take", "take 2"). The index makes that a guarantee rather
  # than a best effort when two saves race.
  #
  # Rows that already share a title get the same treatment first, in insert
  # order, so the index can be created on a database that has data in it.
  def up do
    execute """
    UPDATE recordings
    SET title = title || ' ' || d.rn
    FROM (
      SELECT id, ROW_NUMBER() OVER (PARTITION BY title ORDER BY id) AS rn
      FROM recordings
    ) AS d
    WHERE recordings.id = d.id AND d.rn > 1
    """

    create unique_index(:recordings, [:title])
  end

  def down do
    drop unique_index(:recordings, [:title])
  end
end
