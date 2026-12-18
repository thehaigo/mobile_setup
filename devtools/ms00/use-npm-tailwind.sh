#!/bin/bash
set -euo pipefail
fixture=$(cd "$(dirname "$0")" && pwd)
cd "${1:?Usage: bash use-npm-tailwind.sh /path/to/disposable/ms_baseline}"
grep -Eq 'app: :ms_baseline,' mix.exs
[[ ! -e assets/package.json && ! -e assets/package-lock.json ]]
ruby <<'RUBY'
changes = {
  "config/config.exs" => [[%(  version: "4.3.0",), %(  version: "4.3.4",\n  path: Path.expand("../assets/node_modules/.bin/tailwindcss", __DIR__),)]],
  "mix.exs" => [[%("tailwind.install --if-missing"), %("cmd --cd assets npm ci --include=dev --no-audit --no-fund")]],
  "assets/css/app.css" => [%w[daisyui/packages/bundle/daisyui" daisyui/packages/bundle/daisyui.mjs"], %w[daisyui/packages/bundle/daisyui-theme" daisyui/packages/bundle/daisyui-theme.mjs"]]
}
files = changes.transform_values { |pairs| pairs }
contents = files.to_h do |path, pairs|
  text = File.read(path)
  pairs.each do |from, to|
    abort "unexpected generated content: #{path}" unless text.include?(from)
    text = text.gsub(from, to)
  end
  [path, text]
end
contents.each { |path, text| File.write(path, text) }
RUBY
cp "$fixture"/npm/package*.json assets/
