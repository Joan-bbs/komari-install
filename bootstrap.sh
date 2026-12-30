#!/bin/sh
set -eu
[ "$(id -u)" = 0 ] || { echo '请使用 root';exit 1; }
if ! command -v bash >/dev/null || ! command -v curl >/dev/null || ! command -v flock >/dev/null || ! command -v sha256sum >/dev/null || ! test -s /etc/ssl/certs/ca-certificates.crt; then
  if command -v apt-get >/dev/null;then apt-get update && apt-get install -y bash curl ca-certificates util-linux coreutils
  elif command -v apk >/dev/null;then apk add bash curl ca-certificates util-linux coreutils
  elif command -v dnf >/dev/null;then dnf install -y bash curl ca-certificates util-linux coreutils
  else echo '请先安装 Bash、curl、ca-certificates、util-linux 和 coreutils';exit 1;fi
fi
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
url=https://github.com/Joan-bbs/komari-install/releases/download/komari-1.2.5-agent-1.2.13-r7
for f in install.sh SHA256SUMS;do curl -q -fsSL --retry 3 --proto '=https' --proto-redir '=https' "$url/$f" -o "$dir/$f";done
(cd "$dir";grep '  install.sh$' SHA256SUMS | sha256sum -c -)
bash "$dir/install.sh" "$@"
