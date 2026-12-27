#!/usr/bin/env bash
# Make reproducible offline bundles from original release assets.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p dist
cache=${1:-"$PWD/cache"}
mkdir -p "$cache"
cache=$(cd "$cache" && pwd -P)
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
for arch in amd64 arm64 386; do
  name=komari-1.2.5-agent-1.2.13-linux-$arch
  dir="$stage/$name"
  mkdir -p "$dir/bin"
  for app in komari komari-agent; do
    ver=1.2.5
    if [[ $app == komari-agent ]]; then ver=1.2.13; fi
    file=$app-linux-$arch
    if [[ ! -f $cache/$file ]]; then
      curl -q -fsSL --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 15 --max-time 300 \
        "https://github.com/komari-monitor/$app/releases/download/$ver/$file" -o "$stage/$file"
      mv "$stage/$file" "$cache/$file"
    fi
    cp "$cache/$file" "$dir/bin/$file"
  done
  grep -- "-linux-$arch$" SHA256SUMS > "$dir/SHA256SUMS"
  (cd "$dir/bin" && sha256sum -c ../SHA256SUMS)
  cp -r README.md install.sh licenses "$dir/"
  chmod 0755 "$dir/install.sh" "$dir/bin/"*
  bash "$dir/install.sh" verify --arch "$arch" --offline "$dir/bin"
  tar --sort=name --mtime='@0' --mode='u=rwX,go=rX' --owner=0 --group=0 --numeric-owner -C "$stage" -cf - "$name" | gzip -n > "dist/$name.tar.gz"
done
(cd dist && sha256sum komari-1.2.5-agent-1.2.13-linux-*.tar.gz > SHA256SUMS.txt)
