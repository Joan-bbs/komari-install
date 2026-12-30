# Komari 1.2.5 + Agent 1.2.13 · Joan-bbs R7

[下载 R7](https://github.com/Joan-bbs/komari-install/releases/tag/komari-1.2.5-agent-1.2.13-r7) · [维护手册](docs/guide.md) · [关于和署名](docs/about.md)

这是固定版本的社区修改版。从对应版本的主控、网页和 Agent 源码构建。后台单节点、自动发现和安装脚本均从 Joan-bbs/komari-install 的固定 Release 下载。主控和节点不自动追踪上游更新。

## Linux 快速安装

在使用 systemd 的 Linux 上以 root 运行。支持 amd64、arm64、386。Debian / Ubuntu 缺少依赖时先执行 `apt-get update && apt-get install -y curl ca-certificates util-linux`。

**全新安装主控和本机节点**

```bash
curl -fsSL https://github.com/Joan-bbs/komari-install/releases/download/komari-1.2.5-agent-1.2.13-r7/install.sh -o /root/komari-install.sh && bash /root/komari-install.sh both
```

访问 `http://服务器IP:8083`，初始账号为 `admin`，随机密码在终端显示。请立即修改密码并限制端口访问。已有同机反代时建议在命令结尾加 `--local`，通过 HTTPS 访问。可加 `--port 18083` 改端口。

**已有本仓库早期版本安装**

先备份数据，确保服务正在运行。在主控和每台旧节点上分别执行以下命令，升级期间服务会短暂重启。

```bash
curl -fsSL https://github.com/Joan-bbs/komari-install/releases/download/komari-1.2.5-agent-1.2.13-r7/install.sh -o /root/komari-install.sh && bash /root/komari-install.sh upgrade
```

如需把旧节点改为每月 1 日重置，在升级命令末尾加 `--month-rotate 1`。仅在主控执行不会更改其他服务器上的节点。

普通升级只替换本机已识别的程序，保留原配置、监听端口和流量重置日。不会自动迁移其他脚本安装的服务、Docker 部署或独立二进制。升级后刷新后台，重新复制部署命令。

### 其他模式

将上述命令末尾的 `both` 换成需要的模式。

| 模式 | 用途 |
| --- | --- |
| `server` | 只装主控 |
| `agent` | 只装节点，按提示输入面板地址与 Token |
| `update-panel` / `update-agent` | 只升级主控 / 节点 |
| `verify` | 下载并校验本架构的两个程序，不安装 |

新节点默认每月 1 日重置流量，可设置 1 至 31 日，取消勾选或指定 `--month-rotate 0` 可关闭。R7 默认禁用自动更新和远程控制，管理员可以在部署前修改。支持从后台复制 Linux、Windows、macOS 和 Docker 节点部署命令，详见[平台说明](docs/guide.md)。

### 离线安装

从 Release 下载对应架构的压缩包及 SHA256SUMS，核对校验值后解压。以 amd64 为例，系统需预装 curl 和 systemd 等依赖。

```bash
name=komari-1.2.5-agent-1.2.13-r7-linux-amd64
grep -F "  $name.tar.gz" SHA256SUMS | sha256sum -c - &&
tar -xzf "$name.tar.gz" && cd "$name" &&
bash install.sh both --offline ./bin
```

## 外部连接

节点通过配置的主控查询公网地址，国家归属在主控本地查询，MJPEG 中文字体已内嵌。安装时需要访问 GitHub，编译时还需上游源码、依赖和数据文件。启用外部通知、第三方登录、远程导入、自定义主题或网络探测时仍会访问相应目标。

[IP Geolocation by DB-IP](https://db-ip.com) · [数据声明](licenses/DB-IP-NOTICE) · [字体许可](licenses/NotoSansSC-OFL.txt) · [上游许可及声明](licenses/)

## 管理、备份及迁移

使用 root 下载引导脚本。缺少 curl 时也可用 wget 下载。

```sh
wget -O /root/komari-setup.sh https://raw.githubusercontent.com/Joan-bbs/komari-install/main/bootstrap.sh && sh /root/komari-setup.sh manage
```

- 引导器按需安装依赖。Linux systemd 菜单可查看状态、日志，修改节点参数，备份、恢复、更新和卸载。检测到多个节点时选择服务名。
- 直接执行 `bash install.sh backup komari` 可停服备份，保留最近 5 份，位置为 /var/backups/komari-joan。恢复时输入备份目录名并确认，恢复数据和节点环境配置，保留当前程序和服务定义。
- 使用 `bash install.sh migrate komari /home/docker/komari` 将已停机的 1.2.5 SQLite 数据目录复制到已安装的独立 systemd 主控。原数据库、主题目录必须完整，原服务需自行停止。迁移前另存一份异机备份。MySQL 不适用。
- `bash install.sh docker-server --port 8083` 用本仓库的 Docker 镜像安装主控。先安装 Docker 与 Compose 插件。工作目录 /opt/komari-joan-docker，数据挂载在 data。使用 docker compose 管理。
- Alpine OpenRC 使用引导脚本的 server、agent 或 both 模式首次安装。维护请用 rc-service 和 rc-update。默认禁用自动更新。
- 删除服务时 REMOVE 保留配置和数据，PURGE 清除该服务数据。独立备份不会被删除。

## 节点管理

打开后台节点列表顶部的 **节点管理**。批量调整月重置日、间隔、网卡、挂载点和分组，或设置本月已用流量。一次性 Linux 指令要求 HTTPS。新功能需要同步升级主控和节点，详情见[使用说明](docs/guide.md)。

[更新记录](CHANGELOG.md) · [源码和签名校验清单](https://github.com/Joan-bbs/komari-install/releases/latest)
