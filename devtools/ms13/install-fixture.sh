#!/bin/bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "${1:?Usage: bash install-fixture.sh /path/to/disposable/ms_baseline}"
test -f lib/ms_baseline_web/controllers/baseline_controller.ex
test ! -e lib/ms_baseline_web/controllers/resume_fixture_controller.ex
mix mobile.resume.install
cp "$here/resume_controller.ex" lib/ms_baseline_web/controllers/resume_fixture_controller.ex
cp "$here/writes_migration.exs" priv/repo/migrations/20261218090000_create_ms13_writes.exs
ruby <<'RUBY'
def edit(path, anchor, replacement)
  source = File.read(path)
  abort "Unexpected fixture structure: #{path}" unless source.scan(anchor).length == 1
  File.write(path, source.sub(anchor, replacement))
end
route = '    get "/baseline", BaselineController, :index'
edit("lib/ms_baseline_web/router.ex", route, route + "\n" + <<~ELIXIR.lines.map { |line| "    " + line }.join.chomp)
  get "/baseline/resume", ResumeFixtureController, :index
  get "/baseline/resume-probe", ResumeFixtureController, :probe
  get "/baseline/resume-viewed", ResumeFixtureController, :viewed
  post "/baseline/resume", ResumeFixtureController, :write
ELIXIR
router = "lib/ms_baseline_web/router.ex"
edit(router, '    plug :put_secure_browser_headers',
     "    plug :put_secure_browser_headers
    plug :ms13_fixture_initial_failure")
edit(router, '  # Other scopes', <<~ELIXIR.lines.map { |line| line.strip.empty? ? line : "  " + line }.join + '  # Other scopes')
  defp ms13_fixture_initial_failure(%Plug.Conn{request_path: "/", method: "GET"} = conn, _opts) do
    if File.regular?(MsBaselineWeb.ResumeFixtureController.startup_flag()) do
      conn |> send_resp(503, "MS-13 initial endpoint unavailable") |> halt()
    else
      conn
    end
  end

  defp ms13_fixture_initial_failure(conn, _opts), do: conn

ELIXIR
js = "assets/js/app.js"
content = File.read(js)
if content.include?("location.assign")
  edit(js, /location\.assign\('\/baseline\/recovery(?:\?ms12=route)?'\)/,
       "location.assign('/baseline/resume')")
else
  File.write(js, content + "\nif (location.pathname === '/') location.assign('/baseline/resume')\n")
end
RUBY
mix format lib/ms_baseline_web/controllers/resume_fixture_controller.ex lib/ms_baseline_web/router.ex priv/repo/migrations/20261218090000_create_ms13_writes.exs
