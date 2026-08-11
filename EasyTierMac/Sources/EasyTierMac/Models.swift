import Foundation

enum NavigationItem: Hashable, Identifiable {
    case overview
    case networks
    case diagnostics
    case logs
    case settings
    case network(UUID)

    var id: String {
        switch self {
        case .overview: "overview"
        case .networks: "networks"
        case .diagnostics: "diagnostics"
        case .logs: "logs"
        case .settings: "settings"
        case .network(let id): "network-\(id.uuidString)"
        }
    }
}

enum CoreState: String, CaseIterable, Codable, Sendable {
    case stopped
    case starting
    case running
    case stopping
    case degraded
    case permissionRequired
    case failed

    var title: String {
        switch self {
        case .stopped: "已停止"
        case .starting: "启动中"
        case .running: "运行中"
        case .stopping: "停止中"
        case .degraded: "部分运行"
        case .permissionRequired: "需要权限"
        case .failed: "连接失败"
        }
    }

    var icon: String {
        switch self {
        case .stopped: "network.slash"
        case .starting, .stopping: "hourglass"
        case .running: "network"
        case .degraded: "exclamationmark.triangle"
        case .permissionRequired: "lock.trianglebadge.exclamationmark"
        case .failed: "xmark.octagon"
        }
    }

    var tint: String {
        switch self {
        case .running: "green"
        case .starting, .stopping, .degraded: "orange"
        case .permissionRequired, .failed: "red"
        case .stopped: "secondary"
        }
    }
}

enum NetworkState: String, Codable, Sendable {
    case stopped
    case connecting
    case running
    case error

    var title: String {
        switch self {
        case .stopped: "已停止"
        case .connecting: "连接中"
        case .running: "运行中"
        case .error: "配置错误"
        }
    }

    var icon: String {
        switch self {
        case .stopped: "pause.circle"
        case .connecting: "arrow.triangle.2.circlepath"
        case .running: "checkmark.circle.fill"
        case .error: "exclamationmark.circle.fill"
        }
    }
}

struct NetworkProfile: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var networkSecret: String
    var virtualIPv4: String
    var usesDHCP: Bool
    var peerURLs: [String]
    var enabled: Bool
    var state: NetworkState
    var connectedPeerCount: Int
    var uploadBytesPerSecond: Int
    var downloadBytesPerSecond: Int
    var lastError: String?
    var tomlConfiguration: String

    var addressSummary: String {
        virtualIPv4.isEmpty ? "等待分配虚拟地址" : virtualIPv4
    }

    var generatedTOML: String {
        var lines = [
            "instance_name = \(Self.tomlString(name))",
            "instance_id = \(Self.tomlString(id.uuidString.lowercased()))",
            "dhcp = \(usesDHCP ? "true" : "false")",
            "listeners = [\"tcp://0.0.0.0:11010\", \"udp://0.0.0.0:11010\"]",
            "",
            "[network_identity]",
            "network_name = \(Self.tomlString(name))",
            "network_secret = \(Self.tomlString(networkSecret == "••••••••" ? "" : networkSecret))",
        ]

        if !usesDHCP, let address = virtualIPv4.split(separator: "/").first, !address.isEmpty {
            lines.insert("ipv4 = \(Self.tomlString(String(address)))", at: 2)
        }

        if !peerURLs.isEmpty {
            lines.append("")
            lines.append("peer = [")
            lines.append(contentsOf: peerURLs.map { "  { uri = \(Self.tomlString($0)) }," })
            lines.append("]")
        }

        return lines.joined(separator: "\n") + "\n"
    }

    private static func tomlString(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    static func newDefault(name: String = "新网络") -> NetworkProfile {
        let profile = NetworkProfile(
            id: UUID(),
            name: name,
            networkSecret: "",
            virtualIPv4: "",
            usesDHCP: true,
            peerURLs: [],
            enabled: false,
            state: .stopped,
            connectedPeerCount: 0,
            uploadBytesPerSecond: 0,
            downloadBytesPerSecond: 0,
            lastError: nil,
            tomlConfiguration: ""
        )
        var copy = profile
        copy.tomlConfiguration = copy.generatedTOML
        return copy
    }

    private static func sampleTOML(id: UUID, name: String, secret: String, peers: [String]) -> String {
        var profile = NetworkProfile(
            id: id,
            name: name,
            networkSecret: secret,
            virtualIPv4: "",
            usesDHCP: true,
            peerURLs: peers,
            enabled: true,
            state: .running,
            connectedPeerCount: 0,
            uploadBytesPerSecond: 0,
            downloadBytesPerSecond: 0,
            lastError: nil,
            tomlConfiguration: ""
        )
        profile.tomlConfiguration = profile.generatedTOML
        return profile.tomlConfiguration
    }

    static let preview = NetworkProfile(
        id: UUID(uuidString: "A7D2EE3F-FA2C-4A0E-9CB6-916F5C1E9C21")!,
        name: "家庭网络",
        networkSecret: "••••••••",
        virtualIPv4: "10.126.126.2/24",
        usesDHCP: true,
        peerURLs: ["tcp://public.easytier.cn:11010"],
        enabled: true,
        state: .running,
        connectedPeerCount: 3,
        uploadBytesPerSecond: 128 * 1024,
        downloadBytesPerSecond: 640 * 1024,
        lastError: nil,
        tomlConfiguration: sampleTOML(
            id: UUID(uuidString: "A7D2EE3F-FA2C-4A0E-9CB6-916F5C1E9C21")!,
            name: "家庭网络",
            secret: "demo-secret",
            peers: ["tcp://public.easytier.cn:11010"]
        )
    )
}

struct ActivityItem: Identifiable, Hashable, Sendable {
    let id = UUID()
    let title: String
    let detail: String
    let date: Date
    let isError: Bool
}

struct NetworkSummary: Sendable {
    let connectedPeers: Int
    let uploadBytesPerSecond: Int
    let downloadBytesPerSecond: Int
}
