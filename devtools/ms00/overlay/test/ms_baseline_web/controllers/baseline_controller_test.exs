defmodule MsBaselineWeb.BaselineControllerTest do
  use MsBaselineWeb.ConnCase, async: false

  test "a new request lists the entry saved by a POST", %{conn: conn} do
    assert redirected_to(post(conn, ~p"/baseline", %{"entry" => "restart-sentinel"}), 303) ==
             ~p"/baseline"

    assert build_conn() |> get(~p"/baseline") |> html_response(200) =~ "restart-sentinel"
  end

  test "blank input is not inserted", %{conn: conn} do
    assert conn |> post(~p"/baseline", %{"entry" => "  "}) |> response(422) =~ "Invalid"
    assert %{rows: [[0]]} = MsBaseline.Repo.query!("SELECT count(*) FROM baseline_entries")
  end
end
