# EasyTierMac

独立的 EasyTier 原生 macOS 客户端。EasyTierMac 与 EasyTier 项目及其维护者没有隶属、赞助或背书关系。

这是一个面向 macOS 的 SwiftUI 原生客户端，提供侧边栏导航、集中式配置、全局运行开关、单网络启停、诊断信息和菜单栏入口。

## 当前能力

- 原生 `NavigationSplitView`：概览、网络、诊断、日志、设置。
- 全局 EasyTier 核心启动/停止开关，以及每个网络实例的独立开关。
- 网络配置表单：网络身份、虚拟地址、监听、初始节点、路由、代理、STUN、安全和性能选项。
- 网络加号菜单支持新建网络和从本地 TOML 导入；导入后转换为可编辑表单。
- 表单保存时自动生成 TOML，并调用官方 FFI 校验，不向用户暴露原始 TOML 编辑器。
- 网络配置统一保存到 `~/.easytiermac/`：`networks.json`、`configs/*.toml` 和日志目录。
- 主 App 与 `EasyTierPrivilegedHelper` 分离运行，主 App 保持普通用户权限，不会因授权而重启或产生重复菜单栏实例。
- helper 由 launchd Unix socket 按需启动，负责创建 TUN、配置路由并运行 EasyTier FFI；收到停止核心命令后 helper 退出，普通状态查询不会误触发退出。
- 设置页支持检测、安装/修复和卸载系统 helper；卸载只移除系统组件，不删除 `~/.easytiermac` 网络配置。
- 网络支持官方 SOCKS5 服务端配置；可显示并复制监听地址端口。在启用“无 TUN 模式”后，其他程序可通过 `socks5://地址:端口` 访问虚拟局域网，不需要创建虚拟网卡。
- helper 动态加载上游 `easytier-ffi`；Demo 核心仅用于 UI 开发和核心自测。
- `scripts/sync-upstream.sh`、`scripts/build-easytier-ffi.sh` 和 `package-app.sh` 支持跟随上游更新、构建和打包。

## 环境要求

- macOS 14 或更高版本。
- Apple Silicon arm64 构建环境（当前打包脚本默认生成 arm64 App）。
- Swift 6 工具链。
- 编译官方 FFI 需要 Rust 工具链、`protoc` 和网络依赖；可通过 `brew install protobuf` 安装 `protoc`。

## 构建、测试和打包

```bash
# 编译 Swift App（若 SwiftPM 缓存环境可用）
CLANG_MODULE_CACHE_PATH=/tmp/easytier-swift-clang-cache \
SWIFT_MODULECACHE_PATH=/tmp/easytier-swift-clang-cache \
swift build --package-path EasyTierMac --scratch-path /tmp/easytier-swiftpm-cache

# 核心自测：TOML 生成、Demo 生命周期和 FFI 加载/配置解析（若 FFI 存在）
./scripts/run-core-self-test.sh

# 构建官方 FFI（需要 protoc）
./scripts/build-easytier-ffi.sh

# 生成可由 Finder 打开的 EasyTier.app；若已有 FFI 会自动嵌入
./package-app.sh

# 同时构建 FFI 并打包
EASYTIER_BUILD_FFI=1 ./package-app.sh
```

产物位于 `dist/EasyTier.app`，包含 `Contents/Library/PrivilegedHelperTools/EasyTierPrivilegedHelper`。首次安装系统组件需要一次管理员授权；之后由 launchd 按需启动，不需要每次启动 App 输入密码。无开发者签名时适合本机使用，不建议直接分发给陌生用户。

如果此前安装过旧版本 helper，请使用新包重新点击一次“安装并允许系统网络组件”。App 会实际探测 helper 是否响应；文件存在但服务失效时仍会显示修复窗口，不会再卡在“已安装”状态。

`package-app.sh` 默认使用 ad hoc 签名，适合本机运行和 helper 安装测试。正式分发仍建议使用 Developer ID 签名：

```bash
EASYTIER_CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./package-app.sh
```

不要在最终运行包上使用 `EASYTIER_SKIP_CODESIGN=1`，否则 macOS 可能在 dyld 阶段以 `Code Signature Invalid` 终止程序。

## 跟随 EasyTier 上游

上游源码默认位于同级 `EasyTier/`，该目录被根仓库忽略，不会被本项目 Git 提交复制。同步并查看上游最新提交：

```bash
./scripts/sync-upstream.sh
```

当前发布包使用的上游 commit 记录在 [`UPSTREAM_COMMIT`](UPSTREAM_COMMIT)；该文件同时提供可核对的上游源码地址。需要完整复现构建或替换 LGPL 核心时，请从该 commit 获取 EasyTier 源码并重新构建 FFI。

Swift UI 只依赖 `EasyTierCoreClient`，Rust 类型和 FFI 细节集中在 `CoreClient.swift`。上游协议变化时优先更新该适配层，再运行核心自测和 App 打包。详细策略见 [UPSTREAM_INTEGRATION.md](UPSTREAM_INTEGRATION.md)。

## 项目结构

```text
EasyTierMac/
  Sources/EasyTierMac/     SwiftUI、状态管理、FFI 适配和持久化
  Sources/EasyTierPrivilegedHelper/  root helper 与 Unix socket 服务
  Resources/               App 元数据和图标
  Bridge/                  上游 C ABI 参考头文件
scripts/
  sync-upstream.sh         拉取上游但不重置本地修改
  build-easytier-ffi.sh    编译官方 Rust FFI
  run-core-self-test.sh    无 XCTest 依赖的核心自测
package-app.sh             生成 .app、helper、图标、双路径 FFI 并签名
docs/                      架构和系统 helper 说明
```

## 许可证与上游关系

本仓库原创的 Swift 应用、脚本和文档使用 Apache-2.0；EasyTierMac 自有品牌资源也按 Apache-2.0 提供。上游 EasyTier FFI/Rust 核心保持 LGPL-3.0，EasyTier 名称和标识不随本项目授权。请阅读 [NOTICE](NOTICE) 和 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)，发布二进制时必须保留 LGPL 许可证、对应上游 commit/源码获取方式和可替换共享库说明。
