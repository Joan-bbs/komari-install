# Komari 1.2.5 + Komari Agent 1.2.13

一键安装主控、自动注册本机节点，或单独部署任一端。从官方 Release 下载 Linux 文件，逐个校验 SHA-256。安装时仅替换主控内嵌的两处 Linux 部署命令模板，并再次校验主控。Agent 使用官方原版。支持 x86_64、ARM64 和 i386。无需 Docker、Go 或 Node.js。

## 更新已安装的主控

通过本仓库第一版安装的主控，在主控机器上以 root 执行一次以下命令。新安装无需此步骤。

```bash
curl -fsSL https://raw.githubusercontent.com/Joan-bbs/komari-install/main/install.sh -o /root/komari-install.sh && bash /root/komari-install.sh update-panel
```

脚本识别本仓库的 systemd 服务和官方 1.2.5 文件，备份旧程序后原子替换并重启主控，短暂中断面板连接。保留数据库、监听端口、登录信息和 Agent。健康检查失败会自动恢复旧程序。重复执行会检查当前版本。Docker 或其他安装路径不适用。

## 后台一键部署节点

强制刷新后台，进入节点管理，复制节点的 **Linux** 安装命令，或从自动发现中复制。把命令粘贴到被监控机器的 root 终端执行。默认使用本仓库 `main/install.sh` 安装 Agent 1.2.13。命令包含节点 Token 或自动发现密钥，请勿分享截图，注意清理终端历史记录。自动发现只在首次注册时使用密钥，服务配置只保存节点 Token。

- 面板设置里的 Agent 连接地址仍然生效。留空时使用当前访问地址。远程节点请使用可达的 HTTPS 地址。
- 支持网卡、挂载点、采集间隔、流量重置日和 GPU 等选项。固定关闭自动更新和 Web SSH。使用默认目录与服务名，请关闭自定义安装目录和服务名选项。仅使用可信下载源，建议关闭第三方代理。
- Windows、macOS 和 Docker 保留上游命令，版本不随本 Linux 安装器固定。

## 一键安装

适用于使用 systemd 的 Linux 新机器。在 root 终端执行。精简版 Debian / Ubuntu 如缺少依赖，可先运行 `apt-get update && apt-get install -y bash curl ca-certificates util-linux`。

```bash
curl -fsSL https://raw.githubusercontent.com/Joan-bbs/komari-install/main/install.sh -o /root/komari-install.sh && bash /root/komari-install.sh both
```

默认监听所有 IPv4 地址的 **8083** 端口。访问 `http://服务器IP:8083`，用户名为 `admin`，安装时打印随机密码。首次启动时官方程序也会将初始密码写入日志，请及时更改，避免对外分享原始日志。脚本不会修改防火墙。公网环境建议使用下方的 `--local` 并配置 HTTPS 反向代理和 WebSocket 转发。

主控首次启动后，脚本通过回环地址登录，创建名为 **Local** 的节点，注销临时会话并启动 Agent。本机节点走 `127.0.0.1`，无需对外开放额外端口。默认关闭 Agent 自动更新和 Web SSH / 远程命令，按上海时区每月 8 日重置 Agent 流量计数。

## 其他安装方式

在每台新机器上按需执行一次。只装主控时执行

```bash
curl -fsSL https://raw.githubusercontent.com/Joan-bbs/komari-install/main/install.sh -o /root/komari-install.sh && bash /root/komari-install.sh server
```

在面板新建节点并复制该节点的 Token，然后在被监控机器执行以下命令。按提示输入面板根地址和 Token，输入 Token 时不会回显。每台机器使用独立 Token。

```bash
curl -fsSL https://raw.githubusercontent.com/Joan-bbs/komari-install/main/install.sh -o /root/komari-install.sh && bash /root/komari-install.sh agent
```

已有脚本时可以选用以下命令。安装前选择需要的一种模式，重复运行会保护现有同名服务和数据。

| 用途 | 命令 |
| --- | --- |
| 交互菜单 | `bash install.sh` |
| 仅本机监听，改用 25774，每月 1 日清零 | `bash install.sh both --local --port 25774 --month-rotate 1` |
| 只装节点，关闭每月清零 | `bash install.sh agent --endpoint https://monitor.example.com --month-rotate 0` |
| 仅校验两个程序，不改动服务 | `bash install.sh verify` |

`--port` 支持 1024 至 65535。流量重置日支持 0 至 31，短月份建议设在 1 至 28 日。旧安装需先更新主控，再复制新的 Linux 命令。

## 离线部署

选择与服务器匹配的压缩包。以下以 amd64 为例。离线包自带两个官方程序，主控安装仍需本机 curl 访问回环接口。

```bash
tar -xzf komari-1.2.5-agent-1.2.13-linux-amd64.tar.gz
cd komari-1.2.5-agent-1.2.13-linux-amd64
bash install.sh both --offline ./bin
```

从源码目录运行 `bash package.sh` 可从官方重新下载、校验并生成三个架构的离线包及压缩包校验清单。已下载的文件可放在 `cache/`。离线包内的 `SHA256SUMS` 用于核对 `bin/`，运行 `(cd bin && sha256sum -c ../SHA256SUMS)`。

## 运行与维护

```bash
systemctl is-active komari komari-agent
systemctl restart komari
systemctl restart komari-agent
journalctl -u komari-agent -n 30 --no-pager
curl -fsS http://127.0.0.1:8083/api/version
```

节点是否已连接请以面板在线状态和 Agent 日志为准。若自动注册失败，先在面板检查 Local 是否已创建，再单独安装 Agent。主控服务和节点服务均由 systemd 设置开机启动。只安装其中一个组件时，管理对应的服务即可。

| 内容 | 路径 |
| --- | --- |
| 程序 | `/opt/komari-pinned/` |
| 主控数据 | `/var/lib/komari-pinned/data/` |
| Agent 状态 | `/var/lib/komari-agent-pinned/` |
| 节点地址和 Token | `/opt/komari-pinned/agent.env`，仅 root 可读写 |

采用 systemd DynamicUser 与 StateDirectory。备份前请先停主控并复制整个数据目录，完成后再启动。此安装器不迁移旧数据库，不会接管其他 Docker 容器。若端口已占用请改用其他端口。修改节点地址或 Token 后重启 komari-agent。

## 上游来源

- [Komari 1.2.5](https://github.com/komari-monitor/komari/releases/tag/1.2.5)
- [Komari Agent 1.2.13](https://github.com/komari-monitor/komari-agent/releases/tag/1.2.13)

使用上述 Release 的原始 Linux 文件及其 GitHub SHA-256 摘要。许可和声明见 `licenses/`。安装脚本独立维护，未重新编译上游程序。
