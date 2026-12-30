#!/usr/bin/env bash
# Komari 1.2.5 + Komari Agent 1.2.13. Joan-bbs R5. Run as a file.
set -Eeuo pipefail
set +x
umask 077
export LC_ALL=C
fail() { printf '错误：%s\n' "$*" >&2; exit 1; }
release=https://github.com/Joan-bbs/komari-install/releases/download/komari-1.2.5-agent-1.2.13-r5
port=8083
bind=0.0.0.0
rotate=1
rotate_set=no
ssh_off=true
updates_off=true
ssh_explicit=no
updates_explicit=no
zone=""
proxy=""
arch=$(uname -m)
mode=menu
endpoint=''
token=''
discovery=''
agent_env=()
tls=()

offline=''
work=''
base=/opt/komari-pinned
units=/etc/systemd/system
panel=komari
node=komari-agent
usage() {
  cat <<'HELP'
bash install.sh [both|server|agent|upgrade|update-agent|update-panel|verify] [选项]
  both     安装主控和本机 Agent，自动创建节点（默认菜单第 1 项）
  server   只安装主控
  agent    只安装 Agent，提示输入面板地址和节点 Token
  upgrade  更新本仓库已安装并运行的主控和节点，只更新现有服务
  update-panel   只更新主控，保留配置和数据
  update-agent   只更新节点，保留连接地址、密钥和流量状态
  verify   仅下载或读取离线包并校验两个程序，不安装
  --port 8083           主控端口
  --local               主控仅监听 127.0.0.1
  --endpoint URL        节点连接的面板地址
  --month-rotate 1      每月流量重置日，0 禁用，1–31 指定日期
  --offline DIR         仅读取指定目录内的R4 发布文件
  --arch amd64|arm64|386   仅用于 verify
  --install-dir /opt/custom  自定义节点目录
  --install-service-name custom-agent  自定义节点服务名
  --install-ghproxy https://proxy.example.org/  代理下载程序文件
  --enable-web-ssh / --enable-auto-update  显式允许远程控制 / 自动更新
  --help                查看帮助
HELP
}
if (( $# )) && [[ $1 != -* ]]; then mode=$1; shift; fi
while (( $# )); do
  case "$1" in
    --disable-auto-update) updates_explicit=yes; updates_off=true; shift ;;
    --enable-auto-update) updates_explicit=yes; updates_off=false; shift ;;
    --disable-web-ssh) ssh_explicit=yes; ssh_off=true; shift ;;
    --enable-web-ssh) ssh_explicit=yes; ssh_off=false; shift ;;
    --memory-include-cache|--gpu|--get-ip-addr-from-nic|--ignore-unsafe-cert)
      [[ $mode == agent ]] || fail '该选项仅适用于 agent'
      case "$1" in
        --memory-include-cache) agent_env+=(AGENT_MEMORY_INCLUDE_CACHE=true) ;;
        --gpu) agent_env+=(AGENT_ENABLE_GPU=true) ;;
        --get-ip-addr-from-nic) agent_env+=(AGENT_GET_IP_ADDR_FROM_NIC=true) ;;
        --ignore-unsafe-cert) agent_env+=(AGENT_IGNORE_UNSAFE_CERT=true); tls=(-k) ;;
      esac
      shift ;;
    -t|--token|--auto-discovery|-i|--interval|--include-nics|--exclude-nics|--include-mountpoint|--install-ghproxy)
      [[ $mode == agent && $# -ge 2 && -n $2 ]] || fail "$1 需要 agent 模式和非空参数"
      case "$1" in
        -t|--token) token=$2 ;;
        --auto-discovery) discovery=$2 ;;
        -i|--interval)
          [[ $2 =~ ^[1-9][0-9]*(\.[0-9]+)?$ ]] || fail '采集间隔至少 1 秒'
          agent_env+=("AGENT_INTERVAL=$2") ;;
        --install-ghproxy)
          [[ $2 =~ ^https://[a-zA-Z0-9.-]+(:[0-9]+)?(/[a-zA-Z0-9._/-]*)?$ ]] || fail '需要 HTTPS 代理前缀'
          proxy=${2%/}/ ;;
        *)
          [[ $2 =~ ^[a-zA-Z0-9.,_:/@*?+-]+$ || ( $1 == --include-mountpoint && $2 =~ ^[a-zA-Z0-9.,_:/@+\;-]+$ ) ]] || fail '无效的网卡或挂载点'
          case "$1" in
            --include-nics) agent_env+=("AGENT_INCLUDE_NICS=$2") ;;
            --exclude-nics) agent_env+=("AGENT_EXCLUDE_NICS=$2") ;;
            --include-mountpoint) agent_env+=("AGENT_INCLUDE_MOUNTPOINTS=$2") ;;
          esac ;;
      esac
      shift 2 ;;
    --install-dir|--install-service-name)
      [[ ( $mode == agent || $mode == update-agent ) && $# -ge 2 ]] || fail '请使用 agent 或 update-agent 模式'
      if [[ $1 == --install-dir ]]; then
        base=${2%/}
        [[ $base =~ ^/(opt|usr/local|srv)(/[a-zA-Z0-9_-][a-zA-Z0-9._-]*)+$ ]] || fail '请使用 /opt、/srv 或 /usr/local 下的独立目录'
      else
        [[ $2 =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]{0,62}$ && $2 != komari ]] || fail '服务名称无效'
        node=$2
      fi
      shift 2 ;;
    --timezone)
      [[ $# -ge 2 && $2 =~ ^[a-zA-Z0-9_+/-]+$ && -f /usr/share/zoneinfo/$2 ]] || fail "请指定有效时区"
      zone=$2;shift 2 ;;
    --port|--month-rotate|--endpoint|-e|--offline|--arch)
      [[ $# -ge 2 && -n $2 ]] || fail "$1 缺少参数"
      case "$1" in
        --port) port=$2 ;;
        --month-rotate) rotate=$2; rotate_set=yes ;;
        -e|--endpoint) endpoint=$2 ;;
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
case "$mode" in both|agent|server|upgrade|update-agent|update-panel|verify) ;; *) usage; exit 2 ;; esac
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
  if [[ $node != komari-agent && $base == /opt/komari-pinned ]]; then base=/opt/komari-pinned/$node; fi
  parent=$base
  while [[ $parent != / ]]; do
    [[ ! -L $parent ]] || fail '拒绝符号链接目录'
    if [[ -e $parent ]]; then
      [[ -d $parent && $(stat -c %u "$parent") == 0 ]] && (( (8#$(stat -c %a "$parent") & 0022) == 0 )) || fail "目录权限不安全 $parent"
    fi
    parent=$(dirname "$parent")
  done
  if [[ $mode == agent && $base != /opt/komari-pinned && -e $base ]]; then fail '自定义安装目录必须是新目录'; fi
  targets=()
  for svc in "$panel" "$node"; do
    case "$mode:$svc" in
      server:"$node"|agent:komari|update-panel:"$node"|update-agent:komari) continue ;;
    esac
    if [[ $mode == upgrade || $mode == update-* ]]; then
      if [[ $mode == upgrade && ! -e $base/$svc && ! -e $units/$svc.service ]]; then continue; fi
      [[ -f $base/$svc && ! -L $base/$svc && -f $units/$svc.service ]] &&
        { grep -Fq "ExecStart=$base/$svc " "$units/$svc.service" || grep -Fxq "# Managed agent: $base/$svc" "$units/$svc.service"; } || fail "仅支持本仓库安装的 $svc"
      systemctl is-active --quiet "$svc.service" || fail "请先启动原服务 $svc"
      targets+=("$svc")
    elif [[ -e $units/$svc.service || -L $units/$svc.service || -e $base/$svc || -L $base/$svc || -e /var/lib/$svc-pinned || -L /var/lib/$svc-pinned || -e /var/lib/private/$svc-pinned ]] || systemctl cat "$svc.service" >/dev/null 2>&1; then
      fail "$svc 已存在或留有数据。请使用 upgrade 更新已有部署。"
    fi
  done
  if [[ $mode == both || $mode == server ]]; then
    sockets=(/proc/net/tcp)
    if [[ -r /proc/net/tcp6 ]]; then sockets+=(/proc/net/tcp6); fi
    if awk -v p="$(printf '%04X' "$port")" '$4=="0A" && $2 ~ ":"p"$" {found=1} END{exit !found}' "${sockets[@]}"; then
      fail "端口 $port 已被占用，请指定 --port"
    fi
  fi
fi
if [[ -z $offline || ( $mode != agent && $mode != verify ) || -n $discovery ]]; then
  command -v curl >/dev/null || fail '需要 curl，Debian/Ubuntu 请执行 apt-get update && apt-get install -y curl ca-certificates'
fi
if [[ $mode == agent ]]; then
  if [[ -z $endpoint ]]; then read -r -p '面板地址（含 http:// 或 https://）：' endpoint </dev/tty; fi
  endpoint=${endpoint%/}
  [[ $endpoint =~ ^https?://([a-zA-Z0-9._-]+|\[[0-9a-fA-F:]+\])(:[0-9]{1,5})?$ ]] || fail '请输入完整面板根地址，如 https://monitor.example.com'
  if [[ $endpoint == http://* ]]; then echo '提示：HTTP 明文传输，仅建议在受信网络内使用。'; fi
  if [[ -z $discovery ]]; then
    if [[ -z $token ]]; then read -rs -p '节点 Token（隐藏输入）：' token </dev/tty; echo; fi
    [[ $token =~ ^[a-zA-Z0-9._~-]+$ ]] || fail 'Token 为空或含非法字符'
  else
    [[ -z $token && $discovery =~ ^[a-zA-Z0-9._~+=/-]{12,}$ ]] || fail '自动发现密钥无效或同时指定了 Token'
  fi
fi
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
trap 'exit 130' INT TERM
previous_hash() {
  case "$1" in
    r3-komari-agent-linux-386) echo cc09388a74152a372d9e0d818f5145deddbbf1b3dcc3b4acb9c11cb34cd7a943 ;;
    r3-komari-agent-linux-amd64) echo 25219f85c3169b67985856c21aa44ff7e20fc460d88f2ee5118062da7d69488b ;;
    r3-komari-agent-linux-arm64) echo 0b773e2e4be9106a3a4387e1c283e35f3aee4112de9b6c5acd79191b8878a55b ;;
    r3-komari-linux-386) echo 3bbc8c337d317823e4fd40bdb6134a15755df1bd627948a2ad53c23a962fab84 ;;
    r3-komari-linux-amd64) echo a66e2aba8fbbd03f67909a04c75f31c79af8de180b6de81646c3b63402744fcc ;;
    r3-komari-linux-arm64) echo 607ffc062accadc064e1f6d60d3e2dfa0c871996424b7e318f30f42ac1ebb275 ;;
    r4-komari-agent-linux-386) echo d42d0789806c18697027e564ec034f3d4ead97aba50b615c1af1d18ae1c2ffb1 ;;
    r4-komari-agent-linux-amd64) echo 894f6b0e16d05871d69ceb57c3608e1aa93ceefb61cf1dbf501e284856297323 ;;
    r4-komari-agent-linux-arm64) echo e357add1fcaf8bf1fd8fe44508db71722e05592c6747a338d4cca8992efd91a1 ;;
    r4-komari-linux-386) echo c4e7011164b4c01a3303ab73857530188fc3e230859f423c1bf0b81156f6d4b5 ;;
    r4-komari-linux-amd64) echo d973d1f0d2e78c925b9afc240befba49399cf97a38c489b0bcbf2f26702dbfe4 ;;
    r4-komari-linux-arm64) echo 33cc371d2c54030262ac421df8e557f450835690654935cae9441a8408ed06fe ;;
    r2-arm64) echo 93b36dd08b67acd2676a1807b13fe2582ae592da750025649a2a6e233f921c55 ;;
    r2-amd64) echo b17082178cb1871192dbddee64a41fced8864004235a91706288398c907ac65e ;;
    r2-386) echo 8486e485151bb6046b98af50fd16a2900f341ec0298a7cf307a8498337939464 ;;
    komari-linux-386) echo 631acee0b70628b5f2d41460bbb2953b20d248c9bd5bb9696fc866c78b40ae3c ;;
    komari-linux-amd64) echo 3bafe42cbfb3d0eeebe6757330e104c0ca2f0c9f16f70f4bc85257425f9dc64f ;;
    komari-linux-arm64) echo 4962a7e1336bdbaa41eab20646c4d4be113990ab75d5a643961031ebb7a154e2 ;;
    komari-agent-linux-386) echo e95260df59c0d1cfe35a1093e9a63e0a7d7544aa6a16e8a2ee94b05169355509 ;;
    komari-agent-linux-amd64) echo d84c6e37816a2ca35c2583d20044b158109b993e13b3ce5fafcf5fdf446b5736 ;;
    komari-agent-linux-arm64) echo fa441e97a65560b6fc376972926b670fe5ca407df124a806a96a3c4ba51df868 ;;
    *) fail '找不到官方校验值' ;;
  esac
}

download() {
  local name=$1 prefix=$proxy
  if [[ $name == SHA256SUMS ]]; then prefix=""; fi
  if [[ -n $offline ]]; then
    cp -- "$offline/$name" "$work/$name"
  else
    curl -q -fLsS --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 15 --max-time 300 "${prefix}$release/$name" -o "$work/$name"
  fi
}
download SHA256SUMS
fetch() {
  local file=$1-linux-$arch expected
  if [[ $1 == "$node" ]]; then file=komari-agent-linux-$arch; fi
  expected=$(awk -v f="$file" '$2==f {print $1}' "$work/SHA256SUMS")
  [[ $expected =~ ^[a-f0-9]{64}$ ]] || fail "校验清单中缺少 $file"
  download "$file"
  (cd "$work" && printf '%s  %s\n' "$expected" "$file" | sha256sum -c -) || fail "$file 校验失败"
  if [[ $1 != komari-agent && $1 == "$node" ]]; then cp "$work/$file" "$work/$node-linux-$arch"; fi
}
check_service() {
  local svc=$1
  if [[ $svc == "$panel" ]]; then
    for i in {1..40}; do
      if systemctl is-active --quiet "$svc.service" && curl -q --noproxy '*' -fsS --max-time 3 "http://127.0.0.1:$port/api/version" 2>/dev/null | grep -Fq '"version":"1.2.5"'; then return 0; fi
      sleep 1
    done
    return 1
  fi
  sleep 4
  systemctl is-active --quiet "$svc.service"
}
make_service() {
  local svc=$1 args=$2 envfile=$3
  if [[ ${4:-new} == new ]]; then
    install -m 0755 "$work/$svc-linux-$arch" "$base/$svc"
    sha256sum "$base/$svc" | cut -d' ' -f1 > "$base/.$svc.installed"
  fi
  local binary=$base/$svc before=''
  if [[ $svc == "$node" && $updates_off == false ]]; then
    binary=/var/lib/$svc-pinned/agent-run-r5
    before="# Managed agent: $base/$svc
ExecStartPre=/bin/sh -c 'test -x $binary || install -m 700 $base/$svc $binary'"
  fi
  cat > "$work/$svc.service" <<UNIT
[Unit]
Description=$svc (Joan-bbs R5)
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
$before
ExecStart=$binary $args
UMask=0077
NoNewPrivileges=yes
Restart=on-failure
RestartSec=5s

[Install]
WantedBy=multi-user.target
UNIT
  install -m 0644 "$work/$svc.service" "$units/$svc.service"
  systemctl daemon-reload
  if [[ ${4:-new} == new ]]; then
    if ! systemctl enable --now "$svc.service"; then
      systemctl disable --now "$svc.service" || true
      rm -f "$units/$svc.service" "$base/$svc" "$base/.$svc.installed"
      systemctl daemon-reload
      fail "启动失败，已撤销新服务，保留状态与配置"
    fi
  fi
}
verify_link(){
  local id logtext=""
  id=$(systemctl show "$node" -p InvocationID --value)
  if [[ -z $id ]];then echo "无法获取节点日志，请在面板确认";return;fi
  for n in {1..12};do
    logtext=$(journalctl "_SYSTEMD_INVOCATION_ID=$id" --no-pager -o cat -n 50 2>/dev/null || true)
    if [[ $logtext == *"WebSocket connected using"* ]];then echo "节点 WebSocket 已连接";return;fi
    sleep 1
  done
  case "$logtext" in
    *x509*) echo "证书校验失败" ;;
    *401*|*403*) echo "面板拒绝连接，请核对节点凭据" ;;
    *timeout*) echo "连接超时，请检查地址和防火墙" ;;
    *) echo "未确认 WebSocket 连接，请检查面板在线状态和反向代理" ;;
  esac
}
upgrade_services() {
  local svc hash backupdir next
  local -a changed=()
  (( ${#targets[@]} > 0 )) || fail '未检测到已安装的主控或节点'
  # Stage and verify every file before changing any running component.
  for svc in "${targets[@]}"; do
    fetch "$svc"
    if cmp -s "$base/$svc" "$work/$svc-linux-$arch"; then echo "$svc 已是 R5"; continue; fi
    hash=$(sha256sum "$base/$svc" | cut -d' ' -f1)
    canonical=komari-agent
    if [[ $svc == "$panel" ]]; then canonical=komari; fi
    if [[ $hash != "$(previous_hash "$canonical-linux-$arch")" && $hash != "$(previous_hash "r3-$canonical-linux-$arch")" && $hash != "$(previous_hash "r4-$canonical-linux-$arch")" && $hash != "$(cat "$base/.$svc.installed" 2>/dev/null || true)" ]]; then
      [[ $svc == "$panel" && $hash == "$(previous_hash "r2-$arch")" ]] || fail "$svc 版本未知，停止覆盖"
    fi
    if [[ $svc == "$panel" ]]; then
      port=$(sed -nE 's/^ExecStart=.* server -l (0[.]0[.]0[.]0|127[.]0[.]0[.]1):([0-9]+)$/\2/p' "$units/$svc.service")
      [[ $port =~ ^[0-9]+$ ]] || fail '无法确认主控监听端口'
    fi
    changed+=("$svc")
  done
  if (( ${#changed[@]}==0 )); then return 0; fi
  backupdir=$(mktemp -d "$base/backup.XXXXXXXX")
  for svc in "${changed[@]}"; do
    cp -p -- "$base/$svc" "$backupdir/$svc"
    install -m 0755 "$work/$svc-linux-$arch" "$backupdir/$svc.next"
  done
  printf '旧程序备份 %s\n' "$backupdir"
  for svc in "${changed[@]}"; do
    if mv -fT "$backupdir/$svc.next" "$base/$svc" && systemctl restart "$svc.service" && check_service "$svc"; then
      echo "$svc 已更新到 R5"
    else
      echo '健康检查失败，恢复原程序' >&2
      for next in "${changed[@]}"; do
        if [[ ! -e $backupdir/$next.next ]]; then
          mv -fT "$backupdir/$next" "$base/$next"
          systemctl restart "$next.service" || echo "请检查 $next" >&2
        fi
      done
      fail '更新未完成'
    fi
  done
}
if [[ $mode == upgrade || $mode == update-* ]]; then
  upgrade_services
  for svc in "${targets[@]}"; do
    if [[ $svc == "$node" ]]; then
      prev=$units/$svc.service
      envfile=$base/agent.env
      [[ -f $envfile && ! -L $envfile ]] || fail '缺少节点配置'
      if [[ $rotate_set != yes ]]; then
        rotate=$(sed -nE 's/^ExecStart=.*--month-rotate ([0-9]+).*$/\1/p' "$prev")
        override=$(sed -n 's/^AGENT_MONTH_ROTATE=//p' "$envfile"|tail -1)
        rotate=${override:-${rotate:-1}}
      fi
      [[ $rotate =~ ^(0|[1-9]|[12][0-9]|3[01])$ ]] || fail "无法识别流量重置日"
      if [[ $ssh_explicit == no ]] && grep -q -- '--disable-web-ssh=false' "$prev"; then ssh_off=false;fi
      if [[ $updates_explicit == no ]] && grep -q -- '--disable-auto-update=false' "$prev"; then updates_off=false;fi
      cp "$prev" "$work/old.service"
      cp "$envfile" "$work/previous.env"
      sed '/^AGENT_MONTH_ROTATE=/d' "$envfile" > "$work/new.env"
      echo "AGENT_MONTH_ROTATE=$rotate" >> "$work/new.env"
      if [[ -n $zone ]];then sed -i '/^KOMARI_TZ=/d' "$work/new.env";echo "KOMARI_TZ=$zone" >> "$work/new.env";fi
      install -m600 "$work/new.env" "$envfile"
      make_service "$node" "--disable-auto-update=$updates_off --disable-web-ssh=$ssh_off --month-rotate $rotate" "$envfile" refresh
      if ! systemctl restart "$svc" || ! check_service "$svc"; then
        install -m600 "$work/previous.env" "$envfile"
        install -m644 "$work/old.service" "$prev";systemctl daemon-reload
        systemctl restart "$svc"
        fail '节点配置失败，已恢复配置'
      fi
      echo "流量重置日 $rotate"
      verify_link
    fi
    sha256sum "$base/$svc" | cut -d' ' -f1 > "$base/.$svc.installed"
  done
  exit 0
fi
if [[ $mode != agent ]]; then fetch komari; fi
if [[ $mode != server ]]; then fetch "$node"; fi
if [[ $mode == verify ]]; then exit 0; fi
if [[ -n $discovery ]]; then
  # Exchange the key once. The unmodified agent needs only the returned node token.
  printf 'Authorization: Bearer %s\n' "$discovery" > "$work/header"
  unset discovery
  curl -q -fsS "${tls[@]}" --max-time 20 -X POST -H "@$work/header" \
    "$endpoint/api/clients/register?name=$(uname -n | tr -cd 'A-Za-z0-9._-')" > "$work/register" || fail '自动发现失败，请检查面板地址和密钥'
  token=$(sed -nE 's/.*"token":"([a-zA-Z0-9._~-]+)".*/\1/p' "$work/register")
  [[ $token =~ ^[a-zA-Z0-9._~-]+$ ]] || fail '自动发现未返回节点 Token'
fi

(umask 022; mkdir -p -m 0755 "$base")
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
  if (( ${#agent_env[@]} )); then printf '%s\n' "${agent_env[@]}" >> "$work/agent.env"; fi
  if [[ -n $zone ]];then echo "KOMARI_TZ=$zone" >> "$work/agent.env";fi
  install -m 0600 "$work/agent.env" "$base/agent.env"
  unset token
  make_service "$node" "--disable-auto-update=$updates_off --disable-web-ssh=$ssh_off --month-rotate $rotate" "$base/agent.env"
  sleep 2
  systemctl is-active --quiet "$node" || fail "请检查 journalctl -u $node"
  verify_link
  echo "Agent 1.2.13 服务已启动，流量重置日 $rotate。请在面板确认节点在线。"
fi
