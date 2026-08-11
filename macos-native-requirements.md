# EasyTier 原生 macOS 应用需求梳理

状态：需求梳理 v0.1
源码快照：`EasyTier` 仓库 `main`，commit `0b27ac28859e11065965d45f4e32f5314020e42a`
本地源码目录：`EasyTier/`

## 1. 目标

构建一个 Swift/SwiftUI 原生 macOS 应用，复用 EasyTier 的 Rust 网络核心和协议能力，重新设计桌面端的信息架构与交互：

- 使用 macOS 原生侧边栏组织功能和网络实例。
- 让普通用户先完成“加入一个网络”，再按需展开高级能力。
- 用一个清晰的全局运行开关控制本机 EasyTier 网络服务。
- 保留单个网络实例的启停、配置、诊断和导入导出能力。
- 尽量兼容 EasyTier 现有 TOML 配置、实例 UUID 和 RPC 能力。

这里的“原生”指 UI、状态管理、窗口、菜单栏、权限和系统集成由 Swift/SwiftUI 实现；组网核心继续使用 Rust EasyTier，避免在 Swift 中重新实现 NAT 穿透、路由、加密和隧道协议。

## 2. 已确认的现有功能逻辑

### 2.1 现有 GUI 架构

源码位置：`EasyTier/easytier-gui/`。

- UI：Tauri 2 + Vue 3 + PrimeVue。
- 前端公共组件：`EasyTier/easytier-web/frontend-lib/`。
- Rust 桥接：`EasyTier/easytier-gui/src-tauri/src/lib.rs`。
- 网络核心：`easytier`、`easytier-core` 和 `easytier-proto`。
- GUI 通过 Rust command 调用本地或远程 RPC，不是直接调用命令行文本。
- 当前页面把网络选择、网络配置、网络状态、模式切换、日志和应用设置压在一个页面里，侧边栏缺失，是易用性问题的主要来源。

### 2.2 三种运行模式

现有模式定义在 `EasyTier/easytier-gui/src/composables/mode.ts`：

| 模式 | 作用 | 新应用建议 |
| --- | --- | --- |
| Normal | GUI 内管理本地 EasyTier 实例，通过 ring RPC 或本机 TCP RPC 连接 | MVP 主路径 |
| Service | 通过系统服务运行 EasyTier core，GUI 连接本机 RPC | MVP 支持，作为“开机运行/后台运行”能力 |
| Remote | 连接另一台机器的 RPC | P2，先保留协议适配层 |

当前 macOS 服务由 EasyTier 的 service manager 使用系统 `launchd` 管理；GUI 还会通过 Authorization Services 重新以提升权限启动自己。新应用应把 UI 进程和需要管理员权限的 helper/service 分开，避免主 UI 进程长期以 root 运行。

### 2.3 网络实例模型

网络配置位于 `easytier-proto/proto/api_manage.proto` 的 `NetworkConfig`，每个配置由 `instance_id` 唯一标识。

当前 GUI 持久化两类信息：

1. 网络配置：网络名称、密钥、节点地址、监听地址及各种功能参数。
2. 启用状态：哪些实例在 GUI 启动后需要恢复运行。

运行时会区分：

- `running_inst_ids`：正在运行的实例。
- `disabled_inst_ids`：已保存但当前禁用的实例。
- 实例元信息：网络名称、实例名称、配置来源和权限。
- 运行详情：本机节点信息、对等节点、路由、隧道、流量、延迟、丢包和事件。

现有“停止网络”调用的是 `update_network_config_state(instance_id, disabled: true)`，它是禁用某个网络配置，不等同于停止后台 EasyTier 服务。

### 2.4 现有操作

现有远程管理组件 `EasyTier/easytier-web/frontend-lib/src/components/RemoteManagement.vue` 支持：

- 创建网络实例。
- 选择、编辑、保存和运行网络。
- 禁用/重新启用网络。
- 删除网络实例。
- 导入 TOML 配置。
- 导出 TOML 配置。
- 生成/解析 TOML。
- 配置校验。
- 查看当前节点和对等节点状态。
- 查看 VPN Portal 配置和事件日志。
- 周期性刷新运行状态，默认约每秒一次。

## 3. 配置能力归类

配置原始字段很多，不应按 protobuf 字段顺序直接展示。新的 macOS UI 应采用“基础设置优先、按场景展开、高级设置收纳”的结构。

### A. 网络身份（首屏）

- 网络名称 `network_name`。
- 网络密钥 `network_secret`，默认隐藏，可显示/复制。
- 本机主机名 `hostname`。
- 虚拟 IPv4：自动 DHCP 或手动地址与掩码。
- 初始节点/共享节点地址 `peer_urls`。
- 可选的节点公钥 `peers[].peer_public_key`。
- 凭据文件 `credential_file`。

首屏应该解释“其他设备需要使用相同网络名称和密钥”，并提供共享节点地址的添加、删除、协议选择和连通性校验。

### B. 本机网络接入

- TUN 开关 `no_tun`。
- TUN 设备名 `dev_name`。
- 绑定设备 `bind_device`。
- 监听地址 `listener_urls`，支持 TCP、UDP、WG、WS/WSS、QUIC 等协议。
- IPv6 开关及公网地址自动发现。
- MTU `mtu`。
- 延迟优先 `latency_first`。

### C. 路由与子网

- 代理网段 `proxy_cidrs`。
- 手动路由 `routes` 及 `enable_manual_routes`。
- 出口节点 `exit_nodes`。
- 出口节点能力 `enable_exit_node`。
- Relay 网络白名单及开关。
- 系统代理转发 `proxy_forward_by_system`。
- UDP 广播中继 `enable_udp_broadcast_relay`。

这一组应配合简短的网络拓扑说明，避免用户把“本机可访问网段”和“让其他节点访问本机网段”混淆。

### D. 服务与代理

- VPN Portal 开关、监听端口、客户端网段。
- SOCKS5 开关和端口。
- 端口转发列表：协议、绑定地址/端口、目标地址/端口。
- 映射监听器 `mapped_listeners`。
- Magic DNS。

这些能力应使用列表编辑器和“添加规则”界面，而不是让用户直接面对一长串 URL。

### E. 安全与访问控制

- 加密算法/禁用加密。
- 私有模式 `enable_private_mode`。
- TCP/UDP/P2P 打洞开关。
- UPnP 开关。
- ACL：入站、出站、转发链；默认动作；规则；组和成员。
- 安全模式 `secure_mode`。

ACL 应单独成为高级页面或独立 sheet，采用“规则链 → 规则 → 匹配条件 → 动作”的层级编辑器。

### F. 性能与实验性选项

- KCP/QUIC proxy 和输入开关。
- 数据压缩算法。
- 多线程。
- 接收带宽上限 `instance_recv_bps_limit`。
- smoltcp、lazy P2P、need P2P、P2P-only 等选项。
- 其他不适合普通用户的布尔 flags。

这组默认折叠，并显示“影响兼容性或性能”的提示。

## 4. 建议的信息架构

建议使用 `NavigationSplitView`，侧边栏保持稳定，主区域随选择切换。

### 侧边栏

1. **概览**
   - 全局运行开关。
   - 当前运行网络数。
   - 本机虚拟 IP、已连接节点数、上下行速率。
   - 最近错误和需要处理的权限/配置提示。
2. **网络**
   - 网络实例列表。
   - 每项显示名称、虚拟 IP、连接数和运行状态。
   - 支持新增、搜索、排序、上下文菜单。
3. **诊断**
   - 当前节点信息。
   - 对等节点、路由、隧道、延迟、丢包和流量。
   - 事件时间线。
4. **日志**
   - 日志等级。
   - 打开日志目录、复制路径、查看最近错误。
5. **设置**
   - 开机启动。
   - 后台服务。
   - RPC/本地核心连接。
   - 配置服务器。
   - Dock 图标和菜单栏行为。
   - 语言、更新和关于。

### 网络详情页

选择网络后，主区域使用顶部 toolbar 和分段控制，而不是再嵌套一套复杂菜单：

- **状态**：运行开关、虚拟 IP、节点数量、网络图/连接表、上下行速率、事件。
- **配置**：按“网络身份 / 本机接入 / 路由 / 服务代理 / 安全 / 高级”分组。
- **文件**：导入 TOML、导出 TOML、查看原始配置。

## 5. 全局运行开关语义

这是新应用的核心交互，建议定义为：

### 打开

1. 启动或连接本机 EasyTier core。
2. 加载所有保存的网络配置。
3. 仅启用用户标记为“随应用运行”的网络实例。
4. 等待实例进入运行态，并在界面持续显示连接状态。

### 关闭

1. 停止所有由本应用管理的活动网络实例。
2. 如果当前使用独立后台服务，则停止该服务；如果 core 仅由 GUI 进程托管，则释放本地 core。
3. 保留配置和“随应用运行”偏好，不删除网络。

### 单网络控制

每个网络仍有独立开关：

- 全局关闭时，单网络开关不可用或明确显示“全局已停止”。
- 全局开启时，用户可以单独启用/禁用某个网络。
- 修改需要重启的配置时，显示“应用配置并重启此网络”，不隐式重启全部网络。

### 状态机

至少需要区分：`未安装核心`、`准备中`、`运行中`、`部分运行`、`已停止`、`权限不足`、`连接失败`、`配置错误`。不能只用一个布尔值覆盖这些状态。

## 6. macOS 原生交互要求

- 使用 `NavigationSplitView`、`ToolbarItem`、`Form`、`Section`、`DisclosureGroup`、`Sheet` 和系统 `Toggle`。
- 全局运行开关放在窗口 toolbar，同时在菜单栏图标菜单提供快速启停。
- 关闭窗口默认隐藏到菜单栏，不退出后台服务；“退出”必须是明确的菜单命令。
- 破坏性操作（删除网络、停止全部网络、卸载服务）使用确认对话框并说明影响范围。
- 密钥、凭据和敏感配置使用 Keychain 或受保护的应用支持目录，避免写入普通日志。
- 对网络状态使用系统颜色和图标：绿色运行、橙色连接中、红色错误、灰色停止；同时提供文字，不能只依赖颜色。
- 支持键盘操作、焦点顺序、VoiceOver 和窄窗口布局。
- 使用统一的错误 banner/toast，但错误详情应可展开复制，便于排障。
- 日志刷新和网络状态刷新由后台 `actor` 管理，UI 不直接持有计时器和进程句柄。

## 7. 推荐技术架构

```text
SwiftUI App
  ├─ AppState / NavigationState
  ├─ NetworkStore（配置和用户偏好）
  ├─ CoreController actor（启动、停止、重连、状态轮询）
  ├─ EasyTierRPCClient（稳定的本地/远程协议适配）
  └─ PrivilegedHelperClient（TUN、launchd、管理员操作）
          │
          ├─ Rust bridge / existing EasyTier RPC
          └─ easytier-core + system service
```

推荐分层：

- Swift 负责界面、导航、持久化协调、用户偏好和系统集成。
- Rust/EasyTier 负责核心网络、配置解析、RPC、实例运行和状态数据。
- Swift 不直接拼接 shell 命令，也不让主 UI 进程长期以 root 运行。
- 为 Swift 提供一个稳定的 bridge API；内部可以先复用现有 Rust RPC，后续再替换传输实现。

### 集成路线建议

**第一阶段：本机核心 + TCP RPC**

- 随 App 携带匹配版本的 `easytier-core`。
- 由 helper 以必要权限启动本机 core，并监听仅本机可访问的 TCP RPC 地址。
- Swift 通过 bridge 调用网络实例管理和状态查询。
- 先不实现远程模式和配置服务器。

**第二阶段：launchd 后台服务**

- 采用 macOS privileged helper 安装/更新 LaunchDaemon。
- 支持开机启动、后台运行、服务状态、版本升级和异常重启。
- UI 退出后，后台服务仍可按用户设置运行。

**第三阶段：远程 RPC 与配置服务器**

- 在本地协议适配稳定后支持现有 Remote 模式。
- 再加入 config server 的连接状态、同步冲突和来源标记。

## 8. MVP 范围

### 必须有

- SwiftUI 窗口和侧边栏。
- 概览页及全局运行/停止开关。
- 网络实例列表、新建、编辑、删除、启用/禁用。
- 网络身份、初始节点、TUN、监听地址等基础配置。
- TOML 导入、导出、解析、校验。
- 运行状态、虚拟 IP、对等节点、延迟、流量和错误展示。
- 菜单栏图标、隐藏窗口、退出应用。
- 本地 core 启动/停止和必要管理员权限处理。
- 日志路径和基本日志查看。

### 第二阶段

- 路由、子网代理、出口节点。
- VPN Portal、SOCKS5、端口转发、映射监听器。
- ACL 编辑器。
- launchd 开机启动和后台服务设置。
- 原始 TOML 高级编辑器。

### P2 / 暂缓

- Remote 模式。
- 配置服务器和托管配置冲突处理。
- Android/Windows/Linux 复用。
- 全量实验性 flags 的可视化暴露。

## 9. 需要在实现前确认的决策

1. 最低支持 macOS 版本，决定使用的 `SMAppService`、Network Extension 和 SwiftUI API。
2. 第一版是否只支持本机模式，还是同时保留 Remote 模式。
3. 全局开关关闭时是否停止 LaunchDaemon，还是只停止网络实例而让 core 常驻。
4. 是否需要 VPN/TUN 的完整系统集成；`no_tun` 模式可以先作为无管理员权限的降级路径。
5. 是否要兼容现有 GUI 的本地配置存储和 `instance_id`，建议兼容。
6. 应用的分发方式（开发签名、Developer ID、Mac App Store）；这会影响 privileged helper、网络扩展和沙盒策略。
7. EasyTier LGPL-3.0 合规策略：若链接或修改核心，需要在发布包中保留许可证、版权和对应源码/替换核心的合规路径。

## 10. 当前结论

新应用的第一版不应把目标定义成“把现有 Vue 页面翻译成 SwiftUI”。正确的产品拆分是：

1. 以“本机运行状态”作为顶层对象。
2. 以“网络实例”作为侧边栏中的主要资源。
3. 以“基础配置 / 高级能力 / 诊断”分离复杂度。
4. 把 core 服务生命周期和网络实例生命周期分别建模，再通过全局开关统一呈现。
5. 先做好本机 core + 网络实例 + 状态诊断闭环，再扩展远程和托管配置。

下一步应先搭建 SwiftUI 信息架构和 `CoreController` 协议，再确定 Rust bridge 的最小接口；不建议先从所有配置表单开始。
