defmodule MsBaselineWeb.RecoveryLiveTest do
  use MsBaselineWeb.ConnCase
  alias MsBaselineWeb.RecoveryLive
  import Phoenix.LiveViewTest

  test "probe acknowledges consecutive operations without navigation", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/baseline/recovery")
    assert html =~ "Ack: 0"
    assert view |> element("#probe-operation") |> render_click() =~ "Ack: 1"
    assert view |> element("#probe-operation") |> render_click() =~ "Ack: 2"
  end

    test "only the current command can publish a client-confirmed report", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/baseline/recovery")
      RecoveryLive.set_control(%{"id" => "older", "action" => "probe"})
      assert render_hook(view, "recovery_command", %{"id" => "older", "doc" => "webview"}) =~ "Ack: 1"
      assert RecoveryLive.control_state().report == nil

      RecoveryLive.set_control(%{"id" => "current", "action" => "probe"})
      render_hook(view, "recovery_reply_seen", %{"id" => "older"})
      assert RecoveryLive.control_state().report == nil

      assert render_hook(view, "recovery_command", %{"id" => "current", "doc" => "webview"}) =~ "Ack: 2"
      render_hook(view, "recovery_reply_seen", %{"id" => "current"})
      assert %{id: "current", doc: "webview", ack: 2} = RecoveryLive.control_state().report
    end
end
