#!/usr/bin/env bash
# Ephemeral GitHub-hosted runner only. Test a previous installation and the R7 service upgrade.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted ]]
umask 077
# On hosted runners /opt may be group-writable. Use normal root-owned system permissions for this isolated test.
sudo chown root:root /opt
sudo chmod 755 /opt
trap 'echo "Test failed at line $LINENO"' ERR
stage=$(mktemp -d)
addr=http://127.0.0.1:18083
trap 'sudo systemctl stop komari-agent komari || true; sudo rm -rf "$stage"' EXIT
node tests/templates.mjs out/komari-linux-amd64
# Use R3 as published by this repository. No production secrets are used.
git show 7ccb5d38ace80fb40d312454379040e8ee52f7e3:install.sh > "$stage/old.sh"
# Install both R3 services, then exercise R7 upgrades.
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
sudo bash "$stage/old.sh" agent -e "$addr" -t "$token"
sudo bash install.sh upgrade --offline dist-r7
sudo grep -q -- '--month-rotate 8' /etc/systemd/system/komari-agent.service
sudo bash install.sh update-agent --offline dist-r7 --month-rotate 1
sudo grep -qx 'AGENT_MONTH_ROTATE=1' /opt/komari-pinned/agent.env
sudo bash install.sh update-panel --offline dist-r7
login
curl -fsS "$addr/api/nodes" | jq -e '.data[] | select(.name=="Retained")' >/dev/null
curl -fsS "$addr/api/version" | jq -e '.data.version=="1.2.5"' >/dev/null
test "$(curl -fsS "$addr/api/clients/ip")" = 127.0.0.1
rpc '{"jsonrpc":"2.0","method":"admin:testGeoip","params":{"ip":"8.8.8.8"},"id":1}' | jq -e '.result.ISOCode=="US"' >/dev/null
sudo cmp out/komari-agent-linux-amd64 /opt/komari-pinned/komari-agent
sudo cmp out/komari-linux-amd64 /opt/komari-pinned/komari
test "$(sudo stat -c '%a' /opt/komari-pinned/agent.env)" = 600
for i in {1..45}; do
  if curl -fsS "$addr/api/nodes" | jq -e '.data[]|select(.name=="Retained" and (.cpu_name|length)>0)' >/dev/null; then break; fi
  sleep 2
done
curl -fsS "$addr/api/nodes" | jq -e '.data[]|select(.name=="Retained" and (.cpu_name|length)>0)' >/dev/null
sudo systemctl is-active --quiet komari-agent
sudo journalctl -u komari-agent | grep -F 'Komari Agent 1.2.13' >/dev/null
token2=$(rpc '{"jsonrpc":"2.0","method":"admin:addClient","params":{"name":"Custom"},"id":1}' | jq -er '.result.token')
sudo bash install.sh agent -e "$addr" -t "$token2" --offline dist-r7 --install-dir /opt/check-node --install-service-name test-node --ignore-unsafe-cert --enable-auto-update --disable-web-ssh
sudo grep -q -- '--disable-auto-update=false --disable-web-ssh=true --month-rotate 1' /etc/systemd/system/test-node.service
sudo grep -qx 'AGENT_IGNORE_UNSAFE_CERT=true' /opt/check-node/agent.env
sudo systemctl is-active --quiet test-node
sudo test -x /var/lib/test-node-pinned/agent-run-r7
sudo systemctl stop test-node
sudo bash install.sh backup komari
name=$(sudo ls /var/backups/komari-joan/komari | sort |tail -1)
printf 'RESTORE\n' | sudo bash install.sh restore komari "$name"
login
curl -fsS "$addr/api/nodes" | jq -e '.data[]|select(.name=="Retained")' >/dev/null
sudo systemctl start test-node
printf 'PURGE\n' | sudo bash install.sh uninstall test-node
sudo test ! -e /etc/systemd/system/test-node.service
docker load -i out/komari-server-docker-amd64.tar.gz
mkdir "$stage/panel"
sudo chown 65532:65532 "$stage/panel"
docker run -d --name panel-test -v "$stage/panel:/app/data" -p 127.0.0.1:18084:25774 joan-bbs/komari:1.2.5-r7 >/dev/null
for i in {1..45};do if curl -fsS --max-time 3 http://127.0.0.1:18084/api/version 2>/dev/null | jq -e '.data.version=="1.2.5"' >/dev/null;then break;fi; sleep 1;done
curl -fsS --max-time 5 http://127.0.0.1:18084/api/version |jq -e '.data.version=="1.2.5"' >/dev/null || { docker inspect -f "{{.State.Status}} {{.State.ExitCode}}" panel-test; docker logs panel-test 2>&1 |grep -iE "permission denied|^panic|read-only file system" |head; exit 1; }
docker rm -f panel-test
sudo rm -rf "$stage/panel"
source tests/console.sh
echo 'R3 upgrade, default day 1, explicit override and custom service OK.'
# Negative integrity test and a Docker auto-discovery registration.
mkdir "$stage/corrupt"
cp dist-r7/SHA256SUMS "$stage/corrupt"
echo broken > "$stage/corrupt/komari-linux-amd64"
if bash install.sh verify --offline "$stage/corrupt" >/dev/null 2>&1; then exit 1; fi
key=$(openssl rand -hex 16)
rpc '{"jsonrpc":"2.0","method":"admin:editSettings","id":1,"params":{"auto_discovery_key":"'"$key"'"}}' >/dev/null
docker load -i out/komari-agent-docker-amd64.tar.gz
docker run -d --name komari-ci --network host joan-bbs/komari-agent:1.2.13-r7 -e "$addr" --auto-discovery "$key" >/dev/null
for i in {1..35}; do
  if curl -fsS "$addr/api/nodes" | jq -e '.data[]|select((.name|startswith("Auto-")) and (.cpu_name|length)>0)' >/dev/null; then
    docker rm -f komari-ci >/dev/null
    echo 'Upgrade, local GeoIP, login, token, auto-discovery and Docker OK.'
    exit 0
  fi
  sleep 2
done
exit 1
