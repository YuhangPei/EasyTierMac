# EasyTier for macOS

原生 SwiftUI macOS 客户端。

当前包含：

- `NavigationSplitView` 侧边栏。
- 概览、网络、诊断、日志和设置页面。
- 菜单栏入口。
- 全局 EasyTier 核心运行开关。
- 单个网络实例启停和基础配置编辑。
- 新建网络、从本地 TOML 导入并转换为表单配置。
- 网络身份、地址、监听、节点、路由、代理、STUN 和常用运行 flags 的分组编辑。
- `EasyTierCoreClient` 通过 Unix socket 调用系统 helper；官方 `easytier-ffi` 只在 helper 中动态加载。
- `EasyTierPrivilegedHelper` 由 launchd 按需启动，负责 TUN、路由和 EasyTier FFI；首次安装后无需每次启动请求管理员权限。
- `DemoCoreClient` 保留用于 UI 自测和预览，不作为真实网络运行路径。

## 本地运行

```bash
swift run --package-path EasyTierMac
```

或使用脚本：

```bash
./run-menubar.sh
```

生成可由 Finder 打开的 `.app`：

```bash
./package-app.sh
```

## 核心接入

SwiftUI 通过协议依赖核心，真实接入点是：

```text
EasyTierMac/Sources/EasyTierMac/CoreClient.swift
```

上游已有 `EasyTier/easytier-contrib/easytier-ffi`，提供 TOML 校验、网络实例启停、运行信息收集和 JSON RPC 调用。`CoreClient.swift` 会从 App 的 `Contents/Frameworks`、`EASYTIER_FFI_PATH` 或本地上游构建目录动态寻找它；对应的 C ABI 头文件参考位于：

```text
EasyTierMac/Bridge/easytier_ffi.h
```

上游同步、FFI 构建、测试和打包说明见仓库根目录的 `README.md` 与 `UPSTREAM_INTEGRATION.md`。
Network Extension 生命周期和签名要求见 `docs/network-extension.md`。
