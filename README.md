# EasyTier macOS 原生客户端

这是一个面向 macOS 的 SwiftUI 原生客户端，提供侧边栏导航、集中式配置、全局运行开关、单网络启停、诊断信息和菜单栏入口。

## 当前能力

- 原生 `NavigationSplitView`：概览、网络、诊断、日志、设置。
- 全局 EasyTier 核心启动/停止开关，以及每个网络实例的独立开关。
- 网络配置表单：网络身份、虚拟地址、监听、初始节点、路由、代理、STUN、安全和性能选项。
- 网络加号菜单支持新建网络和从本地 TOML 导入；导入后转换为可编辑表单。
- 表单保存时自动生成 TOML，并调用官方 FFI 校验，不向用户暴露原始 TOML 编辑器。
- 网络配置保存到 `~/Library/Application Support/EasyTier/networks.json`。
- 动态加载上游 `easytier-ffi`；找不到 FFI 时回退到 Demo 核心。
- `scripts/sync-upstream.sh`、`scripts/build-easytier-ffi.sh` 和 `package-app.sh` 支持跟随上游更新、构建和打包。

## 环境要求

- macOS 14 或更高版本。
- Apple Silicon arm64 构建环境（当前打包脚本默认生成 arm64 App）。
- Swift 6 工具链。
- 编译官方 FFI 需要 Rust 工具链、`protoc` 和网络依赖；可通过 `brew install protobuf` 安装 `protoc`。

## 构建、测试和打包

```bash
# 编译 Swift App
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

产物位于 `dist/EasyTier.app`。真实网络启动涉及系统网络权限和虚拟网卡，建议在测试机或虚拟机中验证；核心自测不会启动真实网络实例。

`package-app.sh` 默认使用 ad hoc 签名，适合本机运行和测试；发布时可传入 Developer ID：

```bash
EASYTIER_CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./package-app.sh
```

不要在最终运行包上使用 `EASYTIER_SKIP_CODESIGN=1`，否则 macOS 可能在 dyld 阶段以 `Code Signature Invalid` 终止程序。

## 跟随 EasyTier 上游

上游源码默认位于同级 `EasyTier/`，该目录被根仓库忽略，不会被本项目 Git 提交复制。同步并查看上游最新提交：

```bash
./scripts/sync-upstream.sh
```

Swift UI 只依赖 `EasyTierCoreClient`，Rust 类型和 FFI 细节集中在 `CoreClient.swift`。上游协议变化时优先更新该适配层，再运行核心自测和 App 打包。详细策略见 [UPSTREAM_INTEGRATION.md](UPSTREAM_INTEGRATION.md)。

## 项目结构

```text
EasyTierMac/
  Sources/EasyTierMac/     SwiftUI、状态管理、FFI 适配和持久化
  Resources/Info.plist     macOS App 元数据
  Bridge/                  上游 C ABI 参考头文件
scripts/
  sync-upstream.sh         拉取上游但不重置本地修改
  build-easytier-ffi.sh    编译官方 Rust FFI
  run-core-self-test.sh    无 XCTest 依赖的核心自测
package-app.sh             生成并嵌入 FFI 的 .app
```

## 许可证与上游关系

本客户端代码与 EasyTier 上游代码分开维护。发布时应同时遵守本项目所使用的许可证以及 EasyTier 上游的 LGPL-3.0 许可要求，并保留对应许可证和可替换核心的说明。
