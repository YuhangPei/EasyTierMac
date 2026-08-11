# Rust bridge staging area

这个目录记录 Swift 与上游 `easytier-ffi` 的稳定边界，不把 Rust 源码复制到 Swift 工程。

`easytier_ffi.h` 对应上游：

```text
EasyTier/easytier-contrib/easytier-ffi/src/lib.rs
```

真正接入时应：

1. 用 `scripts/build-easytier-ffi.sh` 构建当前上游 FFI。
2. 将目标架构的 dylib/staticlib 和该头文件放入 App 的 bridge 构建目标。
3. 在 `UpstreamCoreClient` 中通过 C module 或 UniFFI 调用。
4. 将 FFI 的 JSON 信息映射成 `NetworkProfile`，保留未识别字段在原始 TOML 中。

这样更新 EasyTier 时，核心变更集中在 Rust FFI 和 Swift 适配器，不会扩散到界面层。
