# 部署及维护

[安装入口](../README.md) · [R7 下载](https://github.com/Joan-bbs/komari-install/releases/tag/komari-1.2.5-agent-1.2.13-r7) · [开源项目与数据](about.md)

## 已有服务器

主控先升级，再逐台更新节点。仅本仓库 R1 / R2 / R3 的 Linux systemd 服务可以使用 `upgrade`。其他部署请先在独立环境备份和验证迁移。不要用首次安装覆盖已有数据库。

- 主控程序和节点程序位于 `/opt/komari-pinned/`。服务名分别为 `komari` 和 `komari-agent`。
- 主控状态在 `/var/lib/komari-pinned/`，节点状态在 `/var/lib/komari-agent-pinned/`。systemd 可能将这些路径链接至 private 目录。先用主控的备份功能导出一份备份。做文件级备份时，请先停服，复制真实目录、配置和服务文件，再恢复服务。
- 升级会核对旧程序和新文件校验值，保留旧程序的副本。服务启动或面板健康检查失败时会尝试恢复旧程序。程序备份不含数据库。升级后用 `systemctl status komari komari-agent` 查看本机已装的服务，再到后台确认节点在线。单独排查时用 `journalctl -u komari-agent -n 50`，分享日志前隐藏凭据。
- 版本号保持 1.2.5 和 1.2.13。刷新后台，“关于”页面应显示 Joan-bbs R7，部署命令应包含 `Joan-bbs/komari-install/releases/download/komari-1.2.5-agent-1.2.13-r7`。

<a id="discovery"></a>

## 新节点和自动发现

R7 恢复了部署页的六项设置。复制命令前请确认权限，部署后更改复选框不会修改已安装的节点。

| 设置 | 默认值及说明 |
| --- | --- |
| 网络统计月重置日 | 已勾选，默认每月 1 日零点，以节点进程的时区为准。新节点统一使用 Asia/Shanghai，可通过 KOMARI_TZ 覆盖，Linux 安装支持 --timezone。取消勾选传 0。升级时可指定 `--month-rotate 1`，写入 agent.env 的 AGENT_MONTH_ROTATE 优先于旧服务参数。 |
| 禁用远程控制 | 默认勾选。取消会允许面板使用 Agent 身份执行远程命令和 Web SSH。仅在信任面板时使用，注意 Windows 任务和 macOS 守护进程的高权限。 |
| 禁用自动更新 | 默认勾选。取消后启动时及每 6 小时直连 GitHub 检查本仓库最新正式版，仅接受相同版本组合、更高 R 编号且有匹配 SHA-256 的节点文件。Linux 在服务私有目录运行可更新副本，Docker 重建容器后恢复镜像版本。 |
| 忽略不安全证书 | 默认不勾选。仅影响面板连接，可能导致凭据泄露，优先使用可信证书。 |
| GitHub 代理 | 使用完整 HTTPS 前缀，仅代理程序或镜像文件。脚本、校验清单和自动更新直接连接 GitHub。 |
| 安装目录 | 使用新目录，Linux 选 /opt、/srv 或 /usr/local 下的独立路径。macOS 选 /Library 下的一级子目录，Windows 使用 Program Files 下的子目录名，Docker 选已有父目录下的新状态目录。 |
| 服务名称 | 使用未占用的名称，建议英文、数字、下划线和短横线。Windows 对应任务名称，Docker 对应容器名称。 |

Linux 节点示例为 `bash install.sh agent --install-dir /opt/my-node --install-service-name my-node`。维护时使用 `bash install.sh update-agent --install-dir /opt/my-node --install-service-name my-node --month-rotate 1`。下文示例使用默认名称和路径，自定义部署请相应替换。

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

按 [source.yml](../.github/workflows/source.yml) 在干净的构建环境中先执行 `bash build/sources.sh web`，将 theme.tar.gz 传给每个 Linux 构建任务。每组系统与架构独立执行 `bash build/compile.sh linux amd64` 等对应命令。合并各任务的 out 目录后运行 `bash package.sh out`。Release 的 SHA256SUMS 记录所有发行文件。可通过 gh attestation verify SHA256SUMS --repo Joan-bbs/komari-install 验证签名。

发布流水线在同一次运行内重新构建和校验，版本由 VERSION 控制。使用 python3 build/revision.py 生成对应安装器。发布物包含修改后的 Agent、面板和网页源码。

## R7 节点管理

在后台节点列表上方展开“节点管理”，在该区域选择节点。这里的复选框与原列表独立。主控及节点都需要 R7 才能进行设置同步，旧节点仍可通过原有协议上报。Linux 节点应先更新主控，再升级节点。

- 配置支持月重置日、间隔、网卡、排除网卡、挂载点和分组。面板覆盖项保存在数据库及 Agent 工作目录的 joan-settings.json 中。通常 20 至 40 秒同步，失联时延迟。恢复本机设置会同时移除流量修正，保留分组和本机安全选项。
- 流量按 GiB（1,073,741,824 字节）设置。以节点收到调整时的累计值为基准，按后续实际用量递增。清零不删除历史图表。新周期开始或更换到不同统计周期后，原修正失效。先设置好重置日，再调整余额。面板心跳不代表 WebSocket 一定在线，完全断网时只能在恢复后得到节点保存的最近错误。
- 一次性部署适用于 Linux、可信 HTTPS、默认参数。使用当前域名，需要节点能够直达面板。部署码有效 5 分钟，同节点新码替换旧码，主控重启后失效。原跨平台部署命令保留，仍可能包含长期凭证。不要转发包含凭据的截图或日志。
- 部署偏好按浏览器保存。远程权限、证书和自动更新开关不会从缓存恢复。共享设备应清除站点数据。
- 密码登录按来源地址在 5 分钟内限制 10 次，成功后清除计数。备份后再清理指标，最少保留 7 天。数据库检查是 SQLite quick_check，清理不会主动执行 VACUUM。
- 主控默认不信任转发地址。使用反代时，在主控服务的 systemd drop-in 的 [Service] 段配置 Environment=KOMARI_TRUSTED_PROXIES=127.0.0.1,::1，按实际情况替换为可信反代 IP 或 CIDR。反代应覆盖客户端传来的地址头。重载服务配置并重启主控后生效。
- 国家库从本仓库最新正式版获取，核对 GitHub 的 SHA-256 并试读成功后切换。若发布包仍为同一月份，更新不会产生更新月份的数据。使用者应保留数据署名。
- 非默认服务用 bash install.sh maintain 选服务名升级。通过 REMOVE 保留的程序可使用 bash install.sh repair 服务名 恢复。备份路径及卸载详见 README。

## 发布方式

使用 build/series 分支，先执行 python3 build/revision.py 新编号，添加 docs/R编号.md 说明文件。提交信息以 Release R 开始时，工作流完成源码构建、测试、校验和 GitHub 构建证明后发布。普通提交只构建测试。原始项目版本和前端提交仍由 build/sources.sh 固定。构建依赖 npm、Go 模块和上游固定提交，完整修改后的三份源码另存于每个 Release 中，发布不依赖旧 Actions 临时文件。
