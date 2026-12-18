#!/bin/bash
set -euo pipefail
cd "${1:?Usage: bash install-fixture.sh /path/to/disposable/ms_baseline}"
test -f lib/ms_baseline_web/live/recovery_live.ex
ruby <<'RUBY'
def edit(path, anchor, replacement)
  source = File.read(path)
  abort "Unexpected fixture source: #{path}" unless source.scan(anchor).size == 1
  File.write(path, source.sub(anchor, replacement))
end
live = "lib/ms_baseline_web/live/recovery_live.ex"
abort "MS-12 already applied" if File.read(live).include?("ms12_route")
edit(live, '  def render(assigns) do', <<~ELIXIR.lines.map { |line| line.strip.empty? ? line : "  " + line }.join + '  def render(assigns) do')
  def handle_params(_params, uri, socket) do
    parsed = URI.parse(uri)
    {:noreply, assign(socket, :ms12_route, parsed.path <> "?" <> (parsed.query || ""))}
  end

ELIXIR
edit(live, 'action in ["probe", "drop"] ->', 'action in ["probe", "drop", "patch"] ->')
edit(live, '        {:noreply, socket} = handle_event(action, %{}, socket)', <<~ELIXIR.lines.map { |line| line.strip.empty? ? line : "        " + line }.join.chomp)
  {:noreply, socket} =
    if action == "patch" do
      {:noreply, push_patch(socket, to: "/baseline/recovery?ms12=" <> URI.encode_www_form(id))}
    else
      handle_event(action, %{}, socket)
    end
ELIXIR
edit(live, '          ack: socket.assigns.ack', "          route: socket.assigns.ms12_route,\n          ack: socket.assigns.ack")
edit("lib/ms_baseline_web/controllers/baseline_controller.ex", 'when byte_size(id) in 1..80 and action in ["probe", "drop"]', 'when byte_size(id) in 1..80 and action in ["probe", "drop", "patch", "unavailable"]')
router = "lib/ms_baseline_web/router.ex"
edit(router, '    plug :put_secure_browser_headers', "    plug :put_secure_browser_headers\n    plug :ms12_endpoint_gate")
edit(router, '  # Other scopes', <<~ELIXIR.lines.map { |line| line.strip.empty? ? line : "  " + line }.join + '  # Other scopes')
  defp ms12_endpoint_gate(%Plug.Conn{request_path: "/baseline/recovery", method: "GET"} = conn, _opts) do
    case MsBaselineWeb.RecoveryLive.control_state().command do
      %{"action" => "unavailable"} -> conn |> send_resp(503, "MS-12 deliberate restoration failure") |> halt()
      _ -> conn
    end
  end

  defp ms12_endpoint_gate(conn, _opts), do: conn

ELIXIR
edit("assets/js/app.js", 'location.assign(\'/baseline/recovery\')', 'location.assign(\'/baseline/recovery?ms12=route\')')
RUBY
mix format lib/ms_baseline_web/live/recovery_live.ex lib/ms_baseline_web/controllers/baseline_controller.ex lib/ms_baseline_web/router.ex
