import Darwin
import Foundation

enum CoreClientError: LocalizedError, Sendable {
    case bridgeUnavailable
    case ffiLibraryNotFound(String)
    case ffiFunctionMissing(String)
    case ffiCallFailed(String)
    case networkNotFound
    case invalidConfiguration(String)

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
}

actor NetworkProfileRepository {
    private let fileURL: URL?
    private var values: [NetworkProfile]

    init(seed: [NetworkProfile]) {
        let baseURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("EasyTier", isDirectory: true)
        self.fileURL = baseURL?.appendingPathComponent("networks.json")

        if let fileURL,
           let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode([NetworkProfile].self, from: data),
           !stored.isEmpty {
            self.values = stored
        } else {
            self.values = seed
        }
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
        persist()
    }

    func delete(id: UUID) {
        values.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(values)
            try data.write(to: fileURL, options: .atomic)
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

private struct EasyTierFFIFunctions {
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

/// Adapter for the C ABI already maintained in EasyTier's upstream repository.
/// It is dynamically loaded so the Swift app can still run in Demo mode when a
/// matching architecture-specific FFI library has not been packaged yet.
actor UpstreamCoreClient: EasyTierCoreClient {
    private let ffi: EasyTierFFIFunctions
    private let repository: NetworkProfileRepository
    private var coreRunning = false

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
        let resourcePath = Bundle.main.path(forResource: "libeasytier_ffi", ofType: "dylib")
        let currentPath = FileManager.default.currentDirectoryPath
        let candidates = [
            environment,
            bundlePath,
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
        var result: [NetworkProfile] = []

        for original in await repository.all() {
            var profile = original
            if runningNames.contains(profile.name) {
                profile.state = .running
                profile.lastError = nil
                let metrics = infos[profile.name] ?? [:]
                profile.connectedPeerCount = metrics["peerCount"] as? Int ?? 0
            } else {
                profile.state = .stopped
                profile.connectedPeerCount = 0
                profile.uploadBytesPerSecond = 0
                profile.downloadBytesPerSecond = 0
            }
            await repository.save(profile)
            result.append(profile)
        }

        coreRunning = !runningNames.isEmpty
        return result
    }

    func setNetworkEnabled(_ id: UUID, enabled: Bool) async throws {
        guard let profile = await repository.all().first(where: { $0.id == id }) else {
            throw CoreClientError.networkNotFound
        }

        var updated = profile
        updated.enabled = enabled
        if enabled {
            try run(profile)
            updated.state = .running
            coreRunning = true
        } else {
            try withCStringArray([profile.name]) { pointers, count in
                try check(ffi.deleteNetworks(pointers, count))
            }
            updated.state = .stopped
            updated.connectedPeerCount = 0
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

    private func validateConfigurationSync(_ toml: String) throws {
        guard !toml.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CoreClientError.invalidConfiguration("TOML 配置不能为空")
        }
        try toml.withCString { pointer in
            try check(ffi.parseConfig(pointer))
        }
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

    private func collectInfo() throws -> [String: [String: Any]] {
        var pairs = Array(repeating: FFIKeyValuePair(key: nil, value: nil), count: 128)
        let count = pairs.withUnsafeMutableBufferPointer { buffer in
            ffi.collectNetworkInfos(buffer.baseAddress.map { UnsafeMutableRawPointer($0) }, buffer.count)
        }
        try check(count)
        var result: [String: [String: Any]] = [:]
        for index in 0..<min(Int(count), pairs.count) {
            defer { freePair(pairs[index]) }
            guard let key = pairs[index].key, let value = pairs[index].value,
                  let data = String(cString: value).data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { continue }
            let peerCount = (object["peer_route_pairs"] as? [[String: Any]])?.count ?? 0
            result[String(cString: key)] = ["peerCount": peerCount]
        }
        return result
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
        networks[index] = profile

        if enabled && coreRunning {
            try await Task.sleep(nanoseconds: 220_000_000)
            var connected = networks[index]
            connected.state = .running
            connected.connectedPeerCount = 3
            connected.uploadBytesPerSecond = 128 * 1024
            connected.downloadBytesPerSecond = 640 * 1024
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
}

func makePreferredCoreClient() -> any EasyTierCoreClient {
    if let path = UpstreamCoreClient.discoveredLibraryPath(),
       let client = try? UpstreamCoreClient(libraryPath: path, seed: DemoCoreClient.seedProfiles) {
        return client
    }
    return DemoCoreClient()
}
