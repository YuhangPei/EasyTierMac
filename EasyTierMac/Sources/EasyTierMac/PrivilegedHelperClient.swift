import Darwin
import Foundation

struct HelperNetworkConfiguration: Codable, Sendable {
    let name: String
    let toml: String
}

struct HelperRequest: Codable, Sendable {
    let command: String
    let networks: [HelperNetworkConfiguration]
    let level: String?

    init(command: String, networks: [HelperNetworkConfiguration] = [], level: String? = nil) {
        self.command = command
        self.networks = networks
        self.level = level
    }
}

struct HelperPeerStatus: Codable, Sendable {
    let id: String
    let peerID: UInt64
    let hostname: String
    let virtualIPv4: String
    let version: String
    let copyableIP: String
    let routeCost: Int
    let connectionType: String
    let latencyMilliseconds: Double?
    let lossRate: Double?
    let transmittedBytes: UInt64
    let receivedBytes: UInt64
}

struct HelperNetworkStatus: Codable, Sendable {
    let name: String
    let running: Bool
    let errorMessage: String?
    let virtualIPv4: String
    let nodeVersion: String
    let deviceName: String
    let peers: [HelperPeerStatus]
    let transmittedBytes: UInt64
    let receivedBytes: UInt64
}

struct HelperResponse: Codable, Sendable {
    let protocolVersion: Int?
    let ok: Bool
    let running: Bool
    let error: String?
    let networks: [HelperNetworkStatus]
}

struct HelperSocketClient: Sendable {
    static let label = "cn.easytier.EasyTierMac.Helper"
    static let socketPath = "/tmp/easytiermac-\(getuid()).sock"

    static func request(_ request: HelperRequest) throws -> HelperResponse {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw CoreClientError.helperUnavailable(lastError()) }
        defer { close(descriptor) }
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        _ = withUnsafePointer(to: &timeout) {
            setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, $0, socklen_t(MemoryLayout<timeval>.size))
        }
        _ = withUnsafePointer(to: &timeout) {
            setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, $0, socklen_t(MemoryLayout<timeval>.size))
        }

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let pathLength = MemoryLayout.size(ofValue: address.sun_path)
        guard socketPath.utf8.count < pathLength else {
            throw CoreClientError.helperProtocol("helper socket 路径过长")
        }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            socketPath.utf8.withContiguousStorageIfAvailable { bytes in
                buffer.copyBytes(from: bytes)
            }
        }

        let addressLength = socklen_t(MemoryLayout<sockaddr_un>.size)
        let connected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(descriptor, $0, addressLength)
            }
        }
        guard connected == 0 else {
            if FileManager.default.fileExists(atPath: daemonPath) {
                throw CoreClientError.helperUnavailable(lastError())
            }
            throw CoreClientError.helperNotInstalled
        }

        var payload = try JSONEncoder().encode(request)
        payload.append(10)
        try writeAll(payload, to: descriptor)
        let responseData = try readLine(from: descriptor)
        do {
            return try JSONDecoder().decode(HelperResponse.self, from: responseData)
        } catch {
            throw CoreClientError.helperProtocol("helper 返回了无法识别的数据：\(error.localizedDescription)")
        }
    }

    static func ping() -> Bool {
        guard let response = try? request(HelperRequest(command: "status")) else { return false }
        return response.ok && response.protocolVersion == 5
    }

    private static var daemonPath: String {
        "/Library/LaunchDaemons/\(label).plist"
    }

    private static func writeAll(_ data: Data, to descriptor: Int32) throws {
        try data.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            var offset = 0
            while offset < bytes.count {
                let count = Darwin.write(descriptor, base.advanced(by: offset), bytes.count - offset)
                guard count > 0 else { throw CoreClientError.helperUnavailable(lastError()) }
                offset += count
            }
        }
    }

    private static func readLine(from descriptor: Int32) throws -> Data {
        var result = Data()
        var byte: UInt8 = 0
        while result.count < 8 * 1024 * 1024 {
            let count = Darwin.read(descriptor, &byte, 1)
            if count == 0 { break }
            guard count > 0 else { throw CoreClientError.helperUnavailable(lastError()) }
            if byte == 10 { return result }
            result.append(byte)
        }
        guard !result.isEmpty else { throw CoreClientError.helperProtocol("helper 未返回数据") }
        return result
    }

    private static func lastError() -> String {
        String(cString: strerror(errno))
    }
}

actor PrivilegedHelperCoreClient: EasyTierCoreClient {
    private let repository: NetworkProfileRepository
    private var coreRunning = false
    private var hasCheckedHelper = false
    private var previousTraffic: [String: (date: Date, tx: UInt64, rx: UInt64)] = [:]

    init(seed: [NetworkProfile]) {
        repository = NetworkProfileRepository(seed: seed)
    }

    func startCore() async throws {
        let configurations = await enabledConfigurations()
        let response = try Self.send(HelperRequest(command: "start", networks: configurations))
        guard response.ok else { throw CoreClientError.helperUnavailable(response.error ?? "helper 启动核心失败") }
        coreRunning = response.running
        hasCheckedHelper = true
    }

    func stopCore() async throws {
        let response = try Self.send(HelperRequest(command: "stop"))
        guard response.ok else { throw CoreClientError.helperUnavailable(response.error ?? "helper 停止核心失败") }
        coreRunning = false
        hasCheckedHelper = true
        for profile in await repository.all() {
            var stopped = profile
            stopped.state = .stopped
            stopped.connectedPeerCount = 0
            stopped.peers = []
            stopped.uploadBytesPerSecond = 0
            stopped.downloadBytesPerSecond = 0
            await repository.save(stopped)
        }
    }

    func isCoreRunning() async -> Bool {
        if hasCheckedHelper { return coreRunning }
        guard let response = try? Self.send(HelperRequest(command: "status")), response.ok else {
            coreRunning = false
            hasCheckedHelper = true
            return false
        }
        coreRunning = response.running
        hasCheckedHelper = true
        return response.running
    }

    func listNetworks() async throws -> [NetworkProfile] {
        let stored = await repository.all()
        if hasCheckedHelper && !coreRunning {
            return stored.map { stopped($0) }
        }
        guard let response = try? Self.send(HelperRequest(command: "status")) else {
            hasCheckedHelper = true
            return stored.map { stopped($0) }
        }
        guard response.ok else {
            throw CoreClientError.helperUnavailable(response.error ?? "无法读取 helper 状态")
        }
        coreRunning = response.running
        hasCheckedHelper = true
        let statusByName = Dictionary(uniqueKeysWithValues: response.networks.map { ($0.name, $0) })
        var result: [NetworkProfile] = []
        for original in stored {
            var profile = original
            guard let status = statusByName[profile.name] else {
                result.append(stopped(profile))
                continue
            }
            profile.state = status.errorMessage == nil && status.running ? .running : (status.errorMessage == nil ? .stopped : .error)
            profile.lastError = status.errorMessage
            if !status.virtualIPv4.isEmpty { profile.virtualIPv4 = status.virtualIPv4 }
            profile.nodeVersion = status.nodeVersion
            profile.deviceName = status.deviceName
            profile.peers = status.peers.map {
                ConnectedPeer(
                    id: $0.id, peerID: $0.peerID, hostname: $0.hostname, virtualIPv4: $0.virtualIPv4,
                    version: $0.version, copyableIP: $0.copyableIP, routeCost: $0.routeCost,
                    connectionType: $0.connectionType, latencyMilliseconds: $0.latencyMilliseconds,
                    lossRate: $0.lossRate, transmittedBytes: $0.transmittedBytes, receivedBytes: $0.receivedBytes
                )
            }
            profile.connectedPeerCount = profile.peers.count
            let now = Date()
            if let previous = previousTraffic[profile.name] {
                let elapsed = max(now.timeIntervalSince(previous.date), 0.5)
                profile.uploadBytesPerSecond = Int(Double(status.transmittedBytes &- previous.tx) / elapsed)
                profile.downloadBytesPerSecond = Int(Double(status.receivedBytes &- previous.rx) / elapsed)
            }
            previousTraffic[profile.name] = (now, status.transmittedBytes, status.receivedBytes)
            profile.trafficHistory.append(TrafficSample(uploadBytesPerSecond: profile.uploadBytesPerSecond, downloadBytesPerSecond: profile.downloadBytesPerSecond))
            profile.trafficHistory = Array(profile.trafficHistory.suffix(60))
            await repository.save(profile)
            result.append(profile)
        }
        return result
    }

    func setNetworkEnabled(_ id: UUID, enabled: Bool) async throws {
        guard var profile = await repository.all().first(where: { $0.id == id }) else { throw CoreClientError.networkNotFound }
        profile.enabled = enabled
        await repository.save(profile)
        if await isCoreRunning() {
            try await restartEnabledNetworks()
        }
    }

    func refreshNetwork(_ id: UUID) async throws -> NetworkProfile {
        _ = try await listNetworks()
        guard let profile = await repository.all().first(where: { $0.id == id }) else { throw CoreClientError.networkNotFound }
        return profile
    }

    func saveNetwork(_ network: NetworkProfile) async throws {
        try await validateConfiguration(network.tomlConfiguration.isEmpty ? network.generatedTOML : network.tomlConfiguration)
        await repository.save(network)
        if await isCoreRunning() { try await restartEnabledNetworks() }
    }

    func deleteNetwork(_ id: UUID) async throws {
        guard await repository.all().contains(where: { $0.id == id }) else { throw CoreClientError.networkNotFound }
        await repository.delete(id: id)
        if await isCoreRunning() { try await restartEnabledNetworks() }
    }

    func validateConfiguration(_ toml: String) async throws {
        guard !toml.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw CoreClientError.invalidConfiguration("TOML 配置不能为空") }
    }

    func setLogLevel(_ level: LogLevel) async throws {
        guard await isCoreRunning() else { return }
        let response = try Self.send(HelperRequest(command: "set_log_level", level: level.rawValue))
        guard response.ok else { throw CoreClientError.helperUnavailable(response.error ?? "无法设置日志等级") }
    }

    private func restartEnabledNetworks() async throws {
        let response = try Self.send(HelperRequest(command: "restart", networks: await enabledConfigurations()))
        guard response.ok else { throw CoreClientError.helperUnavailable(response.error ?? "无法应用网络配置") }
        coreRunning = response.running
        hasCheckedHelper = true
    }

    private func enabledConfigurations() async -> [HelperNetworkConfiguration] {
        await repository.all().filter(\.enabled).map {
            HelperNetworkConfiguration(name: $0.name, toml: $0.tomlConfiguration.isEmpty ? $0.generatedTOML : $0.tomlConfiguration)
        }
    }

    private func stopped(_ profile: NetworkProfile) -> NetworkProfile {
        var result = profile
        result.state = .stopped
        result.connectedPeerCount = 0
        result.peers = []
        result.uploadBytesPerSecond = 0
        result.downloadBytesPerSecond = 0
        return result
    }

    private static func send(_ request: HelperRequest) throws -> HelperResponse {
        try HelperSocketClient.request(request)
    }
}

@MainActor
@Observable
final class PrivilegedHelperController {
    private(set) var isInstalled = false
    private(set) var isRunning = false
    private(set) var lastError: String?

    var statusTitle: String {
        if isInstalled && isRunning { return "已安装并可用" }
        if isInstalled { return "已安装，等待 launchd 按需启动" }
        return "未安装"
    }

    func load() async {
        let filesInstalled = PrivilegedHelperInstallationService.isInstalled
        let responding = await Task.detached(priority: .utility) { HelperSocketClient.ping() }.value
        isInstalled = filesInstalled && responding
        isRunning = responding
    }

    func refresh() async {
        if !PrivilegedHelperInstallationService.isInstalled {
            isInstalled = false
            isRunning = false
        }
    }

    func install() async throws {
        try await PrivilegedHelperInstallationService.install()
        await load()
        guard isInstalled else {
            throw CoreClientError.helperUnavailable("安装完成，但 launchd helper 没有响应；请重新检测或重启 App")
        }
    }

    func uninstall() async throws {
        try await PrivilegedHelperInstallationService.uninstall()
        await load()
        guard !isInstalled else {
            throw CoreClientError.helperUnavailable("卸载命令已完成，但系统 helper 仍然存在；请重新检测")
        }
    }
}
