# Komari 1.2.5 + Agent 1.2.13 · Joan-bbs R5

[下载 R5](https://github.com/Joan-bbs/komari-install/releases/tag/komari-1.2.5-agent-1.2.13-r5) · [维护手册](docs/guide.md) · [关于和署名](docs/about.md)

这是固定版本的社区修改版。从对应版本的主控、网页和 Agent 源码构建。后台单节点、自动发现和安装脚本均从 Joan-bbs/komari-install 的固定 Release 下载。主控和节点不自动追踪上游更新。

## Linux 快速安装

在使用 systemd 的 Linux 上以 root 运行。支持 amd64、arm64、386。Debian / Ubuntu 缺少依赖时先执行 `apt-get update && apt-get install -y curl ca-certificates util-linux`。

**全新安装主控和本机节点**

```bash
curl -fsSL https://github.com/Joan-bbs/komari-install/releases/download/komari-1.2.5-agent-1.2.13-r5/install.sh -o /root/komari-install.sh && bash /root/komari-install.sh both
```

访问 `http://服务器IP:8083`，初始账号为 `admin`，随机密码在终端显示。请立即修改密码并限制端口访问。已有同机反代时建议在命令结尾加 `--local`，通过 HTTPS 访问。可加 `--port 18083` 改端口。

**已有本仓库 R1 / R2 / R3 安装**

先备份数据，确保服务正在运行。在主控和每台旧节点上分别执行以下命令，升级期间服务会短暂重启。

```bash
curl -fsSL https://github.com/Joan-bbs/komari-install/releases/download/komari-1.2.5-agent-1.2.13-r5/install.sh -o /root/komari-install.sh && bash /root/komari-install.sh upgrade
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

新节点默认每月 1 日重置流量，可设置 1 至 31 日，取消勾选或指定 `--month-rotate 0` 可关闭。R5 默认禁用自动更新和远程控制，管理员可以在部署前修改。支持从后台复制 Linux、Windows、macOS 和 Docker 节点部署命令，详见[平台说明](docs/guide.md)。

### 离线安装

从 Release 下载对应架构的压缩包及 SHA256SUMS，核对校验值后解压。以 amd64 为例，系统需预装 curl 和 systemd 等依赖。

```bash
name=komari-1.2.5-agent-1.2.13-r5-linux-amd64
grep -F "  $name.tar.gz" SHA256SUMS | sha256sum -c - &&
tar -xzf "$name.tar.gz" && cd "$name" &&
bash install.sh both --offline ./bin
```

## 外部连接

节点通过配置的主控查询公网地址，国家归属在主控本地查询，MJPEG 中文字体已内嵌。安装时需要访问 GitHub，编译时还需上游源码、依赖和数据文件。启用外部通知、第三方登录、远程导入、自定义主题或网络探测时仍会访问相应目标。

[IP Geolocation by DB-IP](https://db-ip.com) · [数据声明](licenses/DB-IP-NOTICE) · [字体许可](licenses/NotoSansSC-OFL.txt) · [上游许可及声明](licenses/)
