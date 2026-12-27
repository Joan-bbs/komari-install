# 部署及维护

[安装入口](../README.md) · [R3 下载](https://github.com/Joan-bbs/komari-install/releases/tag/komari-1.2.5-agent-1.2.13-r3) · [开源项目与数据](about.md)

## 已有服务器

主控先升级，再逐台更新节点。仅本仓库 R1 / R2 的 Linux systemd 服务可以使用 `upgrade`。其他部署请先在独立环境备份和验证迁移。不要用首次安装覆盖已有数据库。

- 主控程序和节点程序位于 `/opt/komari-pinned/`。服务名分别为 `komari` 和 `komari-agent`。
- 主控状态在 `/var/lib/komari-pinned/`，节点状态在 `/var/lib/komari-agent-pinned/`。systemd 可能将这些路径链接至 private 目录。先用主控的备份功能导出一份备份。做文件级备份时，请先停服，复制真实目录、配置和服务文件，再恢复服务。
- 升级会核对旧程序和新文件校验值，保留旧程序的副本。服务启动或面板健康检查失败时会尝试恢复旧程序。程序备份不含数据库。升级后用 `systemctl status komari komari-agent` 查看本机已装的服务，再到后台确认节点在线。单独排查时用 `journalctl -u komari-agent -n 50`，分享日志前隐藏凭据。
- 版本号保持 1.2.5 和 1.2.13。刷新后台，“关于”页面应显示 Joan-bbs R3，部署命令应包含 `Joan-bbs/komari-install/releases/download/komari-1.2.5-agent-1.2.13-r3`。

<a id="discovery"></a>

## 新节点和自动发现

在后台为新节点生成部署命令，确认地址为该节点可访问的面板根地址。单个节点使用专属 Token。批量部署可启用自动发现并设置强随机密钥，部署结束后关闭或轮换密钥。复制的命令包含凭据，避免分享截图、终端历史或日志。Linux 可用 `bash install.sh agent` 交互输入 Token。

| 平台 | 执行要求 | 服务或存储 |
| --- | --- | --- |
| Linux | root、systemd、Bash、curl | /opt/komari-pinned/agent.env |
| Windows | 管理员 PowerShell，执行策略允许已审查的脚本 | 计划任务 Komari-Joan-Agent，配置保存在 Program Files 下的 KomariJoan |
| macOS | Intel 或 Apple 芯片，sudo、curl | launchd 服务 io.github.joan-bbs.komari-agent |
| Docker | 已安装 Docker，使用具有相应权限的 Bash 终端 | 容器 komari-agent，状态位于运行安装命令用户的 ~/.komari-joan |

Docker 安装的是节点。安装器下载对应架构的镜像归档，校验后通过 docker load 导入。容器使用独立网络，不能把 127.0.0.1 当作宿主机，监控范围受容器隔离限制。需要完整宿主机指标时建议使用 Linux systemd 版本。

<a id="proxy"></a>

## 反向代理和 IP

同机反代可让主控使用 `--local`，将 HTTPS 域名反代至 `http://127.0.0.1:8083`，转发 WebSocket。由可信反代重新设置真实客户端 IP 头并限制源站直接访问。不要缓存 `/api/clients/ip`，此接口仅返回请求来源地址，不用于鉴权。

节点通过面板分别查询 IPv4 和 IPv6。没有合适结果时尝试本机公网网卡。仅内网、NAT、代理和单栈环境下可能缺失或显示代理地址。可在 Linux 节点的 agent.env 中逐行设置 `AGENT_CUSTOM_IPV4` 和 `AGENT_CUSTOM_IPV6`，格式为变量名等号地址，然后执行 `systemctl restart komari-agent`。保留原凭据和 600 权限。

国家查询使用随主控内嵌的 DB-IP Lite 2026-12，数据随构建更新，可在后台关闭。旧版在线提供商设置会改用本地库。未启用或原先选择空提供商时，请在后台启用并选择本地库。

<a id="themes"></a>

## 主题

默认主题已随主控打包。自行导入主题前，检查其脚本、字体、外链和数据来源，保留原有署名。外部主题和自定义代码可产生额外网络请求。

<a id="notifications"></a>

## 通知和外部服务

仅在需要时配置通知渠道，优先使用自己控制的 HTTPS Webhook。用测试消息确认格式和收件人，不要在模板中放入账号、密钥或节点 Token。升级保留原通知和第三方登录配置。希望限制外联时还应检查探测任务、DNS、远程导入及自定义脚本。

<a id="uninstall"></a>

## 停用与卸载

先在后台撤销对应 Token，保留所需历史数据和配置。停用主控前务必备份数据库。

- Linux 节点使用 `systemctl disable --now komari-agent`。仅卸载节点时移除 /etc/systemd/system/komari-agent.service 和对应的节点程序，再执行 `systemctl daemon-reload`。主控服务名是 komari。两者共用程序目录，请勿整目录删除。
- Docker 可执行 `docker rm -f komari-agent`。另行确认是否保留状态目录。
- macOS 可执行 `sudo launchctl bootout system /Library/LaunchDaemons/io.github.joan-bbs.komari-agent.plist` 后移除该 plist。程序与状态在 /Library/Application Support/KomariJoan。
- Windows 在任务计划程序中停止并删除 Komari-Joan-Agent，确认备份后清理 KomariJoan 目录。

## 源码构建

[构建脚本](../build/sources.sh) 固定了上游源码提交。主控为 e446bee9，前端为 55a8e9b6，节点为 05cc23b9。[修改脚本](../build/prepare.py) 在构建时应用本仓库改动。上游依赖、DB-IP 和字体在构建阶段获取，发行包保留[许可文件](../licenses/)。

按 [source.yml](../.github/workflows/source.yml) 在干净的构建环境中先执行 `bash build/sources.sh web`，将 theme.tar.gz 传给每个 Linux 构建任务。每组系统与架构独立执行 `bash build/compile.sh linux amd64` 等对应命令。合并各任务的 out 目录后运行 `bash package.sh out`。仓库根目录 SHA256SUMS 记录本次构建的 14 个文件，Release 中同名清单还包括安装器和离线包。

[发布流程](../.github/workflows/package.yml) 对照构建记录和校验值，在临时环境测试升级、上报和自动发现。发布新版本时应使用新标签，更新安装器、部署模板和工作流中的版本及构建记录，并重新核验构建产物。构建任务的临时文件会过期，已发布的安装器直接使用 Release。
