defmodule MobileSetup.ResumeContractTest do
  use ExUnit.Case, async: true

  alias MobileSetup.ResumeContract

  @scope %{account_id: "member-1", session_id: "local-epoch-1"}
  @fields ["title"]

  test "only allowlisted values are included; credentials and nested params are not copied" do
    assert {:ok, state} =
             ResumeContract.snapshot(
               @scope,
               2,
               %{
                 "title" => "下書き",
                 "token" => "not-persisted",
                 "params" => %{"anything" => "not-persisted"}
               },
               @fields
             )

    assert %{
             "draft" => %{"title" => "下書き"},
             "binding" => binding,
             "version" => 2
           } = state

    assert map_size(state) == 3
    assert byte_size(binding) == 64
    refute inspect(state) =~ "member-1"

    assert {:ok, %{draft: %{"title" => "下書き"}, pending_key: nil}} =
             ResumeContract.restore(state, @scope, 2, @fields)
  end

  test "invalid, old, or cross-session state must not be restored" do
    assert {:ok, state} = ResumeContract.snapshot(@scope, 2, %{"title" => "draft"}, @fields)
    assert :safe_screen = ResumeContract.restore(state, @scope, 3, @fields)

    assert :safe_screen =
             ResumeContract.restore(state, %{@scope | account_id: "other"}, 2, @fields)

    assert :safe_screen =
             ResumeContract.restore(state, %{@scope | session_id: "other"}, 2, @fields)

    assert :safe_screen = ResumeContract.restore(state, nil, 2, @fields)
    assert :safe_screen = ResumeContract.restore(nil, @scope, 2, @fields)

    assert :safe_screen =
             ResumeContract.restore(
               put_in(state, ["draft", "token"], "extra"),
               @scope,
               2,
               @fields
             )

    assert :safe_screen =
             ResumeContract.restore(
               put_in(state, ["draft", "title"], <<255>>),
               @scope,
               2,
               @fields
             )
  end

  test "unknown or mismatched write results never display success or allow a retry" do
    assert :confirmed = ResumeContract.write_outcome({:committed, "write-1"}, "write-1", true)
    assert :check_again = ResumeContract.write_outcome({:committed, "other"}, "write-1", true)
    assert :check_again = ResumeContract.write_outcome(:unknown, "write-1", true)

    assert :known_not_committed =
             ResumeContract.write_outcome({:not_committed, "write-1"}, "write-1", false)

    assert :offer_explicit_retry =
             ResumeContract.write_outcome({:not_committed, "write-1"}, "write-1", true)
  end
end
