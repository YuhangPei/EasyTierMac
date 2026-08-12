# 架构

```text
EasyTierMac.app (普通用户进程)
  ├─ SwiftUI / 菜单栏 / 单主窗口
  ├─ ~/.easytiermac 配置与日志
  └─ Unix socket client
        │ launchd socket activation
        ▼
EasyTierPrivilegedHelper (root，按需启动)
  ├─ UID 校验
  ├─ 标准 macOS TUN 与路由
  ├─ libeasytier_ffi.dylib
  └─ EasyTier core instances
```

主 App 不直接创建 TUN，也不以 root 身份运行。网络开关由 App 更新用户目录中的配置；核心运行时 helper 重新加载所有启用网络并返回节点、流量和错误状态。
