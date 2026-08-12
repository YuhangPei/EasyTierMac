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
    var id: UUID
    var name: String
    var hostname: String
    var networkSecret: String
    var virtualIPv4: String
    var usesDHCP: Bool
    var listenerURLs: [String]
    var mappedListenerURLs: [String]
    var peerURLs: [String]
    var exitNodes: [String]
    var routes: [String]
    var socks5Proxy: String
    var stunServers: [String]
    var stunServersV6: [String]
    var secureModeEnabled: Bool
    var mtu: Int
    var defaultProtocol: String
    var enableEncryption: Bool
    var enableIPv6: Bool
    var latencyFirst: Bool
    var enableExitNode: Bool
    var noTun: Bool
    var disableP2P: Bool
    var disableRelayData: Bool
    var enabled: Bool
    var state: NetworkState
    var connectedPeerCount: Int
    var uploadBytesPerSecond: Int
    var downloadBytesPerSecond: Int
    var lastError: String?
    var tomlConfiguration: String

    static let defaultListenerURLs = ["tcp://0.0.0.0:11010", "udp://0.0.0.0:11010"]

    var addressSummary: String {
        virtualIPv4.isEmpty ? "等待分配虚拟地址" : virtualIPv4
    }

    var generatedTOML: String {
        var lines = [
            "instance_name = \(Self.tomlString(name))",
            "instance_id = \(Self.tomlString(id.uuidString.lowercased()))",
            "dhcp = \(usesDHCP ? "true" : "false")",
        ]

        if !hostname.isEmpty { lines.append("hostname = \(Self.tomlString(hostname))") }
        if !usesDHCP, let address = virtualIPv4.split(separator: "/").first, !address.isEmpty {
            lines.append("ipv4 = \(Self.tomlString(String(address)))")
        }
        lines.append("listeners = \(Self.tomlArray(listenerURLs))")
        if !mappedListenerURLs.isEmpty { lines.append("mapped_listeners = \(Self.tomlArray(mappedListenerURLs))") }
        if !exitNodes.isEmpty { lines.append("exit_nodes = \(Self.tomlArray(exitNodes))") }
        if !routes.isEmpty { lines.append("routes = \(Self.tomlArray(routes))") }
        if !socks5Proxy.isEmpty { lines.append("socks5_proxy = \(Self.tomlString(socks5Proxy))") }
        if !stunServers.isEmpty { lines.append("stun_servers = \(Self.tomlArray(stunServers))") }
        if !stunServersV6.isEmpty { lines.append("stun_servers_v6 = \(Self.tomlArray(stunServersV6))") }

        lines += [
            "",
            "[network_identity]",
            "network_name = \(Self.tomlString(name))",
            "network_secret = \(Self.tomlString(networkSecret == "••••••••" ? "" : networkSecret))",
        ]

        for peer in peerURLs {
            lines += ["", "[[peer]]", "uri = \(Self.tomlString(peer))"]
        }
        if secureModeEnabled { lines += ["", "[secure_mode]", "enabled = true"] }

        lines += [
            "",
            "[flags]",
            "default_protocol = \(Self.tomlString(defaultProtocol))",
            "enable_encryption = \(enableEncryption ? "true" : "false")",
            "enable_ipv6 = \(enableIPv6 ? "true" : "false")",
            "latency_first = \(latencyFirst ? "true" : "false")",
            "enable_exit_node = \(enableExitNode ? "true" : "false")",
            "no_tun = \(noTun ? "true" : "false")",
            "disable_p2p = \(disableP2P ? "true" : "false")",
            "disable_relay_data = \(disableRelayData ? "true" : "false")",
            "mtu = \(mtu)",
        ]
        return lines.joined(separator: "\n") + "\n"
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, hostname, networkSecret, virtualIPv4, usesDHCP
        case listenerURLs, mappedListenerURLs, peerURLs, exitNodes, routes
        case socks5Proxy, stunServers, stunServersV6, secureModeEnabled, mtu
        case defaultProtocol, enableEncryption, enableIPv6, latencyFirst
        case enableExitNode, noTun, disableP2P, disableRelayData
        case enabled, state, connectedPeerCount, uploadBytesPerSecond
        case downloadBytesPerSecond, lastError, tomlConfiguration
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? "未命名网络"
        hostname = try values.decodeIfPresent(String.self, forKey: .hostname) ?? ""
        networkSecret = try values.decodeIfPresent(String.self, forKey: .networkSecret) ?? ""
        virtualIPv4 = try values.decodeIfPresent(String.self, forKey: .virtualIPv4) ?? ""
        usesDHCP = try values.decodeIfPresent(Bool.self, forKey: .usesDHCP) ?? true
        listenerURLs = try values.decodeIfPresent([String].self, forKey: .listenerURLs) ?? Self.defaultListenerURLs
        mappedListenerURLs = try values.decodeIfPresent([String].self, forKey: .mappedListenerURLs) ?? []
        peerURLs = try values.decodeIfPresent([String].self, forKey: .peerURLs) ?? []
        exitNodes = try values.decodeIfPresent([String].self, forKey: .exitNodes) ?? []
        routes = try values.decodeIfPresent([String].self, forKey: .routes) ?? []
        socks5Proxy = try values.decodeIfPresent(String.self, forKey: .socks5Proxy) ?? ""
        stunServers = try values.decodeIfPresent([String].self, forKey: .stunServers) ?? []
        stunServersV6 = try values.decodeIfPresent([String].self, forKey: .stunServersV6) ?? []
        secureModeEnabled = try values.decodeIfPresent(Bool.self, forKey: .secureModeEnabled) ?? false
        mtu = try values.decodeIfPresent(Int.self, forKey: .mtu) ?? 1380
        defaultProtocol = try values.decodeIfPresent(String.self, forKey: .defaultProtocol) ?? "tcp"
        enableEncryption = try values.decodeIfPresent(Bool.self, forKey: .enableEncryption) ?? true
        enableIPv6 = try values.decodeIfPresent(Bool.self, forKey: .enableIPv6) ?? true
        latencyFirst = try values.decodeIfPresent(Bool.self, forKey: .latencyFirst) ?? false
        enableExitNode = try values.decodeIfPresent(Bool.self, forKey: .enableExitNode) ?? false
        noTun = try values.decodeIfPresent(Bool.self, forKey: .noTun) ?? false
        disableP2P = try values.decodeIfPresent(Bool.self, forKey: .disableP2P) ?? false
        disableRelayData = try values.decodeIfPresent(Bool.self, forKey: .disableRelayData) ?? false
        enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        state = try values.decodeIfPresent(NetworkState.self, forKey: .state) ?? .stopped
        connectedPeerCount = try values.decodeIfPresent(Int.self, forKey: .connectedPeerCount) ?? 0
        uploadBytesPerSecond = try values.decodeIfPresent(Int.self, forKey: .uploadBytesPerSecond) ?? 0
        downloadBytesPerSecond = try values.decodeIfPresent(Int.self, forKey: .downloadBytesPerSecond) ?? 0
        lastError = try values.decodeIfPresent(String.self, forKey: .lastError)
        tomlConfiguration = try values.decodeIfPresent(String.self, forKey: .tomlConfiguration) ?? ""
    }

    init(
        id: UUID, name: String, hostname: String = "", networkSecret: String,
        virtualIPv4: String, usesDHCP: Bool,
        listenerURLs: [String] = NetworkProfile.defaultListenerURLs,
        mappedListenerURLs: [String] = [], peerURLs: [String], exitNodes: [String] = [],
        routes: [String] = [], socks5Proxy: String = "", stunServers: [String] = [],
        stunServersV6: [String] = [], secureModeEnabled: Bool = false, mtu: Int = 1380,
        defaultProtocol: String = "tcp", enableEncryption: Bool = true,
        enableIPv6: Bool = true, latencyFirst: Bool = false, enableExitNode: Bool = false,
        noTun: Bool = false, disableP2P: Bool = false, disableRelayData: Bool = false,
        enabled: Bool, state: NetworkState, connectedPeerCount: Int,
        uploadBytesPerSecond: Int, downloadBytesPerSecond: Int, lastError: String?,
        tomlConfiguration: String
    ) {
        self.id = id; self.name = name; self.hostname = hostname; self.networkSecret = networkSecret
        self.virtualIPv4 = virtualIPv4; self.usesDHCP = usesDHCP; self.listenerURLs = listenerURLs
        self.mappedListenerURLs = mappedListenerURLs; self.peerURLs = peerURLs; self.exitNodes = exitNodes
        self.routes = routes; self.socks5Proxy = socks5Proxy; self.stunServers = stunServers
        self.stunServersV6 = stunServersV6; self.secureModeEnabled = secureModeEnabled; self.mtu = mtu
        self.defaultProtocol = defaultProtocol; self.enableEncryption = enableEncryption
        self.enableIPv6 = enableIPv6; self.latencyFirst = latencyFirst; self.enableExitNode = enableExitNode
        self.noTun = noTun; self.disableP2P = disableP2P; self.disableRelayData = disableRelayData
        self.enabled = enabled; self.state = state; self.connectedPeerCount = connectedPeerCount
        self.uploadBytesPerSecond = uploadBytesPerSecond; self.downloadBytesPerSecond = downloadBytesPerSecond
        self.lastError = lastError; self.tomlConfiguration = tomlConfiguration
    }

    private static func tomlString(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private static func tomlArray(_ values: [String]) -> String {
        "[" + values.map(tomlString).joined(separator: ", ") + "]"
    }

    static func newDefault(name: String = "新网络") -> NetworkProfile {
        var profile = NetworkProfile(
            id: UUID(), name: name, networkSecret: "", virtualIPv4: "", usesDHCP: true,
            peerURLs: [], enabled: false, state: .stopped, connectedPeerCount: 0,
            uploadBytesPerSecond: 0, downloadBytesPerSecond: 0, lastError: nil, tomlConfiguration: ""
        )
        profile.tomlConfiguration = profile.generatedTOML
        return profile
    }

    static let preview: NetworkProfile = {
        var profile = NetworkProfile.newDefault(name: "家庭网络")
        profile.networkSecret = "demo-secret"
        profile.peerURLs = ["tcp://public.easytier.cn:11010"]
        profile.enabled = true; profile.state = .running; profile.connectedPeerCount = 3
        profile.uploadBytesPerSecond = 128 * 1024; profile.downloadBytesPerSecond = 640 * 1024
        profile.tomlConfiguration = profile.generatedTOML
        return profile
    }()

    static func imported(from toml: String) throws -> NetworkProfile {
        let document = try SimpleTOMLDocument(toml)
        var profile = NetworkProfile(
            id: document.string("instance_id").flatMap(UUID.init(uuidString:)) ?? UUID(),
            name: document.string("instance_name") ?? document.string("network_identity.network_name") ?? "导入网络",
            hostname: document.string("hostname") ?? "",
            networkSecret: document.string("network_identity.network_secret") ?? "",
            virtualIPv4: document.string("ipv4") ?? "", usesDHCP: document.bool("dhcp") ?? true,
            listenerURLs: document.strings("listeners").isEmpty ? Self.defaultListenerURLs : document.strings("listeners"),
            mappedListenerURLs: document.strings("mapped_listeners"),
            peerURLs: document.strings("peer.uri").isEmpty ? document.strings("peer") : document.strings("peer.uri"),
            exitNodes: document.strings("exit_nodes"), routes: document.strings("routes"),
            socks5Proxy: document.string("socks5_proxy") ?? "", stunServers: document.strings("stun_servers"),
            stunServersV6: document.strings("stun_servers_v6"), secureModeEnabled: document.bool("secure_mode.enabled") ?? false,
            mtu: document.int("flags.mtu") ?? 1380, defaultProtocol: document.string("flags.default_protocol") ?? "tcp",
            enableEncryption: document.bool("flags.enable_encryption") ?? true, enableIPv6: document.bool("flags.enable_ipv6") ?? true,
            latencyFirst: document.bool("flags.latency_first") ?? false, enableExitNode: document.bool("flags.enable_exit_node") ?? false,
            noTun: document.bool("flags.no_tun") ?? false, disableP2P: document.bool("flags.disable_p2p") ?? false,
            disableRelayData: document.bool("flags.disable_relay_data") ?? false, enabled: false, state: .stopped,
            connectedPeerCount: 0, uploadBytesPerSecond: 0, downloadBytesPerSecond: 0, lastError: nil, tomlConfiguration: ""
        )
        if !profile.usesDHCP && !profile.virtualIPv4.isEmpty && !profile.virtualIPv4.contains("/") { profile.virtualIPv4 += "/24" }
        profile.tomlConfiguration = profile.generatedTOML
        return profile
    }
}

private struct SimpleTOMLDocument {
    private var values: [String: String] = [:]
    private var arrays: [String: [String]] = [:]

    init(_ source: String) throws {
        var section = ""; var repeatedSection: String?; var pending = ""
        for rawLine in source.split(whereSeparator: \.isNewline).map(String.init) {
            let line = Self.stripComment(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if pending.isEmpty, line.hasPrefix("[["), line.hasSuffix("]]" ) {
                repeatedSection = String(line.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces)
                section = repeatedSection ?? ""; continue
            }
            if pending.isEmpty, line.hasPrefix("["), line.hasSuffix("]") {
                repeatedSection = nil; section = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces); continue
            }
            pending += (pending.isEmpty ? "" : " ") + line
            guard Self.isBalanced(pending) else { continue }
            guard let separator = Self.assignmentSeparator(in: pending) else { throw CoreClientError.invalidConfiguration("无法解析 TOML 行：\(pending)") }
            let key = String(pending[..<separator]).trimmingCharacters(in: .whitespaces)
            let rawValue = String(pending[pending.index(after: separator)...]).trimmingCharacters(in: .whitespaces)
            let fullKey = section.isEmpty ? key : "\(section).\(key)"
            if key == "uri", repeatedSection == "peer" { arrays["peer.uri", default: []].append(Self.unquote(rawValue)) }
            else if rawValue.hasPrefix("[") { arrays[fullKey] = Self.quotedStrings(rawValue) }
            else { values[fullKey] = Self.unquote(rawValue) }
            pending = ""
        }
        if !pending.isEmpty { throw CoreClientError.invalidConfiguration("TOML 配置末尾缺少完整值") }
    }

    func string(_ key: String) -> String? { values[key] }
    func strings(_ key: String) -> [String] { arrays[key] ?? [] }
    func bool(_ key: String) -> Bool? { values[key].flatMap { Bool($0.lowercased()) } }
    func int(_ key: String) -> Int? { values[key].flatMap(Int.init) }

    private static func stripComment(_ line: String) -> String {
        var quoted = false; var escaped = false
        for (index, character) in line.enumerated() {
            if character == "\\" && quoted { escaped.toggle(); continue }
            if character == "\"" && !escaped { quoted.toggle() }
            if character == "#" && !quoted { return String(line.prefix(index)) }
            escaped = false
        }
        return line
    }

    private static func assignmentSeparator(in line: String) -> String.Index? {
        var quoted = false; var escaped = false
        for index in line.indices {
            let character = line[index]
            if character == "\\" && quoted { escaped.toggle(); continue }
            if character == "\"" && !escaped { quoted.toggle() }
            if character == "=" && !quoted { return index }
            escaped = false
        }
        return nil
    }

    private static func isBalanced(_ value: String) -> Bool {
        var depth = 0; var quoted = false; var escaped = false
        for character in value {
            if character == "\\" && quoted { escaped.toggle(); continue }
            if character == "\"" && !escaped { quoted.toggle() }
            if !quoted { if character == "[" || character == "{" { depth += 1 }; if character == "]" || character == "}" { depth -= 1 } }
            escaped = false
        }
        return depth == 0 && !quoted
    }

    private static func unquote(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, trimmed.first == "\"", trimmed.last == "\"" else { return trimmed }
        return String(trimmed.dropFirst().dropLast()).replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
    }

    private static func quotedStrings(_ value: String) -> [String] {
        var result: [String] = []; var current = ""; var quoted = false; var escaped = false
        for character in value {
            if quoted {
                if character == "\\" && !escaped { escaped = true; continue }
                if character == "\"" && !escaped { result.append(current); current = ""; quoted = false } else { current.append(character) }
                escaped = false
            } else if character == "\"" { quoted = true }
        }
        return result
    }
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
