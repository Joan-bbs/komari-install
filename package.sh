#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
src=${1:-out}
[[ -d $src ]] || { echo 'Pass the directory of R7 binaries from source.yml'; exit 2; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/release"
for arch in amd64 arm64 386; do
  for file in komari-server-docker-$arch.tar.gz komari-linux-$arch komari-agent-linux-$arch komari-agent-docker-$arch.tar.gz komari-agent-windows-$arch.exe; do
    cp "$src/$file" "$work/release/"
  done
  if [[ $arch != 386 ]]; then cp "$src/komari-agent-darwin-$arch" "$work/release/"; fi
done
cp "$src/"*-source.tar.gz "$src/dbip-country-lite.mmdb.gz" "$work/release/"
cp bootstrap.sh install.sh install-agent.sh install.ps1 "$work/release/"
tar -czf "$work/release/NOTICE.tar.gz" licenses docs/about.md
(cd "$work/release"; sha256sum bootstrap.sh *-source.tar.gz dbip-country-lite.mmdb.gz komari-* install* NOTICE.tar.gz > SHA256SUMS)
for arch in amd64 arm64 386; do
  name=komari-1.2.5-agent-1.2.13-r7-linux-$arch
  dir=$work/$name
  mkdir -p "$dir/bin"
  cp -r README.md CHANGELOG.md install.sh licenses docs "$dir/"
  cp "$work/release/"{komari,komari-agent}-linux-"$arch" "$dir/bin/"
  grep -- "-linux-$arch$" "$work/release/SHA256SUMS" > "$dir/bin/SHA256SUMS"
  chmod 0755 "$dir/install.sh" "$dir/bin/"*-linux-"$arch"
  bash "$dir/install.sh" verify --arch "$arch" --offline "$dir/bin"
  tar --sort=name --mtime='@0' --mode='u=rwX,go=rX' --owner=0 --group=0 --numeric-owner -C "$work" -cf - "$name" | gzip -n > "$work/release/$name.tar.gz"
done
(cd "$work/release"; sha256sum komari-1.2.5-*.tar.gz >> SHA256SUMS; sha256sum -c SHA256SUMS)
mkdir -p dist-r7
cp "$work/release/"* dist-r7/
