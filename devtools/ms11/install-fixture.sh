#!/bin/bash
set -euo pipefail
fixture=$(cd "$(dirname "$0")" && pwd)
cd "${1:?Usage: bash install-fixture.sh /path/to/disposable/ms_baseline}"
controller=lib/ms_baseline_web/controllers/baseline_controller.ex
test -f "$controller" # MS-00 SQLite fixture must already be installed.
test ! -f lib/ms_baseline_web/live/recovery_live.ex
mkdir -p lib/ms_baseline_web/live test/ms_baseline_web/live
cp "$fixture/recovery_live.ex" lib/ms_baseline_web/live/
cp "$fixture/recovery_live_test.exs" test/ms_baseline_web/live/
ruby <<'RUBY'
def edit(file, anchor, replacement)
  s = File.read(file)
  abort "Unexpected fixture source: #{file}" unless s.scan(anchor).length == 1
  File.write(file, s.sub(anchor, replacement))
end
edit("lib/ms_baseline.ex", '      MsBaselineWeb.Endpoint',
     "      MsBaselineWeb.RecoveryLive,\n      MsBaselineWeb.Endpoint")
route = '    get "/baseline", BaselineController, :index'
edit("lib/ms_baseline_web/router.ex", route, route + "\n" + <<~ELIXIR.lines.map { |l| "    " + l }.join.rstrip)
  live "/baseline/recovery", RecoveryLive
  get "/baseline/recovery-control", BaselineController, :recovery_control
  post "/baseline/recovery-control", BaselineController, :recovery_command
ELIXIR
edit("lib/ms_baseline_web/controllers/baseline_controller.ex", /\nend\n\z/, "\n" + <<~ELIXIR.lines.map { |l| l.strip.empty? ? "\n" : "  " + l }.join + "end\n")
  def recovery_control(conn, _params), do: json(conn, MsBaselineWeb.RecoveryLive.control_state())

  def recovery_command(conn, %{"id" => id, "action" => action})
      when byte_size(id) in 1..80 and action in ["probe", "drop"] do
    MsBaselineWeb.RecoveryLive.set_control(%{"id" => id, "action" => action})
    send_resp(conn, 204, "")
  end

  def recovery_command(conn, _params), do: send_resp(conn, 422, "invalid control")
ELIXIR
f = "lib/ms_baseline_web/controllers/page_html/home.html.heex"
link = '<a id="recovery-fixture" href="/baseline/recovery" class="fixed top-2 left-2 z-50 rounded bg-white px-3 py-2 text-black">Recovery fixture</a>'
File.write(f, link + "\n" + File.read(f))
RUBY
ruby - "$fixture/recovery_hook.js" <<'RUBY'
f = "assets/js/app.js"
s = File.read(f)
anchor = 'hooks: {...colocatedHooks}'
abort "Unexpected LiveSocket configuration" unless s.scan(anchor).length == 1
File.write(f, s.sub(anchor, 'hooks: {...colocatedHooks, ' + File.read(ARGV.fetch(0)).strip + '}') +
  "\nif (document.querySelector('#recovery-fixture')) location.assign('/baseline/recovery')\n")
RUBY
mix format "$controller" lib/ms_baseline.ex lib/ms_baseline_web/router.ex lib/ms_baseline_web/live/recovery_live.ex test/ms_baseline_web/live/recovery_live_test.exs lib/ms_baseline_web/controllers/page_html/home.html.heex
