#!/usr/bin/env bash
# Komari 1.2.5 + Komari Agent 1.2.13. Joan-bbs R7. Run as a file.
set -Eeuo pipefail
set +x
umask 077
export LC_ALL=C
fail() { printf '错误：%s\n' "$*" >&2; exit 1; }
release=https://github.com/Joan-bbs/komari-install/releases/download/komari-1.2.5-agent-1.2.13-r7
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
ticket=''
agent_env=()
tls=()

offline=''
work=''
base=/opt/komari-pinned
units=/etc/systemd/system
panel=komari
node=komari-agent
# Managed Linux installations. The service file is the registry for custom names.
dependencies(){
  local missing=no
  for cmd in "$@";do command -v "$cmd" >/dev/null || missing=yes;done
  [[ $missing == yes ]] || return 0
  (( EUID == 0 )) || fail '需要 root 安装依赖'
  [[ -z ${offline:-} ]] || fail '离线安装前请先安装依赖'
  if command -v apt-get >/dev/null;then apt-get update && apt-get install -y curl ca-certificates util-linux python3 tar
  elif command -v apk >/dev/null;then apk add bash curl ca-certificates util-linux python3 tar coreutils
  elif command -v dnf >/dev/null;then dnf install -y curl ca-certificates util-linux python3 tar
  else fail '请安装 curl、ca-certificates、util-linux、tar 和 python3';fi
}
discover(){
  local unit name entry
  for unit in /etc/systemd/system/*.service;do
    [[ -f $unit && ! -L $unit ]] || continue
    name=${unit##*/};name=${name%.service}
    [[ $name =~ ^[A-Za-z0-9][A-Za-z0-9_-]{0,62}$ ]] || continue
    grep -Fxq "StateDirectory=$name-pinned" "$unit" || continue
    grep -Fxq "WorkingDirectory=/var/lib/$name-pinned" "$unit" || continue
    entry=$(sed -n 's/^# Managed agent: //p' "$unit"|head -1)
    if [[ -z $entry ]];then entry=$(sed -n 's/^ExecStart=\([^ ]*\) .*/\1/p' "$unit"|head -1);fi
    [[ $entry =~ ^/(opt|srv|usr/local)/[a-zA-Z0-9_./-]+$ && $entry == */"$name" && $entry != *..* ]] || continue
    [[ $name == komari || $(grep -Fxc "EnvironmentFile=${entry%/*}/agent.env" "$unit") == 1 ]] || continue
    echo "$name ${entry%/*}"
  done
}
state_path(){
  local dir="/var/lib/private/$1-pinned"
  if [[ ! -d $dir ]];then dir=/var/lib/$1-pinned;fi
  [[ ! -L $dir && -d $dir ]] || fail '状态目录无效'
  echo "$dir"
}
snapshot(){
  local svc=$1 folder=$2 target state was=no tmp
  state=$(state_path "$svc")
  target=/var/backups/komari-joan/$svc
  install -d -m 700 "$target"
  tmp=$(mktemp -d "$target/.creating.XXXXXX")
  if systemctl is-active --quiet "$svc";then was=yes;systemctl stop "$svc";fi
  if ! (set -e
    cp -a "$state" "$tmp/state" || exit 1
    cp "$units/$svc.service" "$tmp/service" || exit 1
    if [[ $svc != komari ]];then cp "$folder/agent.env" "$tmp/agent.env" || exit 1;fi
    if [[ $svc == komari ]];then test -f "$tmp/state/data/komari.db" || exit 1;fi
    touch "$tmp/complete"
  );then
    if [[ $was == yes ]];then systemctl start "$svc";fi
    fail "备份失败 $tmp"
  fi
  if [[ $was == yes ]];then systemctl start "$svc";fi
  local final="$target/$(date +%Y%m%d-%H%M%S)-${tmp##*.}"
  mv -T "$tmp" "$final"
  echo "已备份 $final"
  local old=("$target"/20*-*)
  while (( ${#old[@]} > 5 ));do
    if [[ -f ${old[0]}/complete && ${old[0]} != "${protect:-}" ]];then rm -rf -- "${old[0]}";fi
    old=("${old[@]:1}")
  done
}
restore_state(){
 local svc=$1 folder=$2 source=$3 state stage protect='' active=no
 state=$(state_path "$svc")
 if [[ $mode == restore ]];then
   [[ $source =~ ^[0-9]{8}-[0-9]{6}-[A-Za-z0-9]+$ ]] || fail '请填写备份目录名'
   source=/var/backups/komari-joan/$svc/$source
   [[ -f $source/complete && -d $source/state ]] || fail '未找到完整备份'
   protect=$source
 else
   [[ $svc == komari && -f $source/komari.db && ! -L $source/komari.db ]] || fail '仅接受原版 1.2.5 的 SQLite data 目录'
 fi
 echo "将替换 $svc 状态，自动备份当前数据。输入 RESTORE 继续"
 read -r confirm; [[ $confirm == RESTORE ]] || return 0
 snapshot "$svc" "$folder"
 stage=$(mktemp -d "$(dirname "$state")/.restore.XXXXXX")
 if [[ $mode == restore ]];then
   cp -a "$source/state" "$stage/new"
 else
   mkdir "$stage/new"
   cp -a "$source" "$stage/new/data"
 fi
 if [[ -n $(find "$stage/new" ! -type f ! -type d -print -quit) ]];then fail "备份包含链接或特殊文件，已停止";fi
 if [[ $svc == komari ]];then
   [[ ! -e $stage/new/data/backup.zip ]] || fail "请先处理原目录中的 backup.zip"
   dependencies python3
   python3 - "$stage/new/data/komari.db" <<'PY'
import pathlib,sqlite3,sys
path=pathlib.Path(sys.argv[1])
if not path.is_file(): raise SystemExit("缺少数据库")
db=sqlite3.connect(path.as_uri()+"?mode=ro",uri=True)
if db.execute("pragma quick_check").fetchone()!=("ok",) or not db.execute("select name from sqlite_master where type='table' and name='clients'").fetchone(): raise SystemExit("数据库检查失败")
PY
 fi
 systemctl stop "$svc"
 chown -R --reference="$state" "$stage/new"
 mv "$state" "$stage/old"
 if ! mv "$stage/new" "$state";then mv "$stage/old" "$state";systemctl start "$svc";fail '恢复失败';fi
 if [[ $svc != komari ]];then
   cp "$folder/agent.env" "$stage/old.env"
   install -m600 "$source/agent.env" "$folder/agent.env"
 fi
 if systemctl start "$svc" && sleep 5 && systemctl is-active --quiet "$svc";then
   echo "已恢复，服务运行中。请检查面板。"
   rm -rf -- "$stage"
 else
   systemctl stop "$svc" || true
   mv "$state" "$stage/failed"
   mv "$stage/old" "$state"
   if [[ -f $stage/old.env ]];then install -m600 "$stage/old.env" "$folder/agent.env";fi
   systemctl start "$svc"
   fail "恢复后启动失败，已回退。待检查目录 $stage"
 fi
}
operate(){
  local target=${1:-} input=${2:-} svc folder confirmation dir
  (( EUID == 0 )) || fail '需要 root'
  if [[ $mode == repair && -n $target && $target =~ ^[A-Za-z0-9][A-Za-z0-9_-]{0,62}$ && -f /var/backups/komari-joan/$target/retired/unit ]];then
    local kept=/var/backups/komari-joan/$target/retired
    [[ ! -e $units/$target.service && ! -L $units/$target.service ]] || fail '服务已经存在'
    read -r folder < "$kept/path"
    [[ ! -e $folder/$target && ! -L $folder/$target ]] || fail '已有程序'
    install -m755 "$kept/binary" "$folder/$target"
    install -m644 "$kept/unit" "$units/$target.service"
    sha256sum "$folder/$target"|cut -d' ' -f1 > "$folder/.$target.installed"
    systemctl daemon-reload;systemctl enable --now "$target"
    rm -rf "$kept"
    echo "已恢复 $target";return
  fi
  mapfile -t services < <(discover)
  (( ${#services[@]} )) || fail '未发现本脚本安装的 systemd 服务'
  printf '%s\n' "${services[@]}"
  if [[ -z $target ]];then read -rp '输入服务名，或 all 批量操作：' target;fi
  if [[ $target == all && $mode != @(uninstall|backup|status|restart|maintain) ]];then fail '请指定单个服务';fi
  local matched=no
  for item in "${services[@]}";do
    read -r svc folder <<<"$item"
    [[ $target == all || $target == "$svc" ]] || continue
    matched=yes
    case $mode in
     status) systemctl status --no-pager -n 0 "$svc" || true ;;
     restart) systemctl restart "$svc" ;;
     logs) journalctl --no-pager -u "$svc" -n 60 ;;
     backup) snapshot "$svc" "$folder" ;;
     restore|migrate)
       if [[ -z $input ]];then ls "/var/backups/komari-joan/$svc" 2>/dev/null || true; read -rp '备份名或已停机的原版 data 目录绝对路径：' input;fi
       restore_state "$svc" "$folder" "$input" ;;
     reset-password)
       [[ $svc == komari ]] || fail '请选择 komari 主控'
       dir=$(state_path "$svc")
       read -rsp '新密码（至少 12 位）：' password;echo
       (( ${#password} >= 12 )) || fail '密码过短'
       snapshot "$svc" "$folder"
       systemctl stop "$svc"
       result=$(cd "$dir" && printf '%s\n' "$password" | "$folder/$svc" chpasswd 2>&1) || result=failed
       unset password
       systemctl start "$svc"
       [[ $result == *'Password changed successfully'* ]] || fail '重置失败，请先升级主控'
       echo '管理员密码已修改，原会话已注销' ;;
     maintain|repair|configure)
       if [[ $mode == repair ]];then systemctl daemon-reload;systemctl enable --now "$svc";fi
       if [[ $svc == komari ]];then bash "$0" update-panel
       else
         opts=(update-agent --install-dir "$folder" --install-service-name "$svc")
         if [[ $mode == configure ]];then
           read -rp '重置日 0-31（留空保留）：' day
           if [[ -n $day ]];then opts+=(--month-rotate "$day");fi
           read -rp '自动更新 y/n（留空保留）：' ans
           case $ans in y) opts+=(--enable-auto-update);; n) opts+=(--disable-auto-update);;esac
           read -rp '远程控制 y/n（留空保留）：' ans
           case $ans in y) opts+=(--enable-web-ssh);; n) opts+=(--disable-web-ssh);;esac
         fi
         bash "$0" "${opts[@]}"
       fi ;;
     uninstall)
       read -rp "输入 REMOVE 卸载 $svc 并保留状态，或 PURGE 删除其状态、程序和配置（保留独立备份）：" confirmation
       [[ $confirmation == REMOVE || $confirmation == PURGE ]] || continue
       dir=$(state_path "$svc")
       local retired=/var/backups/komari-joan/$svc/retired
       if [[ $confirmation == REMOVE ]];then
         install -d -m700 "$retired"
         cp "$units/$svc.service" "$retired/unit"
         cp "$folder/$svc" "$retired/binary"
         echo "$folder" > "$retired/path"
       fi
       systemctl disable --now "$svc"
       rm -f -- "$units/$svc.service" "$folder/$svc" "$folder/.$svc.installed"
       systemctl daemon-reload
       if [[ $confirmation == PURGE ]];then
         rm -rf -- "$dir"
         if [[ -L /var/lib/$svc-pinned ]];then unlink "/var/lib/$svc-pinned";fi
         if [[ $svc != komari ]];then rm -f "$folder/agent.env";fi
         rm -rf "$retired"
         rmdir "$folder" 2>/dev/null || true
       fi ;;
    esac
  done
  [[ $matched == yes ]] || fail '未找到服务'
}
docker_server(){
  command -v docker >/dev/null || fail '请先安装 Docker 和 Compose'
  docker compose version >/dev/null
  local dir=/opt/komari-joan-docker file=komari-server-docker-$arch.tar.gz
  [[ ! -e $dir && ! -L $dir ]] || fail "已有目录 $dir，请先备份并检查"
  download "$file"
  (cd "$work";awk -v file="$file" '$2==file' SHA256SUMS | sha256sum -c -)
  docker load -i "$work/$file"
  mkdir -m700 "$dir";mkdir -m700 "$dir/data";chown 65532:65532 "$dir/data"
  password=$(od -An -N18 -tx1 /dev/urandom|tr -d ' \n')
  cat >"$dir/compose.yaml" <<YML
services:
  komari:
    image: joan-bbs/komari:1.2.5-r7
    pull_policy: never
    restart: unless-stopped
    ports: ["$bind:$port:25774"]
    volumes: ["./data:/app/data"]
    cap_drop: [ALL]
    security_opt: ["no-new-privileges:true"]
YML
  printf 'services:\n  komari:\n    environment:\n      ADMIN_USERNAME: admin\n      ADMIN_PASSWORD: "%s"\n' "$password" > "$dir/init.yaml"
  cd "$dir"
  docker compose -f compose.yaml -f init.yaml up -d
  for n in {1..60};do
    if curl -q -fsS --max-time 2 "http://127.0.0.1:$port/api/version" >/dev/null 2>&1;then
      echo "用户名 admin 初始密码 $password"
      docker compose -f compose.yaml up -d --force-recreate
      rm -f init.yaml
      echo "Compose 目录 $dir";return
    fi
    sleep 1
  done
  fail "服务未就绪，请检查 $dir，初始凭据保留在 init.yaml"
}
openrc_install(){
  local svc=$1 args=$2 user=kj-$1 dir=/var/lib/$1-pinned
  [[ ! -e /etc/init.d/$svc && ! -e $dir && ! -e $base/$svc ]] || fail '已有安装'
  [[ $updates_off == true ]] || fail 'OpenRC 暂时只支持手动更新'
  if id "$user" >/dev/null 2>&1;then fail "用户已存在 $user";fi
  adduser -S -D -H -s /sbin/nologin "$user"
  install -d -m700 -o "$user" "$dir"
  install -m755 "$work/$svc-linux-$arch" "$base/$svc"
  cat > "$work/openrc" <<RC
#!/sbin/openrc-run
command="$base/$svc"
command_args="$args"
command_user="$user"
directory="$dir"
command_background=true
pidfile="/run/$svc.pid"
output_log="/var/log/$svc.log"
error_log="/var/log/$svc.log"
export TZ=Asia/Shanghai KOMARI_TZ=${zone:-Asia/Shanghai}
depend(){ need net; }
RC
  if [[ $svc == komari ]];then
    echo '[ ! -r /opt/komari-pinned/initial.env ] || { set -a; . /opt/komari-pinned/initial.env; set +a; }' >> "$work/openrc"
  else
    # Only emit validated names and quote the values. Do not source arbitrary environment files.
    while IFS='=' read -r key val;do
      [[ $key =~ ^AGENT_[A-Z_]+$ && $val != *"'"* ]] || fail '无效节点参数'
      printf "export %s='%s'\n" "$key" "$val"
    done < "$base/agent.env" > "$base/openrc.env"
    echo ". $base/openrc.env" >> "$work/openrc"
  fi
  install -m755 "$work/openrc" "/etc/init.d/$svc"
  rc-update add "$svc" default
  rc-service "$svc" start
}
usage() {
  cat <<'HELP'
bash install.sh [manage|docker-server|both|server|agent|upgrade|update-agent|update-panel|verify] [选项]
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
if [[ $mode == menu || $mode == manage ]];then
  printf '%s\n' '1 主控和节点    2 仅主控    3 仅节点    4 校验' '5 升级    6 状态    7 重启    8 日志    9 修改节点设置' '10 备份   11 恢复   12 重置管理员密码   13 卸载' '14 Docker 主控    15 迁移原版 SQLite    16 修复    0 退出'
  read -rp '请选择：' choice
  case $choice in
    1) mode=both;; 2) mode=server;; 3) mode=agent;; 4) mode=verify;; 5) mode=maintain;; 6) mode=status;; 7) mode=restart;; 8) mode=logs;; 9) mode=configure;; 10) mode=backup;; 11) mode=restore;; 12) mode=reset-password;; 13) mode=uninstall;; 14) mode=docker-server;; 15) mode=migrate;; 16) mode=repair;; 0) exit 0;; *) fail '无效选择';;
  esac
fi
case $mode in status|restart|logs|backup|restore|migrate|reset-password|uninstall|maintain|configure|repair)
  operate "$@";exit 0;;
esac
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
    -t|--token|--ticket|--auto-discovery|-i|--interval|--include-nics|--exclude-nics|--include-mountpoint|--install-ghproxy)
      [[ $mode == agent && $# -ge 2 && -n $2 ]] || fail "$1 需要 agent 模式和非空参数"
      case "$1" in
        -t|--token) token=$2 ;;
        --ticket) ticket=$2 ;;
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
case "$mode" in docker-server|both|agent|server|upgrade|update-agent|update-panel|verify) ;; *) usage; exit 2 ;; esac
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
init=systemd
if [[ $mode != verify && $mode != docker-server ]];then
  dependencies flock curl
  if [[ ! -d /run/systemd/system && -x /sbin/openrc-run ]];then
    init=openrc
    [[ $mode == both || $mode == agent || $mode == server ]] || fail 'OpenRC 支持首次安装'
  fi
fi
if [[ $mode == docker-server ]];then (( EUID == 0 )) || fail '需要 root';dependencies curl;fi
if [[ $mode != verify && $mode != docker-server ]]; then
  (( EUID == 0 )) || fail '请使用 root 运行安装命令'
  [[ $init == openrc || -d /run/systemd/system ]] || fail '需要 systemd 或 OpenRC' 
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
  if [[ $mode == agent && $base != /opt/komari-pinned && -e $base && ! -f $base/$node ]]; then fail '自定义安装目录必须是新目录'; fi
  if [[ $init == systemd && -t 0 && ( $mode == agent || $mode == server || $mode == both ) ]] && [[ ( -e $base/$node && $mode != server ) || ( -e $base/$panel && $mode != agent ) ]];then
    echo '检测到已安装的服务，1 升级 2 修复 3 改配置 0 取消'
    read -r choice
    case $choice in 1) action=maintain;; 2) action=repair;; 3) action=configure;; *) exit 0;;esac
    exec 9>&-
    exec bash "$0" "$action"
  fi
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
  if [[ -n $ticket ]];then
    [[ -z $token && -z $discovery && $ticket =~ ^[0-9a-f]{48}$ && $endpoint == https://* && ${#tls[@]} == 0 ]] || fail '一次性部署必须使用可信 HTTPS 地址并只传 ticket'
  elif [[ -z $discovery ]]; then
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
if [[ $mode == docker-server ]];then docker_server;exit 0;fi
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
    if [[ $init == openrc ]];then openrc_install "$svc" "$args";return;fi
    install -m 0755 "$work/$svc-linux-$arch" "$base/$svc"
    sha256sum "$base/$svc" | cut -d' ' -f1 > "$base/.$svc.installed"
  fi
  local binary=$base/$svc before=''
  if [[ $svc == "$node" && $updates_off == false ]]; then
    binary=/var/lib/$svc-pinned/agent-run-r7
    before="# Managed agent: $base/$svc
ExecStartPre=/bin/sh -c 'test -x $binary || install -m 700 $base/$svc $binary'"
  fi
  cat > "$work/$svc.service" <<UNIT
[Unit]
Description=$svc (Joan-bbs R7)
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
    if cmp -s "$base/$svc" "$work/$svc-linux-$arch"; then echo "$svc 已是 R7"; continue; fi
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
      echo "$svc 已更新到 R7"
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
  for svc in "${targets[@]}";do snapshot "$svc" "$base";done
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
if [[ -n $ticket ]];then
  printf 'X-Install-Ticket: %s\n' "$ticket" > "$work/header"
  unset ticket
  curl -q -fsS --proto '=https' --max-time 15 -H "@$work/header" -X POST "$endpoint/api/clients/redeem" > "$work/register" || fail '部署码已使用、过期或面板不可达，请重新生成'
  token=$(sed -nE 's/.*"token":"([a-zA-Z0-9._~-]+)".*/\1/p' "$work/register")
  [[ $token =~ ^[a-zA-Z0-9._~-]+$ ]] || fail '无效的节点凭证'
elif [[ -n $discovery ]]; then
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
    if api "$endpoint/api/version" 2>/dev/null | grep -Fq '"version":"1.2.5"' && { [[ $init == openrc ]] || systemctl is-active --quiet "$panel"; }; then ready=yes; break; fi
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
  if [[ $init == openrc ]];then rc-service "$node" status;else systemctl is-active --quiet "$node" || fail "请检查 journalctl -u $node";verify_link;fi
  echo "Agent 1.2.13 服务已启动，流量重置日 $rotate。请在面板确认节点在线。"
fi
