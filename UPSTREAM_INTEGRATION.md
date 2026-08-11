# EasyTier 上游跟随策略

## 目标

本项目不复制 EasyTier 的 Rust 网络核心。`EasyTier/` 是上游源码快照；Swift macOS 应用通过 `EasyTierCoreClient` 协议接入核心。

当前实现优先使用官方 `easytier-ffi` 的 `UpstreamCoreClient`；在没有匹配架构动态库时回退到 `DemoCoreClient`，保持 SwiftUI 层和开发预览可用。

## 推荐更新边界

```text
EasyTier upstream
  ├─ easytier / easytier-core / easytier-proto
  ├─ Rust bridge 或 easytier-core binary
  └─ Swift adapter: UpstreamCoreClient
             │
             └─ SwiftUI AppStore → Views
```

更新上游时只允许协议映射层了解以下变化：

- `api_manage.proto` 中的 NetworkConfig 字段。
- 网络实例管理 RPC。
- 运行状态、节点、路由、连接和统计数据结构。
- TOML 解析与生成入口。
- macOS 服务/权限启动方式。

SwiftUI 不应直接依赖上游 Rust 类型，也不应在 view 中拼接命令行参数。

上游已经提供 `easytier-contrib/easytier-ffi`，因此真实接入采用 C ABI，而不是重新设计一套核心协议。它目前已经覆盖：

- TOML 配置校验。
- 网络实例启动、保留、删除。
- 实例列表和运行信息收集。
- 通用 protobuf JSON RPC 调用。
- 配置服务器客户端连接状态。

Swift 适配器只需要负责 C 字符串生命周期、JSON 解码、错误读取和 `NetworkProfile` 映射。更复杂的 peer/route/stats 字段可先保留原始 JSON，避免因为上游新增字段导致客户端失效。

## 同步命令

```bash
./scripts/sync-upstream.sh
```

脚本只负责 clone/fetch 并报告上游状态，不会覆盖本地未提交修改；`EasyTier/` 被根仓库忽略，不会把 Rust 源码和构建缓存复制进本项目。更新后需要运行：

```bash
./scripts/build-easytier-ffi.sh
./scripts/run-core-self-test.sh
./package-app.sh
```

如果上游 FFI 接口或配置结构变化，先更新 `CoreClient.swift` 和 `Bridge/easytier_ffi.h`，再执行上述回归流程。

## 版本策略

- Swift App 记录当前上游 commit 和核心二进制版本。
- EasyTier 协议字段使用可选字段和安全默认值解码，新增字段不应导致旧 UI 崩溃。
- 核心版本不兼容时，App 显示迁移提示，并保留原始 TOML。
- 发布包保留 EasyTier LGPL-3.0 许可证及对应源码/替换核心路径。

可用以下命令记录当前上游版本：

```bash
./scripts/sync-upstream.sh
git -C EasyTier rev-parse HEAD
```

发布说明中应记录该 commit、FFI 架构和构建时间；不要把 `EasyTier/target` 或 Rust 构建缓存打进 macOS App 仓库。
