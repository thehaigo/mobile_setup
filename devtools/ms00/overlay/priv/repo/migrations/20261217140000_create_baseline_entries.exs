defmodule MsBaseline.Repo.Migrations.CreateBaselineEntries do
  use Ecto.Migration

  def change do
    create table(:baseline_entries) do
      add :body, :string, null: false
    end
  end
end
