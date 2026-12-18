defmodule MsBaseline.Repo.Migrations.CreateMs13Writes do
  use Ecto.Migration

  def change do
    create table(:ms13_writes) do
      add(:operation_id, :string, null: false)
    end

    create(unique_index(:ms13_writes, [:operation_id]))
  end
end
