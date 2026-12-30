#!/usr/bin/env bash
set -euo pipefail
os=$1 arch=$2
root=$PWD
mkdir -p out
if [[ $os == linux ]]; then
  bash build/sources.sh server
  case $arch in
    amd64) export CC=gcc ;;
    arm64) sudo apt-get update -qq && sudo apt-get install -y -qq gcc-aarch64-linux-gnu libc6-dev-arm64-cross; export CC=aarch64-linux-gnu-gcc ;;
    386) sudo apt-get update -qq && sudo apt-get install -y -qq gcc-multilib; export CC='gcc -m32' ;;
  esac
  (
    cd work/server
    export GOARCH=$arch CGO_ENABLED=1
    gofmt -w web/router/joan.go database/records/records.go utils/geoip/{mmdb,geoip,geoip_test}.go web/api/public/mjpeg.go web/router/router.go
    if [[ $arch == amd64 ]]; then go test -mod=readonly ./utils/geoip; fi
    go build -mod=readonly -buildvcs=false -trimpath -tags netgo,osusergo,sqlite_omit_load_extension -ldflags="-s -w -linkmode external -extldflags=-static -X github.com/komari-monitor/komari/utils.CurrentVersion=1.2.5 -X github.com/komari-monitor/komari/utils.VersionHash=$GITHUB_SHA" -o "$root/out/komari-linux-$arch" .
  )
  file "out/komari-linux-$arch" | grep 'statically linked'
fi
bash build/sources.sh agent
(
  cd work/agent
  export CGO_ENABLED=0 GOOS=$os GOARCH=$arch
  gofmt -w monitoring/unit/policy*.go monitoring/netstatic/*.go server/{websocket,basicInfo}.go cmd/{root,autodiscovery}.go update/update.go update/release_test.go monitoring/unit/{ip,panel_ip_test}.go dnsresolver/resolver.go
  if [[ $os-$arch == linux-amd64 ]]; then CGO_ENABLED=1 go test -race -mod=readonly ./monitoring/netstatic; fi
  if [[ $os-$arch == linux-amd64 ]]; then go test -mod=readonly ./update -run '^TestReleaseSeries$'; go test -mod=readonly ./monitoring/unit -run '^(TestPanelAddress|TestTrafficOverride)$'; fi
  ext=''
  if [[ $os == windows ]];then ext=.exe; fi
  go build -mod=readonly -buildvcs=false -trimpath -ldflags='-s -w -X github.com/komari-monitor/komari-agent/update.CurrentVersion=1.2.13' -o "$root/out/komari-agent-$os-$arch$ext" .
)
if grep -alE 'www.visa.cn/cdn-cgi|api6?.ipify.org|ip.sb/geoip|edge-ip.html.zone|hyperos.mi.com/font-download|ipinfo.io/%s/json|komari-document.pages.dev' out/*; then exit 1; fi
if [[ $os == linux ]]; then
  mkdir -p image
  cp "out/komari-agent-linux-$arch" image/agent
  cp /etc/ssl/certs/ca-certificates.crt image/
  cp licenses/Agent-LICENSE image/
  cat >image/Dockerfile <<'DOCKER'
FROM scratch
COPY ca-certificates.crt /etc/ssl/certs/ca-certificates.crt
COPY Agent-LICENSE /app/LICENSE
COPY agent /app/agent
ENV KOMARI_STATE_DIR=/state
WORKDIR /state
ENTRYPOINT ["/app/agent"]
DOCKER
  image=joan-bbs/komari-agent:1.2.13-r7
  docker build --platform="linux/$arch" -t "$image" image/
  docker save "$image" | gzip -n > "out/komari-agent-docker-$arch.tar.gz"
fi
if [[ $os-$arch == linux-amd64 ]]; then
  tar --exclude=.git -C work -czf out/agent-source.tar.gz agent
  tar --exclude=.git -C work -czf out/server-source.tar.gz server
  cp work/db.gz out/dbip-country-lite.mmdb.gz
fi
if [[ $os == linux ]];then
  mkdir server-image
  cp "out/komari-linux-$arch" server-image/komari
  cp image/ca-certificates.crt licenses/Komari-* server-image/
  cp /usr/share/zoneinfo/Asia/Shanghai server-image/Shanghai
  mkdir server-image/tmp
  chmod 1777 server-image/tmp
  cat >server-image/Dockerfile <<'DOCKER'
FROM scratch
COPY ca-certificates.crt /etc/ssl/certs/ca-certificates.crt
COPY Shanghai /usr/share/zoneinfo/Asia/Shanghai
COPY tmp /tmp/
COPY Komari-* /app/
COPY komari /app/komari
ENV TZ=Asia/Shanghai GIN_MODE=release
USER 65532:65532
WORKDIR /app
ENTRYPOINT ["/app/komari","server"]
DOCKER
  image=joan-bbs/komari:1.2.5-r7
  docker build --platform="linux/$arch" -t "$image" server-image/
  docker save "$image" | gzip -n > "out/komari-server-docker-$arch.tar.gz"
fi
