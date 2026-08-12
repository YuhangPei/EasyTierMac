# Contributing

感谢参与 EasyTierMac。SwiftUI 负责界面和用户配置，`NETunnelProviderManager`
负责系统持久化，Packet Tunnel 扩展负责受系统托管的核心生命周期；不要重新
引入以 root 身份启动主 App 的方案。

## 本地检查

```bash
./scripts/run-core-self-test.sh
git diff --check
./package-app.sh
```

需要真实系统 helper 时，请先在测试 Mac 上完成一次管理员安装
扩展授权后验证启动、停止、睡眠唤醒和卸载重装。

## 上游变更

EasyTier Rust 核心通过 `EasyTier/` checkout 跟随上游。请在 PR 描述中记录：
上游 commit、FFI 是否新增/删除符号、TOML 或 RPC 字段变化、Network Extension
行为变化。

## 提交要求

- 新增的 Swift、脚本、文档和品牌资源按 Apache-2.0 提交。
- 上游衍生 Rust 代码保持 LGPL-3.0，并附带来源和修改说明。
- 本项目是独立客户端，不要暗示获得 EasyTier 官方背书，也不要把 EasyTier
  名称或标识当作本项目商标使用。
- 不提交 `EasyTier/`、`dist/`、`DerivedData/`、用户网络配置或签名证书。
