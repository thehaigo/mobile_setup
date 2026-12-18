defmodule MobileSetup.ResumeStoreTest do
  use ExUnit.Case, async: true

  alias MobileSetup.ResumeStore

  # Exercise the filesystem independently of the optional production JSON codec.
  defmodule FixtureCodec do
    def encode(state), do: {:ok, :erlang.term_to_binary(state)}

    def decode(encoded) do
      {:ok, :erlang.binary_to_term(encoded, [:safe])}
    rescue
      ArgumentError -> {:error, :invalid_data}
    end
  end

  @scope %{account_id: "member-1", session_id: "local-epoch-1"}
  @fields ["title"]

  setup do
    root = MobileSetup.Test.TempDir.create!("ms13-store")
    on_exit(fn -> File.rm_rf!(root) end)
    %{path: Path.join(root, "persist/resume.snapshot")}
  end

  test "the resume file survives reads and excludes unapproved fields", %{path: path} do
    assert :safe_screen = ResumeStore.load(path, @scope, 1, @fields, FixtureCodec)

    assert :ok =
             ResumeStore.save(
               path,
               @scope,
               1,
               %{"title" => "draft", "token" => "ignored"},
               @fields,
               FixtureCodec
             )

    assert {:ok, %{draft: %{"title" => "draft"}, pending_key: nil}} =
             ResumeStore.load(path, @scope, 1, @fields, FixtureCodec)

    refute File.read!(path) =~ "ignored"
    assert Bitwise.band(File.stat!(path).mode, 0o777) == 0o600
    assert Path.wildcard(path <> ".tmp-*") == []

    assert :ok =
             ResumeStore.save(path, @scope, 1, %{"title" => "updated"}, @fields, FixtureCodec)

    assert {:ok, %{draft: %{"title" => "updated"}, pending_key: nil}} =
             ResumeStore.load(path, @scope, 1, @fields, FixtureCodec)
  end

  test "a restarted caller can only look up an operation bound to the same scope", %{path: path} do
    assert :ok =
             ResumeStore.save(path, @scope, 1, %{}, @fields, FixtureCodec, "operation-1")

    assert {:ok, %{draft: %{}, pending_key: "operation-1"}} =
             ResumeStore.load(path, @scope, 1, @fields, FixtureCodec)

    assert :safe_screen =
             ResumeStore.load(path, %{@scope | account_id: "other"}, 1, @fields, FixtureCodec)

    assert {:error, :invalid_pending_key} =
             ResumeStore.save(path, @scope, 1, %{}, @fields, FixtureCodec, %{"body" => "never"})
  end

  test "corrupt and oversized files fall back without loading an old draft", %{path: path} do
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, "not a snapshot")
    assert :safe_screen = ResumeStore.load(path, @scope, 1, @fields, FixtureCodec)
    File.write!(path, :binary.copy("X", 100_000))
    assert :safe_screen = ResumeStore.load(path, @scope, 1, @fields, FixtureCodec)
  end

  test "refused replacement does not touch the prior confirmed file", %{path: path} do
    assert :ok =
             ResumeStore.save(path, @scope, 1, %{"title" => "old draft"}, @fields, FixtureCodec)

    assert {:error, :invalid_draft} =
             ResumeStore.save(
               path,
               @scope,
               1,
               %{"title" => %{"pii" => "no"}},
               @fields,
               FixtureCodec
             )

    assert {:ok, %{draft: %{"title" => "old draft"}, pending_key: nil}} =
             ResumeStore.load(path, @scope, 1, @fields, FixtureCodec)

    assert :safe_screen =
             ResumeStore.load(path, %{@scope | session_id: "new"}, 1, @fields, FixtureCodec)
  end
end
