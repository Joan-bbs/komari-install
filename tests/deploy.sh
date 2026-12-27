#!/usr/bin/env bash
# Ephemeral GitHub-hosted runner only. Test a previous installation and the R3 service upgrade.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted ]]
umask 077
stage=$(mktemp -d)
addr=http://127.0.0.1:18083
trap 'sudo systemctl stop komari-agent komari || true; rm -rf "$stage"' EXIT
node tests/templates.mjs out/komari-linux-amd64
# Use R2 as published by this repository. No production secrets are used.
git show 936bf93932499980427fec97671769feff289677:install.sh > "$stage/old.sh"
# Avoid IP detection and registration on the old agent. Test a real R2 server upgrade,
# then create a node and install the new agent with its generated credential.
sudo bash "$stage/old.sh" server --local --port 18083 > "$stage/log"
pw=$(awk '/^初始密码/{print $2}' "$stage/log")
test -n "$pw"
login() {
  printf '{"username":"admin","password":"%s"}' "$pw" | curl -fsS -c "$stage/cookie" -H 'Content-Type: application/json' --data-binary @- "$addr/api/login" >/dev/null
}
rpc() {
  curl -fsS -b "$stage/cookie" -H 'Content-Type: application/json' -d "$1" "$addr/api/rpc2"
}
login
token=$(rpc '{"jsonrpc":"2.0","method":"admin:addClient","params":{"name":"Retained"},"id":1}' | jq -er '.result.token')
sudo bash install.sh upgrade --offline dist-r3
sudo bash install.sh update-panel --offline dist-r3
login
curl -fsS "$addr/api/nodes" | jq -e '.data[] | select(.name=="Retained")' >/dev/null
curl -fsS "$addr/api/version" | jq -e '.data.version=="1.2.5"' >/dev/null
test "$(curl -fsS "$addr/api/clients/ip")" = 127.0.0.1
rpc '{"jsonrpc":"2.0","method":"admin:testGeoip","params":{"ip":"8.8.8.8"},"id":1}' | jq -e '.result.ISOCode=="US"' >/dev/null
sudo bash install.sh agent -e "$addr" -t "$token" --offline dist-r3 --month-rotate 8
test "$(sudo stat -c '%a' /opt/komari-pinned/agent.env)" = 600
for i in {1..45}; do
  if curl -fsS "$addr/api/nodes" | jq -e '.data[]|select(.name=="Retained" and (.cpu_name|length)>0)' >/dev/null; then break; fi
  sleep 2
done
curl -fsS "$addr/api/nodes" | jq -e '.data[]|select(.name=="Retained" and (.cpu_name|length)>0)' >/dev/null
sudo systemctl is-active --quiet komari-agent
sudo journalctl -u komari-agent | grep -F 'Komari Agent 1.2.13' >/dev/null
# Simulate an old managed Agent file and exercise the atomic replacement as well.
curl -fsSL --retry 3 'https://github.com/komari-monitor/komari-agent/releases/download/1.2.13/komari-agent-linux-amd64' -o "$stage/r2"
echo "d84c6e37816a2ca35c2583d20044b158109b993e13b3ce5fafcf5fdf446b5736  $stage/r2" | sha256sum -c -
sudo install -m755 "$stage/r2" /opt/komari-pinned/old
sudo mv -fT /opt/komari-pinned/old /opt/komari-pinned/komari-agent
sudo bash install.sh upgrade --offline dist-r3
sudo cmp out/komari-agent-linux-amd64 /opt/komari-pinned/komari-agent
# Negative integrity test and a Docker auto-discovery registration.
mkdir "$stage/corrupt"
cp dist-r3/SHA256SUMS "$stage/corrupt"
echo broken > "$stage/corrupt/komari-linux-amd64"
if bash install.sh verify --offline "$stage/corrupt" >/dev/null 2>&1; then exit 1; fi
key=$(openssl rand -hex 16)
rpc '{"jsonrpc":"2.0","method":"admin:editSettings","id":1,"params":{"auto_discovery_key":"'"$key"'"}}' >/dev/null
docker load -i out/komari-agent-docker-amd64.tar.gz
docker run -d --name komari-ci --network host joan-bbs/komari-agent:1.2.13-r3 -e "$addr" --auto-discovery "$key" >/dev/null
for i in {1..35}; do
  if curl -fsS "$addr/api/nodes" | jq -e '.data[]|select((.name|startswith("Auto-")) and (.cpu_name|length)>0)' >/dev/null; then
    docker rm -f komari-ci >/dev/null
    echo 'Upgrade, local GeoIP, login, token, auto-discovery and Docker OK.'
    exit 0
  fi
  sleep 2
done
exit 1
