#!/usr/bin/env bash
# Komari 1.2.5 + Komari Agent 1.2.13. Only run this installer as a file.
set -Eeuo pipefail
set +x
umask 077
export LC_ALL=C
fail() { printf '错误：%s\n' "$*" >&2; exit 1; }
port=8083
bind=0.0.0.0
rotate=8
arch=$(uname -m)
mode=menu
endpoint=''
token=''
offline=''
work=''
base=/opt/komari-pinned
units=/etc/systemd/system
panel=komari
node=komari-agent
usage() {
  cat <<'HELP'
bash install.sh [both|server|agent|verify] [选项]
  both     安装主控和本机 Agent，自动创建节点（默认菜单第 1 项）
  server   只安装主控
  agent    只安装 Agent，提示输入面板地址和节点 Token
  verify   仅下载或读取离线包并校验两个程序，不安装
  --port 8083           主控端口
  --local               主控仅监听 127.0.0.1
  --endpoint URL        节点连接的面板地址
  --month-rotate 8      每月流量重置日，0 禁用，1–31 指定日期
  --offline DIR         仅读取指定目录内的官方文件
  --arch amd64|arm64|386   仅用于 verify
  --help                查看帮助
HELP
}
if (( $# )) && [[ $1 != -* ]]; then mode=$1; shift; fi
while (( $# )); do
  case "$1" in
    --port|--month-rotate|--endpoint|--offline|--arch)
      [[ $# -ge 2 && -n $2 ]] || fail "$1 缺少参数"
      case "$1" in
        --port) port=$2 ;;
        --month-rotate) rotate=$2 ;;
        --endpoint) endpoint=$2 ;;
        --offline) offline=$2 ;;
        --arch) [[ $mode == verify ]] || fail '--arch 仅用于 verify'; arch=$2 ;;
      esac
      shift 2 ;;
    --local) bind=127.0.0.1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) fail "未知参数 $1" ;;
  esac
done
case "$arch" in
  amd64|x86_64) arch=amd64 ;;
  arm64|aarch64) arch=arm64 ;;
  386|i?86) arch=386 ;;
  *) fail "不支持的架构 $arch" ;;
esac
[[ $(uname -s) == Linux ]] || fail '仅支持 Linux'
if [[ $mode == menu ]]; then
  printf '%s\n' 'Komari 1.2.5 + Agent 1.2.13' '1. 主控和本机节点' '2. 仅主控' '3. 仅 Agent' '4. 校验安装包' '0. 退出'
  read -r -p '请选择 [1]：' choice </dev/tty
  case "$choice" in
    1|'') mode=both ;; 2) mode=server ;; 3) mode=agent ;; 4) mode=verify ;; 0) exit 0 ;; *) fail '无效选择' ;;
  esac
fi
case "$mode" in both|agent|server|verify) ;; *) usage; exit 2 ;; esac
[[ $port =~ ^[1-9][0-9]{0,4}$ ]] && ((port >= 1024 && port <= 65535)) || fail '端口范围为 1024–65535'
[[ $rotate =~ ^(0|[1-9]|[12][0-9]|3[01])$ ]] || fail '流量重置日范围为 0–31'
[[ -z $endpoint || $mode == agent ]] || fail '--endpoint 仅用于 agent 模式'
if [[ -z $offline && $0 == */* && -d ${0%/*}/bin && -f ${0%/*}/bin/komari-linux-$arch ]]; then
  offline=${0%/*}/bin
elif [[ -z $offline && $0 != */* && -f bin/komari-linux-$arch ]]; then
  offline=bin
fi
if [[ -n $offline ]]; then
  [[ -d $offline ]] || fail '离线目录不存在'
  offline=$(cd -- "$offline" && pwd -P)
fi
if [[ $mode != verify ]]; then
  (( EUID == 0 )) || fail '请使用 root 运行安装命令'
  [[ -d /run/systemd/system ]] && command -v systemctl >/dev/null || fail '需要正在运行的 systemd'
  command -v flock >/dev/null || fail '请先安装 util-linux（flock）'
  exec 9>/run/komari-pinned.lock
  flock -n 9 || fail '另一个安装进程正在运行'
  for svc in "$panel" "$node"; do
    if [[ $mode == server && $svc == "$node" || $mode == agent && $svc == "$panel" ]]; then continue; fi
    if [[ -e $units/$svc.service || -L $units/$svc.service || -e $base/$svc || -e /var/lib/$svc-pinned || -L /var/lib/$svc-pinned || -e /var/lib/private/$svc-pinned ]] || systemctl cat "$svc.service" >/dev/null 2>&1; then
      fail "$svc 已存在或留有数据。为保护原配置，本次未覆盖。"
    fi
  done
  if [[ $mode != agent ]]; then
    sockets=(/proc/net/tcp)
    if [[ -r /proc/net/tcp6 ]]; then sockets+=(/proc/net/tcp6); fi
    if awk -v p="$(printf '%04X' "$port")" '$4=="0A" && $2 ~ ":"p"$" {found=1} END{exit !found}' "${sockets[@]}"; then
      fail "端口 $port 已被占用，请指定 --port"
    fi
  fi
fi
if [[ -z $offline || $mode == both || $mode == server ]]; then
  command -v curl >/dev/null || fail '需要 curl，Debian/Ubuntu 请执行 apt-get update && apt-get install -y curl ca-certificates'
fi
if [[ $mode == agent ]]; then
  if [[ -z $endpoint ]]; then read -r -p '面板地址（含 http:// 或 https://）：' endpoint </dev/tty; fi
  endpoint=${endpoint%/}
  [[ $endpoint =~ ^https?://([a-zA-Z0-9._-]+|\[[0-9a-fA-F:]+\])(:[0-9]{1,5})?$ ]] || fail '请输入完整面板根地址，如 https://monitor.example.com'
  if [[ $endpoint == http://* ]]; then echo '提示：HTTP 明文传输，仅建议在受信网络内使用。'; fi
  read -rs -p '节点 Token（隐藏输入）：' token </dev/tty
  echo
  [[ $token =~ ^[a-zA-Z0-9._~-]+$ ]] || fail 'Token 为空或含非法字符'
fi
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
trap 'exit 130' INT TERM
checksum() {
  case "$1" in
    komari-linux-386) echo 631acee0b70628b5f2d41460bbb2953b20d248c9bd5bb9696fc866c78b40ae3c ;;
    komari-linux-amd64) echo 3bafe42cbfb3d0eeebe6757330e104c0ca2f0c9f16f70f4bc85257425f9dc64f ;;
    komari-linux-arm64) echo 4962a7e1336bdbaa41eab20646c4d4be113990ab75d5a643961031ebb7a154e2 ;;
    komari-agent-linux-386) echo e95260df59c0d1cfe35a1093e9a63e0a7d7544aa6a16e8a2ee94b05169355509 ;;
    komari-agent-linux-amd64) echo d84c6e37816a2ca35c2583d20044b158109b993e13b3ce5fafcf5fdf446b5736 ;;
    komari-agent-linux-arm64) echo fa441e97a65560b6fc376972926b670fe5ca407df124a806a96a3c4ba51df868 ;;
    *) fail '找不到官方校验值' ;;
  esac
}
fetch() {
  local name=$1 ver=$2 file=$1-linux-$arch expected
  expected=$(checksum "$file")
  if [[ -n $offline ]]; then
    cp -- "$offline/$file" "$work/$file"
  else
    echo "下载官方 $name $ver ($arch)"
    curl -q -fLSs --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 15 --max-time 300 \
      "https://github.com/komari-monitor/$name/releases/download/$ver/$file" -o "$work/$file"
  fi
  (cd "$work" && printf '%s  %s\n' "$expected" "$file" | sha256sum -c -) || fail "$file 校验失败，停止安装"
}
if [[ $mode != agent ]]; then fetch komari 1.2.5; fi
if [[ $mode != server ]]; then fetch komari-agent 1.2.13; fi
if [[ $mode == verify ]]; then exit 0; fi

install -d -m 0755 "$base"
make_service() {
  local svc=$1 args=$2 envfile=$3
  install -m 0755 "$work/$svc-linux-$arch" "$base/$svc"
  cat > "$work/$svc.service" <<UNIT
[Unit]
Description=$svc (pinned official release)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
DynamicUser=yes
StateDirectory=$svc-pinned
StateDirectoryMode=0700
WorkingDirectory=/var/lib/$svc-pinned
Environment=TZ=Asia/Shanghai GIN_MODE=release
EnvironmentFile=$envfile
ExecStart=$base/$svc $args
UMask=0077
NoNewPrivileges=yes
Restart=on-failure
RestartSec=5s

[Install]
WantedBy=multi-user.target
UNIT
  install -m 0644 "$work/$svc.service" "$units/$svc.service"
  systemctl daemon-reload
  systemctl enable --now "$svc.service"
}
api() {
  curl -q --noproxy '*' --connect-timeout 2 --max-time 5 -fsS -H 'Content-Type: application/json' "$@"
}
if [[ $mode != agent ]]; then
  password=$(od -An -N18 -tx1 /dev/urandom | tr -d ' \n')
  [[ ${#password} == 36 ]] || fail '随机密码生成失败'
  printf 'ADMIN_USERNAME=admin\nADMIN_PASSWORD=%s\n' "$password" > "$work/initial"
  install -m 0600 "$work/initial" "$base/initial.env"
  endpoint=http://127.0.0.1:$port
  make_service "$panel" "server -l $bind:$port" "-$base/initial.env"
  ready=no
  for i in {1..45}; do
    if api "$endpoint/api/version" 2>/dev/null | grep -Fq '"version":"1.2.5"' && systemctl is-active --quiet "$panel"; then ready=yes; break; fi
    sleep 1
  done
  [[ $ready == yes ]] || fail "面板未就绪，请查看 journalctl -u $panel，初始凭据保存在 $base/initial.env"
  rm -f -- "$base/initial.env"
  printf 'Komari 1.2.5 已就绪。地址 http://%s:%s\n用户名 admin\n初始密码 %s\n' "$bind" "$port" "$password"
  echo '请保存后尽快改密。'
  if [[ $bind == 0.0.0.0 ]]; then echo '远程访问请将 0.0.0.0 换成服务器 IP，并配置 HTTPS。'; fi
  if [[ $mode == both ]]; then
    printf '{"username":"admin","password":"%s"}' "$password" | api -c "$work/cookies" --data-binary @- "$endpoint/api/login" >/dev/null || fail '主控已安装，自动登录失败。请手动新建节点后使用 agent 模式。'
    api -b "$work/cookies" -d '{"jsonrpc":"2.0","method":"admin:addClient","params":{"name":"Local"},"id":1}' \
      "$endpoint/api/rpc2" > "$work/result" || true
    api -b "$work/cookies" "$endpoint/api/logout" >/dev/null || true
    token=$(sed -nE 's/.*"token":"([a-zA-Z0-9._~-]+)".*/\1/p' "$work/result")
    [[ $token =~ ^[a-zA-Z0-9._~-]+$ ]] || fail '主控已安装，请在面板检查 Local 节点后使用 agent 模式'
  fi
  unset password
fi
if [[ $mode != server ]]; then
  printf 'AGENT_ENDPOINT=%s\nAGENT_TOKEN=%s\n' "$endpoint" "$token" > "$work/agent.env"
  install -m 0600 "$work/agent.env" "$base/agent.env"
  unset token
  make_service "$node" "--disable-auto-update --disable-web-ssh --month-rotate $rotate" "$base/agent.env"
  sleep 2
  systemctl is-active --quiet "$node" || fail "请检查 journalctl -u $node"
  echo "Agent 1.2.13 服务已启动，流量重置日 $rotate。请在面板确认节点在线。"
fi
