import Darwin
import Foundation

enum CoreClientError: LocalizedError, Sendable {
    case bridgeUnavailable
    case ffiLibraryNotFound(String)
    case ffiFunctionMissing(String)
    case ffiCallFailed(String)
    case networkNotFound
    case invalidConfiguration(String)
    case helperNotInstalled
    case helperUnavailable(String)
    case helperProtocol(String)

    var errorDescription: String? {
        switch self {
        case .bridgeUnavailable:
            "EasyTier Rust bridge 尚未接入"
        case .ffiLibraryNotFound(let path):
            "找不到 EasyTier FFI 动态库：\(path)"
        case .ffiFunctionMissing(let name):
            "EasyTier FFI 缺少函数：\(name)"
        case .ffiCallFailed(let message):
            message
        case .networkNotFound:
            "找不到对应的网络实例"
        case .invalidConfiguration(let message):
            message
        case .helperNotInstalled:
            "尚未安装 EasyTier 系统 helper。请先完成一次管理员授权。"
        case .helperUnavailable(let message):
            "EasyTier 系统 helper 不可用：\(message)"
        case .helperProtocol(let message):
            "EasyTier 系统 helper 通信失败：\(message)"
        }
    }
}

/// SwiftUI 只依赖这一层协议，避免把上游 RPC、TOML 和 Rust 类型泄漏到视图层。
protocol EasyTierCoreClient: Sendable {
    func startCore() async throws
    func stopCore() async throws
    func isCoreRunning() async -> Bool
    func listNetworks() async throws -> [NetworkProfile]
    func setNetworkEnabled(_ id: UUID, enabled: Bool) async throws
    func refreshNetwork(_ id: UUID) async throws -> NetworkProfile
    func saveNetwork(_ network: NetworkProfile) async throws
    func deleteNetwork(_ id: UUID) async throws
    func validateConfiguration(_ toml: String) async throws
    func setLogLevel(_ level: LogLevel) async throws
}

struct EasyTierMacStorage: Sendable {
    let rootURL: URL
    let configsURL: URL
    let logsURL: URL
    let networksURL: URL

    init(fileManager: FileManager = .default) {
        let home = ProcessInfo.processInfo.environment["EASYTIERMAC_USER_HOME"].map(URL.init(fileURLWithPath:)) ?? fileManager.homeDirectoryForCurrentUser
        rootURL = home.appendingPathComponent(".easytiermac", isDirectory: true)
        configsURL = rootURL.appendingPathComponent("configs", isDirectory: true)
        logsURL = rootURL.appendingPathComponent("logs", isDirectory: true)
        networksURL = rootURL.appendingPathComponent("networks.json")
    }

    func prepare() {
        try? FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: configsURL, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: logsURL, withIntermediateDirectories: true)
        repairOwnership()
    }

    func configURL(for id: UUID) -> URL {
        configsURL.appendingPathComponent("\(id.uuidString.lowercased()).toml")
    }

    func repairOwnership() {
        guard geteuid() == 0,
              let uidString = ProcessInfo.processInfo.environment["EASYTIERMAC_USER_UID"],
              let gidString = ProcessInfo.processInfo.environment["EASYTIERMAC_USER_GID"],
              let uidValue = UInt32(uidString), let gidValue = UInt32(gidString) else { return }
        let uid = uid_t(uidValue)
        let gid = gid_t(gidValue)
        for url in [rootURL, configsURL, logsURL, networksURL] {
            _ = url.path.withCString { chown($0, uid, gid) }
        }
    }

    func migrateLegacyDataIfNeeded() {
        prepare()
        guard !FileManager.default.fileExists(atPath: networksURL.path) else { return }

        let legacyURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("EasyTier", isDirectory: true)
            .appendingPathComponent("networks.json")
        guard let legacyURL, let data = try? Data(contentsOf: legacyURL) else { return }
        try? data.write(to: networksURL, options: .atomic)
    }

}

private struct NetworkRuntimeSnapshot {
    var running = false
    var errorMessage: String?
    var virtualIPv4 = ""
    var nodeVersion = ""
    var deviceName = ""
    var peers: [ConnectedPeer] = []
    var transmittedBytes: UInt64 = 0
    var receivedBytes: UInt64 = 0
}

actor NetworkProfileRepository {
    private let storage: EasyTierMacStorage
    private var values: [NetworkProfile]

    init(seed: [NetworkProfile]) {
        let storage = EasyTierMacStorage()
        storage.migrateLegacyDataIfNeeded()
        self.storage = storage

        if let data = try? Data(contentsOf: storage.networksURL),
           let stored = try? JSONDecoder().decode([NetworkProfile].self, from: data),
           !stored.isEmpty {
            self.values = stored
        } else {
            self.values = seed
        }

        for network in self.values {
            let toml = network.tomlConfiguration.isEmpty ? network.generatedTOML : network.tomlConfiguration
            try? toml.data(using: .utf8)?.write(to: storage.configURL(for: network.id), options: .atomic)
        }
        storage.repairOwnership()
    }

    func all() -> [NetworkProfile] {
        values
    }

    func save(_ network: NetworkProfile) {
        if let index = values.firstIndex(where: { $0.id == network.id }) {
            values[index] = network
        } else {
            values.append(network)
        }
        let toml = network.tomlConfiguration.isEmpty ? network.generatedTOML : network.tomlConfiguration
        try? toml.data(using: .utf8)?.write(to: storage.configURL(for: network.id), options: .atomic)
        persist()
        storage.repairOwnership()
    }

    func delete(id: UUID) {
        values.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: storage.configURL(for: id))
        persist()
        storage.repairOwnership()
    }

    private func persist() {
        do {
            storage.prepare()
            let data = try JSONEncoder().encode(values)
            try data.write(to: storage.networksURL, options: .atomic)
            storage.repairOwnership()
        } catch {
            // Persistence errors must not take down the networking core. The
            // next app launch will fall back to the in-memory values.
        }
    }
}

private struct FFIKeyValuePair {
    var key: UnsafePointer<CChar>?
    var value: UnsafePointer<CChar>?
}

private struct EasyTierFFIFunctions: @unchecked Sendable {
    typealias ParseConfig = @convention(c) (UnsafePointer<CChar>) -> Int32
    typealias RunNetwork = @convention(c) (UnsafePointer<CChar>) -> Int32
    typealias RetainNetworks = @convention(c) (UnsafePointer<UnsafePointer<CChar>?>?, Int) -> Int32
    typealias ListNetworks = @convention(c) (UnsafeMutableRawPointer?, Int) -> Int32
    typealias CallJSONRPC = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>, UnsafePointer<CChar>?, UnsafePointer<CChar>, UnsafeMutablePointer<UnsafePointer<CChar>?>) -> Int32
    typealias GetError = @convention(c) (UnsafeMutablePointer<UnsafePointer<CChar>?>) -> Void
    typealias FreeString = @convention(c) (UnsafePointer<CChar>?) -> Void

    let parseConfig: ParseConfig
    let runNetwork: RunNetwork
    let retainNetworks: RetainNetworks
    let deleteNetworks: RetainNetworks
    let listNetworks: ListNetworks
    let collectNetworkInfos: ListNetworks
    let callJSONRPC: CallJSONRPC
    let getError: GetError
    let freeString: FreeString

    init(handle: UnsafeMutableRawPointer) throws {
        func resolve<T>(_ name: String, as type: T.Type) throws -> T {
            let symbol = name.withCString { dlsym(handle, $0) }
            guard let symbol else {
                throw CoreClientError.ffiFunctionMissing(name)
            }
            return unsafeBitCast(symbol, to: type)
        }

        self.parseConfig = try resolve("parse_config", as: ParseConfig.self)
        self.runNetwork = try resolve("run_network_instance", as: RunNetwork.self)
        self.retainNetworks = try resolve("retain_network_instance", as: RetainNetworks.self)
        self.deleteNetworks = try resolve("delete_network_instance", as: RetainNetworks.self)
        self.listNetworks = try resolve("list_instance", as: ListNetworks.self)
        self.collectNetworkInfos = try resolve("collect_network_infos", as: ListNetworks.self)
        self.callJSONRPC = try resolve("call_json_rpc", as: CallJSONRPC.self)
        self.getError = try resolve("get_error_msg", as: GetError.self)
        self.freeString = try resolve("free_string", as: FreeString.self)
    }
}

private func invokeJSONRPC(
    _ call: EasyTierFFIFunctions.CallJSONRPC,
    freeString: EasyTierFFIFunctions.FreeString,
    service: String,
    method: String,
    payload: String
) -> Int32 {
    var response: UnsafePointer<CChar>?
    let status = service.withCString { servicePointer in
        method.withCString { methodPointer in
            payload.withCString { payloadPointer in
                call(servicePointer, methodPointer, nil, payloadPointer, &response)
            }
        }
    }
    if let response { freeString(response) }
    return status
}

/// Adapter for the C ABI already maintained in EasyTier's upstream repository.
/// It is dynamically loaded so the Swift app can still run in Demo mode when a
/// matching architecture-specific FFI library has not been packaged yet.
actor UpstreamCoreClient: EasyTierCoreClient {
    private let ffi: EasyTierFFIFunctions
    private let repository: NetworkProfileRepository
    private var coreRunning = false
    private var previousTraffic: [String: (date: Date, tx: UInt64, rx: UInt64)] = [:]

    init(libraryPath: String, seed: [NetworkProfile]) throws {
        let handle = libraryPath.withCString { dlopen($0, RTLD_NOW | RTLD_LOCAL) }
        guard let handle else {
            throw CoreClientError.ffiLibraryNotFound(libraryPath)
        }

        do {
            self.ffi = try EasyTierFFIFunctions(handle: handle)
            self.repository = NetworkProfileRepository(seed: seed)
        } catch {
            dlclose(handle)
            throw error
        }
    }

    static func discoveredLibraryPath() -> String? {
        let environment = ProcessInfo.processInfo.environment["EASYTIER_FFI_PATH"]
        let bundlePath = Bundle.main.privateFrameworksPath.map { "\($0)/libeasytier_ffi.dylib" }
        let explicitBundlePath = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Frameworks/libeasytier_ffi.dylib").path
        let resourcePath = Bundle.main.path(forResource: "libeasytier_ffi", ofType: "dylib")
        let currentPath = FileManager.default.currentDirectoryPath
        let candidates = [
            environment,
            bundlePath,
            explicitBundlePath,
            resourcePath,
            "\(currentPath)/EasyTier/target/release/libeasytier_ffi.dylib",
            "/usr/local/lib/libeasytier_ffi.dylib",
            "/opt/homebrew/lib/libeasytier_ffi.dylib",
        ].compactMap { $0 }

        return candidates.first(where: { FileManager.default.fileExists(atPath: $0) })
    }

    func startCore() async throws {
        let profiles = await repository.all().filter(\.enabled)
        for profile in profiles {
            try validateConfigurationSync(profile.tomlConfiguration.isEmpty ? profile.generatedTOML : profile.tomlConfiguration)
            try run(profile)
        }
        coreRunning = true
    }

    func stopCore() async throws {
        let status = ffi.retainNetworks(nil, 0)
        try check(status)
        coreRunning = false
        for profile in await repository.all() {
            var stopped = profile
            stopped.state = .stopped
            stopped.connectedPeerCount = 0
            stopped.uploadBytesPerSecond = 0
            stopped.downloadBytesPerSecond = 0
            await repository.save(stopped)
        }
    }

    func isCoreRunning() async -> Bool {
        coreRunning
    }

    func listNetworks() async throws -> [NetworkProfile] {
        let runningNames = try runningNames()
        let infos = try collectInfo()
        coreRunning = coreRunning || !runningNames.isEmpty
        var result: [NetworkProfile] = []

        for original in await repository.all() {
            var profile = original
            if runningNames.contains(profile.name) {
                profile.state = .running
                profile.lastError = nil
                if let snapshot = infos[profile.name] {
                    profile.state = snapshot.errorMessage == nil ? (snapshot.running ? .running : .stopped) : .error
                    profile.lastError = snapshot.errorMessage
                    profile.virtualIPv4 = snapshot.virtualIPv4.isEmpty ? profile.virtualIPv4 : snapshot.virtualIPv4
                    profile.nodeVersion = snapshot.nodeVersion
                    profile.deviceName = snapshot.deviceName
                    profile.peers = snapshot.peers
                    profile.connectedPeerCount = snapshot.peers.count
                    let now = Date()
                    if let previous = previousTraffic[profile.name] {
                        let elapsed = max(now.timeIntervalSince(previous.date), 0.5)
                        profile.uploadBytesPerSecond = Int(Double(snapshot.transmittedBytes &- previous.tx) / elapsed)
                        profile.downloadBytesPerSecond = Int(Double(snapshot.receivedBytes &- previous.rx) / elapsed)
                    }
                    previousTraffic[profile.name] = (now, snapshot.transmittedBytes, snapshot.receivedBytes)
                    profile.trafficHistory.append(TrafficSample(uploadBytesPerSecond: profile.uploadBytesPerSecond, downloadBytesPerSecond: profile.downloadBytesPerSecond))
                    profile.trafficHistory = Array(profile.trafficHistory.suffix(60))
                } else {
                    profile.connectedPeerCount = 0
                    profile.peers = []
                }
            } else {
                profile.state = .stopped
                profile.connectedPeerCount = 0
                profile.uploadBytesPerSecond = 0
                profile.downloadBytesPerSecond = 0
                profile.peers = []
            }
            await repository.save(profile)
            result.append(profile)
        }

        return result
    }

    func setNetworkEnabled(_ id: UUID, enabled: Bool) async throws {
        guard let profile = await repository.all().first(where: { $0.id == id }) else {
            throw CoreClientError.networkNotFound
        }

        var updated = profile
        updated.enabled = enabled
        if enabled {
            if coreRunning {
                try run(profile)
                updated.state = .running
            } else {
                updated.state = .stopped
            }
        } else {
            try withCStringArray([profile.name]) { pointers, count in
                try check(ffi.deleteNetworks(pointers, count))
            }
            updated.state = .stopped
            updated.connectedPeerCount = 0
            updated.peers = []
        }
        await repository.save(updated)
    }

    func refreshNetwork(_ id: UUID) async throws -> NetworkProfile {
        _ = try await listNetworks()
        guard let profile = await repository.all().first(where: { $0.id == id }) else {
            throw CoreClientError.networkNotFound
        }
        return profile
    }

    func saveNetwork(_ network: NetworkProfile) async throws {
        try validateConfigurationSync(network.tomlConfiguration.isEmpty ? network.generatedTOML : network.tomlConfiguration)
        await repository.save(network)
    }

    func deleteNetwork(_ id: UUID) async throws {
        guard let profile = await repository.all().first(where: { $0.id == id }) else {
            throw CoreClientError.networkNotFound
        }
        try withCStringArray([profile.name]) { pointers, count in
            try check(ffi.deleteNetworks(pointers, count))
        }
        await repository.delete(id: id)
    }

    func validateConfiguration(_ toml: String) async throws {
        try validateConfigurationSync(toml)
    }

    func setLogLevel(_ level: LogLevel) async throws {
        let name: String
        switch level {
        case .off: name = "DISABLED"
        case .warn: name = "WARNING"
        case .info: name = "INFO"
        case .debug: name = "DEBUG"
        case .trace: name = "TRACE"
        }
        do {
            try callJSONRPC(service: "api.logger.LoggerRpcService", method: "set_logger_config", payload: "{\"level\":\"\(name)\"}")
        } catch let error as CoreClientError where error.localizedDescription.contains("logger is not initialized") {
            // Some FFI hosts intentionally do not install a process logger.
            // Keep the native page's filter usable in that configuration.
        }
    }

    private func validateConfigurationSync(_ toml: String) throws {
        guard !toml.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CoreClientError.invalidConfiguration("TOML 配置不能为空")
        }
        try toml.withCString { pointer in
            try check(ffi.parseConfig(pointer))
        }
    }

    private func callJSONRPC(service: String, method: String, payload: String) throws {
        let status = invokeJSONRPC(ffi.callJSONRPC, freeString: ffi.freeString, service: service, method: method, payload: payload)
        try check(status)
    }

    private func run(_ profile: NetworkProfile) throws {
        let toml = profile.tomlConfiguration.isEmpty ? profile.generatedTOML : profile.tomlConfiguration
        try toml.withCString { pointer in
            try check(ffi.runNetwork(pointer))
        }
    }

    private func runningNames() throws -> Set<String> {
        var pairs = Array(repeating: FFIKeyValuePair(key: nil, value: nil), count: 128)
        let count = pairs.withUnsafeMutableBufferPointer { buffer in
            ffi.listNetworks(buffer.baseAddress.map { UnsafeMutableRawPointer($0) }, buffer.count)
        }
        try check(count)
        var names = Set<String>()
        for index in 0..<min(Int(count), pairs.count) {
            if let key = pairs[index].key {
                names.insert(String(cString: key))
            }
            freePair(pairs[index])
        }
        return names
    }

    private func collectInfo() throws -> [String: NetworkRuntimeSnapshot] {
        var pairs = Array(repeating: FFIKeyValuePair(key: nil, value: nil), count: 128)
        let count = pairs.withUnsafeMutableBufferPointer { buffer in
            ffi.collectNetworkInfos(buffer.baseAddress.map { UnsafeMutableRawPointer($0) }, buffer.count)
        }
        try check(count)
        var result: [String: NetworkRuntimeSnapshot] = [:]
        for index in 0..<min(Int(count), pairs.count) {
            defer { freePair(pairs[index]) }
            guard let key = pairs[index].key, let value = pairs[index].value,
                  let data = String(cString: value).data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { continue }
            result[String(cString: key)] = Self.snapshot(from: object)
        }
        return result
    }

    private static func snapshot(from object: [String: Any]) -> NetworkRuntimeSnapshot {
        var snapshot = NetworkRuntimeSnapshot()
        snapshot.running = object["running"] as? Bool ?? false
        snapshot.errorMessage = object["error_msg"] as? String
        snapshot.deviceName = object["dev_name"] as? String ?? ""
        if let node = object["my_node_info"] as? [String: Any] {
            snapshot.virtualIPv4 = ipv4String(from: node["virtual_ipv4"])
            snapshot.nodeVersion = node["version"] as? String ?? ""
        }

        guard let pairs = object["peer_route_pairs"] as? [[String: Any]] else { return snapshot }
        for pair in pairs {
            guard let route = pair["route"] as? [String: Any] else { continue }
            let peer = pair["peer"] as? [String: Any]
            let peerID = uint64(route["peer_id"] ?? peer?["peer_id"]) ?? 0
            let virtualIPv4 = ipv4String(from: route["ipv4_addr"])
            let hostname = route["hostname"] as? String ?? ""
            var tx: UInt64 = 0
            var rx: UInt64 = 0
            var minLatency: Double?
            var lossRate: Double?
            var remoteIP = ""
            if let conns = peer?["conns"] as? [[String: Any]] {
                for connection in conns {
                    if connection["is_closed"] as? Bool == true { continue }
                    if let stats = connection["stats"] as? [String: Any] {
                        tx &+= uint64(stats["tx_bytes"]) ?? 0
                        rx &+= uint64(stats["rx_bytes"]) ?? 0
                        if let latency = double(stats["latency_us"]) {
                            minLatency = min(minLatency ?? latency, latency)
                        }
                    }
                    if let loss = double(connection["loss_rate"]) { lossRate = max(lossRate ?? loss, loss) }
                    if remoteIP.isEmpty, let tunnel = connection["tunnel"] as? [String: Any] {
                        remoteIP = urlHost(tunnel["resolved_remote_addr"] ?? tunnel["remote_addr"])
                    }
                }
            }
            let copyableIP = virtualIPv4.isEmpty ? remoteIP : virtualIPv4
            let nextHop = uint64(route["next_hop_peer_id"]) ?? peerID
            let connectionType = nextHop == peerID ? "直连" : "中继"
            snapshot.peers.append(ConnectedPeer(
                id: "\(peerID)-\(virtualIPv4)-\(hostname)",
                peerID: peerID,
                hostname: hostname,
                virtualIPv4: virtualIPv4,
                version: route["version"] as? String ?? "",
                copyableIP: copyableIP,
                routeCost: Int(uint64(route["cost"]) ?? 0),
                connectionType: connectionType,
                latencyMilliseconds: minLatency.map { $0 / 1000 },
                lossRate: lossRate,
                transmittedBytes: tx,
                receivedBytes: rx
            ))
            snapshot.transmittedBytes &+= tx
            snapshot.receivedBytes &+= rx
        }
        return snapshot
    }

    private static func uint64(_ value: Any?) -> UInt64? {
        if let value = value as? UInt64 { return value }
        if let value = value as? Int { return value >= 0 ? UInt64(value) : nil }
        if let value = value as? NSNumber { return value.uint64Value }
        if let value = value as? String { return UInt64(value) }
        return nil
    }

    private static func double(_ value: Any?) -> Double? {
        if let value = value as? Double { return value }
        if let value = value as? NSNumber { return value.doubleValue }
        if let value = value as? String { return Double(value) }
        return nil
    }

    private static func ipv4String(from value: Any?) -> String {
        guard let inet = value as? [String: Any] else { return "" }
        let address = (inet["address"] as? [String: Any]) ?? inet
        guard let number = uint64(address["addr"]), number <= UInt64(UInt32.max) else { return "" }
        let value = UInt32(number)
        return "\((value >> 24) & 255).\((value >> 16) & 255).\((value >> 8) & 255).\(value & 255)/\(uint64(inet["network_length"]) ?? 24)"
    }

    private static func urlHost(_ value: Any?) -> String {
        guard let dictionary = value as? [String: Any], let raw = dictionary["url"] as? String else { return "" }
        if let url = URL(string: raw), let host = url.host { return host }
        return raw
    }

    private func freePair(_ pair: FFIKeyValuePair) {
        if let key = pair.key { ffi.freeString(key) }
        if let value = pair.value { ffi.freeString(value) }
    }

    private func check(_ status: Int32) throws {
        guard status >= 0 else {
            throw CoreClientError.ffiCallFailed(lastError())
        }
    }

    private func lastError() -> String {
        var pointer: UnsafePointer<CChar>?
        ffi.getError(&pointer)
        guard let pointer else { return "EasyTier FFI 调用失败" }
        let message = String(cString: pointer)
        ffi.freeString(pointer)
        return message
    }

    private func withCStringArray<T>(_ values: [String], _ body: (UnsafePointer<UnsafePointer<CChar>?>?, Int) throws -> T) rethrows -> T {
        let allocations = values.map { strdup($0)! }
        defer { allocations.forEach { free($0) } }
        var pointers: [UnsafePointer<CChar>?] = allocations.map { UnsafePointer($0) }
        return try pointers.withUnsafeMutableBufferPointer { buffer in
            try body(buffer.baseAddress, buffer.count)
        }
    }
}

/// 第一阶段用于 UI 开发和没有 FFI 动态库时的回退客户端。
actor DemoCoreClient: EasyTierCoreClient {
    static let seedProfiles: [NetworkProfile] = [
        .preview,
        {
            var profile = NetworkProfile.newDefault(name: "工作网络")
            profile.networkSecret = "demo-work-secret"
            profile.peerURLs = ["udp://relay.example.com:11010"]
            profile.tomlConfiguration = profile.generatedTOML
            return profile
        }(),
    ]

    private var networks = seedProfiles
    private var coreRunning = true

    func startCore() async throws {
        try await Task.sleep(nanoseconds: 180_000_000)
        coreRunning = true
        networks = networks.map { profile in
            guard profile.enabled else { return profile }
            var updated = profile
            updated.state = .running
            return updated
        }
    }

    func stopCore() async throws {
        try await Task.sleep(nanoseconds: 140_000_000)
        coreRunning = false
        networks = networks.map { profile in
            var updated = profile
            updated.state = .stopped
            updated.connectedPeerCount = 0
            updated.uploadBytesPerSecond = 0
            updated.downloadBytesPerSecond = 0
            updated.peers = []
            return updated
        }
    }

    func isCoreRunning() async -> Bool {
        coreRunning
    }

    func listNetworks() async throws -> [NetworkProfile] {
        try await Task.sleep(nanoseconds: 120_000_000)
        return networks
    }

    func setNetworkEnabled(_ id: UUID, enabled: Bool) async throws {
        guard let index = networks.firstIndex(where: { $0.id == id }) else {
            throw CoreClientError.networkNotFound
        }

        var profile = networks[index]
        profile.enabled = enabled
        profile.state = enabled && coreRunning ? .connecting : .stopped
        profile.connectedPeerCount = enabled && coreRunning ? 2 : 0
        if !enabled { profile.peers = [] }
        networks[index] = profile

        if enabled && coreRunning {
            try await Task.sleep(nanoseconds: 220_000_000)
            var connected = networks[index]
            connected.state = .running
            connected.connectedPeerCount = 3
            connected.uploadBytesPerSecond = 128 * 1024
            connected.downloadBytesPerSecond = 640 * 1024
            connected.peers = NetworkProfile.preview.peers
            connected.trafficHistory = NetworkProfile.preview.trafficHistory
            networks[index] = connected
        }
    }

    func refreshNetwork(_ id: UUID) async throws -> NetworkProfile {
        guard let profile = networks.first(where: { $0.id == id }) else {
            throw CoreClientError.networkNotFound
        }
        return profile
    }

    func saveNetwork(_ network: NetworkProfile) async throws {
        guard let index = networks.firstIndex(where: { $0.id == network.id }) else {
            throw CoreClientError.networkNotFound
        }
        networks[index] = network
    }

    func deleteNetwork(_ id: UUID) async throws {
        guard networks.contains(where: { $0.id == id }) else {
            throw CoreClientError.networkNotFound
        }
        networks.removeAll { $0.id == id }
    }

    func validateConfiguration(_ toml: String) async throws {
        guard !toml.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CoreClientError.invalidConfiguration("TOML 配置不能为空")
        }
    }

    func setLogLevel(_ level: LogLevel) async throws {
        _ = level
    }
}

/// Selects the least-privileged runtime for the current set of enabled
/// networks. A network that needs TUN or host routing is owned by the root
/// helper; a set consisting exclusively of no-TUN networks can run directly
/// inside the user App, which is what makes the SOCKS5-only mode useful
/// without installing a system network component.
actor HybridCoreClient: EasyTierCoreClient {
    private enum Mode: Equatable {
        case helper
        case local
    }

    private let helper: PrivilegedHelperCoreClient
    private let local: UpstreamCoreClient?
    private var mode: Mode?

    init(seed: [NetworkProfile]) {
        helper = PrivilegedHelperCoreClient(seed: seed)
        if let path = UpstreamCoreClient.discoveredLibraryPath() {
            local = try? UpstreamCoreClient(libraryPath: path, seed: seed)
        } else {
            local = nil
        }
    }

    func startCore() async throws {
        let selected = try await preferredMode()
        switch selected {
        case .local:
            guard let local else { throw CoreClientError.ffiLibraryNotFound("App 内 EasyTier FFI") }
            try await local.startCore()
        case .helper:
            try await helper.startCore()
        }
        mode = selected
    }

    func stopCore() async throws {
        let selected: Mode
        if let mode {
            selected = mode
        } else {
            selected = await runningMode() ?? .helper
        }
        switch selected {
        case .local:
            try await local?.stopCore()
        case .helper:
            try await helper.stopCore()
        }
        mode = nil
    }

    func isCoreRunning() async -> Bool {
        if let mode {
            return await isRunning(mode)
        }
        if let response = try? HelperSocketClient.request(HelperRequest(command: "status")), response.running {
            mode = .helper
            return true
        }
        guard let local else { return false }
        let running = await local.isCoreRunning()
        if running { mode = .local }
        return running
    }

    func listNetworks() async throws -> [NetworkProfile] {
        if let mode {
            return try await listNetworks(mode)
        }

        if let response = try? HelperSocketClient.request(HelperRequest(command: "status")), response.running {
            mode = .helper
            return try await helper.listNetworks()
        }

        guard let local else {
            return try await helper.listNetworks()
        }
        let profiles = try await local.listNetworks()
        if profiles.contains(where: { $0.enabled && !$0.noTun }) {
            return try await helper.listNetworks()
        }
        return profiles
    }

    func setNetworkEnabled(_ id: UUID, enabled: Bool) async throws {
        let selected: Mode
        if let mode {
            selected = mode
        } else {
            selected = try await preferredMode()
        }
        if selected == .local, enabled, let local {
            let profiles = try await local.listNetworks()
            if let profile = profiles.first(where: { $0.id == id }), !profile.noTun {
                try await local.stopCore()
                mode = .helper
                try await helper.setNetworkEnabled(id, enabled: enabled)
                return
            }
        }
        switch selected {
        case .local:
            try await local?.setNetworkEnabled(id, enabled: enabled)
        case .helper:
            try await helper.setNetworkEnabled(id, enabled: enabled)
        }
    }

    func refreshNetwork(_ id: UUID) async throws -> NetworkProfile {
        _ = try await listNetworks()
        let selected: Mode
        if let mode {
            selected = mode
        } else {
            selected = try await preferredMode()
        }
        return try await refreshNetwork(id, mode: selected)
    }

    func saveNetwork(_ network: NetworkProfile) async throws {
        let selected: Mode
        if let mode {
            selected = mode
        } else {
            selected = try await preferredMode(for: network)
        }
        if selected == .local, network.enabled, !network.noTun {
            try await local?.stopCore()
            mode = .helper
            try await helper.saveNetwork(network)
            return
        }
        try await saveNetwork(network, mode: selected)
    }

    func deleteNetwork(_ id: UUID) async throws {
        let selected: Mode
        if let mode {
            selected = mode
        } else {
            selected = try await preferredMode()
        }
        switch selected {
        case .local:
            try await local?.deleteNetwork(id)
        case .helper:
            try await helper.deleteNetwork(id)
        }
    }

    func validateConfiguration(_ toml: String) async throws {
        if let local {
            try await local.validateConfiguration(toml)
        } else {
            try await helper.validateConfiguration(toml)
        }
    }

    func setLogLevel(_ level: LogLevel) async throws {
        let selected: Mode
        if let mode {
            selected = mode
        } else {
            selected = await runningMode() ?? .local
        }
        switch selected {
        case .local:
            try await local?.setLogLevel(level)
        case .helper:
            try await helper.setLogLevel(level)
        }
    }

    private func preferredMode(for candidate: NetworkProfile? = nil) async throws -> Mode {
        guard let local else { return .helper }
        var profiles = try await local.listNetworks()
        if let candidate {
            if let index = profiles.firstIndex(where: { $0.id == candidate.id }) {
                profiles[index] = candidate
            } else {
                profiles.append(candidate)
            }
        }
        return profiles.contains(where: { $0.enabled && !$0.noTun }) ? .helper : .local
    }

    private func runningMode() async -> Mode? {
        if let response = try? HelperSocketClient.request(HelperRequest(command: "status")), response.running {
            return .helper
        }
        if let local, await local.isCoreRunning() { return .local }
        return nil
    }

    private func isRunning(_ mode: Mode) async -> Bool {
        switch mode {
        case .local: return await local?.isCoreRunning() ?? false
        case .helper: return await helper.isCoreRunning()
        }
    }

    private func listNetworks(_ mode: Mode) async throws -> [NetworkProfile] {
        switch mode {
        case .local: return try await local?.listNetworks() ?? []
        case .helper: return try await helper.listNetworks()
        }
    }

    private func refreshNetwork(_ id: UUID, mode: Mode) async throws -> NetworkProfile {
        switch mode {
        case .local:
            guard let local else { throw CoreClientError.networkNotFound }
            return try await local.refreshNetwork(id)
        case .helper: return try await helper.refreshNetwork(id)
        }
    }

    private func saveNetwork(_ network: NetworkProfile, mode: Mode) async throws {
        switch mode {
        case .local: try await local?.saveNetwork(network)
        case .helper: try await helper.saveNetwork(network)
        }
    }
}

func makePreferredCoreClient() -> any EasyTierCoreClient {
#if EASYTIER_SELF_TEST
    DemoCoreClient()
#else
    HybridCoreClient(seed: DemoCoreClient.seedProfiles)
#endif
}
