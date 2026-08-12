# 系统 helper 与 TUN

本项目不依赖 Apple Network Extension entitlement。由于无开发者签名时 macOS 不允许普通 App 保存 Packet Tunnel 配置，EasyTierMac 采用一次授权、按需启动的 launchd privileged helper。

安装流程：

1. App 将 helper 和 FFI 动态库放在自己的 bundle 中。
2. 用户首次启动需要 TUN 的网络时，输入一次管理员密码；仅无 TUN 的网络可直接由 App 内 FFI 运行。
3. 安装器把文件复制到 `/Library/PrivilegedHelperTools`，并注册 `/Library/LaunchDaemons/cn.easytier.EasyTierMac.Helper.plist`。
4. launchd 持有 Unix socket；App 连接 socket 时才启动 helper。
5. helper 校验连接方 UID，只接受当前用户请求；收到停止核心命令后退出，网络运行期间不会因瞬态空状态或状态探测失败而被回收。

这套方式适合无 Apple Developer 签名的本机使用。若未来做正式发行，仍应使用 Developer ID 签名、安装包校验和更严格的更新策略。

FFI 使用标准 macOS 构建，不要启用 Network Extension 专用 feature：

```sh
EASYTIER_BUILD_FFI=1 ./package-app.sh
```
