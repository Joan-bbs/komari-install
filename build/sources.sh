#!/usr/bin/env bash
set -euo pipefail
root=$PWD
mkdir -p work
checkout_source(){
  local dir=$1 name=$2 sha=$3
  git init -q "work/$dir"
  git -C "work/$dir" fetch -q --depth=1 "https://github.com/komari-monitor/$name.git" "$sha"
  git -C "work/$dir" checkout -q --detach FETCH_HEAD
  test "$(git -C "work/$dir" rev-parse HEAD)" = "$sha"
  (cd "work/$dir" && python3 "$root/build/prepare.py" "$dir")
}
asset(){
  curl -q -fsSL --retry 4 --max-time 180 --proto '=https' --proto-redir '=https' "$1" -o "$2"
  echo "$3  $2" | sha256sum -c -
}
case "$1" in
 web)
  checkout_source web komari-web 55a8e9b610503a927e40da7a613c1c89e06693d3
  mkdir -p out; tar --exclude=.git -C work -czf out/web-source.tar.gz web
  (cd work/web && npm ci --no-audit --no-fund && npm run build)
  mkdir -p work/theme
  cp -r work/web/{dist,preview.png,komari-theme.json} work/theme/
  cp work/web/preview.png work/theme/perview.png
  if grep -rEl 'komari-document.pages.dev|api.github.com/repos/komari-monitor|ghcr.io/komari-monitor|raw.githubusercontent.com/komari-monitor' work/theme/dist/assets --include='*.js'; then exit 1; fi
  grep -rl 'Joan-bbs/komari-install/releases/download' work/theme/dist/assets --include='*.js'
  tar -C work/theme -czf theme.tar.gz .
  ;;
 server)
  checkout_source server komari e446bee90055a0bd7471debb98d0b71b1b66f855
  asset 'https://raw.githubusercontent.com/google/fonts/a85815a42757630ce188fdad368c2dfc444d4773/ofl/notosanssc/NotoSansSC%5Bwght%5D.ttf' work/server/web/api/public/NotoSansSC.ttf a3041811a78c361b1de50f953c805e0244951c21c5bd412f7232ef0d899af0da
  asset 'https://github.com/Joan-bbs/komari-install/releases/download/komari-1.2.5-agent-1.2.13-r5/dbip-country-lite.mmdb.gz' work/db.gz 377db6bea7629904eace4bfc84291d1bf9008bc05c71a1b24af2ffa37b10c521
  gzip -dc work/db.gz > work/server/utils/geoip/dbip-country.mmdb
  mkdir -p work/server/web/public/defaultTheme
  tar -C work/server/web/public/defaultTheme -xzf theme.tar.gz
  ;;
 agent) checkout_source agent komari-agent 05cc23b96664940fa327b7594001e87009f22381 ;;
 *) exit 2 ;;
esac
