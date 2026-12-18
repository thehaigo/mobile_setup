#!/bin/bash
set -euo pipefail
fixture=$(cd "$(dirname "$0")" && pwd)
app=$(cd "${1:?Usage: bash apply-fixture.sh /path/to/disposable/ms_baseline}" && pwd)
cd "$app"
if ! grep -Eq 'app: :ms_baseline,' mix.exs || [[ ! -f lib/ms_baseline/repo.ex ]] || [[ ! -d native/ios && ! -d native/android ]]; then
  echo "Expected a disposable, native-generated SQLite ms_baseline app" >&2
  exit 1
fi
if [[ -e lib/ms_baseline_web/controllers/baseline_controller.ex ]]; then
  echo "Refusing to overwrite existing fixture" >&2
  exit 1
fi
cp -R "$fixture/overlay/." .
ruby - lib/ms_baseline_web/router.ex <<'RUBY'
path = ARGV.fetch(0)
source = File.read(path)
anchor = '    get "/", PageController, :home'
abort "unexpected router" unless source.scan(anchor).length == 1
routes = <<~ROUTES.lines.map { |line| "    " + line }.join.rstrip
  get "/baseline", BaselineController, :index
  get "/baseline/interrupt-status", BaselineController, :interrupt_status
  get "/baseline/native-probe", BaselineController, :native_probe
  post "/baseline", BaselineController, :create
ROUTES
File.write(path, source.sub(anchor, anchor + "\n" + routes))
RUBY
mix mobile.plugin install "$fixture/plugin"
mix format lib/ms_baseline_web/router.ex lib/ms_baseline_web/controllers/baseline_controller.ex lib/ms_baseline_web/controllers/baseline_html.ex
