<p align="center">
  <img src="EasyTierMac/Resources/Branding/easytier-icon.png" alt="EasyTierMac" width="128" />
</p>

<h1 align="center">EasyTierMac</h1>

<p align="center">
  一个面向 macOS 的原生 SwiftUI EasyTier 客户端
</p>

<p align="center">
  <a href="https://github.com/YuhangPei/EasyTierMac/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/YuhangPei/EasyTierMac?style=flat-square&label=release" /></a>
  <a href="https://github.com/YuhangPei/EasyTierMac/actions/workflows/build.yml"><img alt="CI" src="https://img.shields.io/github/actions/workflow/status/YuhangPei/EasyTierMac/build.yml?style=flat-square&label=CI" /></a>
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/app-Apache--2.0-blue?style=flat-square" /></a>
  <a href="https://github.com/EasyTier/Easytier"><img alt="EasyTier core LGPL-3.0" src="https://img.shields.io/badge/core-LGPL--3.0-green?style=flat-square" /></a>
</p>

<p align="center">
  <a href="https://github.com/YuhangPei/EasyTierMac/releases">下载</a> ·
  <a href="#功能">功能</a> ·
  <a href="#安装运行">安装运行</a> ·
  <a href="#从上游更新">从上游更新</a> ·
  <a href="#许可证">许可证</a>
</p>

> EasyTierMac 是独立的第三方 macOS 客户端，与 EasyTier 项目及其维护者没有隶属、赞助或背书关系。

## 为什么做 EasyTierMac

官方 EasyTier 能力完整，但 macOS 桌面端的配置、运行控制和诊断信息仍有较大的整理空间。EasyTierMac 用 macOS 原生交互重新组织这些能力：

- 侧边栏承载概览、网络、诊断、日志和设置。
- 全局核心开关与单网络开关职责分明。
- TOML 导入后转换为表单、输入框和开关，不要求用户直接编辑原始配置。
- 网络配置、节点状态、流量和日志集中在同一个 App 中。
- 菜单栏入口支持快速查看节点、复制虚拟 IP 和控制网络。

## 功能

- **网络管理**：新建网络、从本地 TOML 导入、表单化编辑和统一保存。
- **运行控制**：全局 EasyTier 核心启停，以及每个网络的独立启停。
- **节点状态**：查看连接节点、延迟、虚拟地址和运行状态。
- **概览**：网络卡片、流量曲线、节点摘要和最近活动。
- **日志诊断**：切换日志等级，直接查看 EasyTierMac 与核心日志。
- **SOCKS5**：显示并复制 SOCKS5 地址端口；无 TUN 模式下允许其他程序通过 SOCKS5 访问虚拟局域网。
- **系统组件**：设置页检测、安装、修复和卸载按需启动的 privileged helper。
- **配置持久化**：所有网络数据统一保存在 `~/.easytiermac/`。
- **上游跟随**：通过官方 EasyTier FFI 和同步脚本跟随上游能力更新。

## 运行模式

| 模式 | 适用场景 | 权限与运行方式 |
| --- | --- | --- |
| TUN / 虚拟网卡 | 需要虚拟 IPv4、主机路由、出口节点或代理网段 | 首次安装一次系统 helper；之后由 launchd 按需启动，不要求每次输入密码 |
| 无 TUN + SOCKS5 | 仅希望让浏览器或其他程序通过代理访问虚拟局域网 | App 直接加载官方 FFI，不创建虚拟网卡，也不要求安装 helper |

## 安装运行

从 [Releases](https://github.com/YuhangPei/EasyTierMac/releases) 下载 Apple Silicon arm64 压缩包，解压后打开 `EasyTier.app`。

当前 release 使用 ad hoc 签名，适合本机测试；没有 Developer ID 签名和公证，首次打开可能需要在“系统设置 → 隐私与安全性”中允许。使用 TUN 网络时，在 EasyTierMac 的设置页点击“安装并允许系统网络组件”，完成一次管理员授权即可。

如果只使用无 TUN + SOCKS5 网络，可以直接运行，不需要安装系统 helper。SOCKS5 服务启动后，在其他程序中使用显示的 `socks5://127.0.0.1:端口` 地址。

## 构建

环境要求：macOS 14+、Apple Silicon、Swift 6、Rust 工具链和 `protoc`。编译官方 FFI 前可使用 `brew install protobuf` 安装 protobuf 编译器。

```bash
# 获取或更新同级 EasyTier 上游 checkout
./scripts/sync-upstream.sh

# 构建官方 FFI
./scripts/build-easytier-ffi.sh

# 运行核心自测
./scripts/run-core-self-test.sh

# 构建并生成 dist/EasyTier.app
./package-app.sh
```

`package-app.sh` 默认使用 ad hoc 签名。正式分发时建议使用 Developer ID：

```bash
EASYTIER_CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./package-app.sh
```

## 项目结构

```text
EasyTierMac/
  Sources/EasyTierMac/              SwiftUI、状态管理、FFI 适配和持久化
  Sources/EasyTierPrivilegedHelper/ root helper 与 Unix socket 服务
  Resources/Branding/               项目图标源文件
  Bridge/                           EasyTier FFI C ABI 参考头文件
scripts/
  sync-upstream.sh                  同步上游源码 checkout
  build-easytier-ffi.sh             构建官方 Rust FFI
  run-core-self-test.sh             核心自测
package-app.sh                      生成、签名和校验 .app
```

## 从上游更新

EasyTier Rust 核心不复制到本仓库，默认放在被 Git 忽略的同级 `EasyTier/` 目录。更新流程：

```bash
./scripts/sync-upstream.sh
./scripts/build-easytier-ffi.sh
./scripts/run-core-self-test.sh
./package-app.sh
```

发布包使用的精确上游 commit 记录在 [`UPSTREAM_COMMIT`](UPSTREAM_COMMIT)，FFI 与 Swift 适配集中在 `CoreClient.swift`。上游协议或 FFI 符号变化时，先更新适配层，再运行自测和打包。

## 截图

截图暂未提交。后续可将实际运行截图放入 `docs/screenshots/`，再在此处添加图片链接。

## 许可证

EasyTierMac 自有的 Swift 应用、脚本、文档和图标使用 [Apache License 2.0](LICENSE)。打包的 EasyTier FFI/Rust 网络核心来自 [EasyTier](https://github.com/EasyTier/Easytier)，保持 [LGPL-3.0](licenses/EasyTier-LGPL-3.0.txt)。

发布二进制时请保留 App 内 `Contents/Resources/Legal/` 中的许可证、NOTICE、第三方声明和上游 commit 信息，并为 LGPL 核心提供对应源码和可替换共享库的实际路径。详细说明见 [NOTICE](NOTICE) 和 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

EasyTier 名称和标识属于其各自权利人，本项目不授予相关商标权。
