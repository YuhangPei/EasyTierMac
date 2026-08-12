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

enum TunCapabilityStatus: Equatable, Sendable {
    case notRequired
    case ready
    case helperNotInstalled
    case permissionDenied
    case failed(String)

    var title: String {
        switch self {
        case .notRequired: "当前网络不需要 TUN"
        case .ready: "网络支持已就绪"
        case .helperNotInstalled: "需要安装系统网络组件"
        case .permissionDenied: "需要网络权限"
        case .failed: "网络支持检测失败"
        }
    }

    var detail: String {
        switch self {
        case .notRequired: "所有启用的网络都使用无网卡模式。"
        case .ready: "EasyTier 可以创建并配置虚拟网络接口。"
        case .helperNotInstalled: "EasyTier 将安装一个按需启动的系统 helper。它只在网络运行时工作，主 App 不以 root 权限运行。"
        case .permissionDenied: "当前进程没有配置 macOS 虚拟网卡和路由的权限。"
        case .failed(let message): message
        }
    }

    var needsAction: Bool {
        switch self {
        case .notRequired, .ready: false
        case .helperNotInstalled, .permissionDenied, .failed: true
        }
    }
}

enum LogLevel: String, CaseIterable, Codable, Sendable {
    case off
    case warn
    case info
    case debug
    case trace

    var title: String {
        switch self {
        case .off: "关闭"
        case .warn: "警告"
        case .info: "信息"
        case .debug: "调试"
        case .trace: "详细"
        }
    }

    var rank: Int {
        switch self {
        case .off: 0
        case .warn: 1
        case .info: 2
        case .debug: 3
        case .trace: 4
        }
    }
}

struct LogEntry: Identifiable, Hashable, Sendable {
    let id: UUID
    let date: Date
    let level: LogLevel
    let message: String
    let source: String

    init(id: UUID = UUID(), date: Date = Date(), level: LogLevel, message: String, source: String = "EasyTierMac") {
        self.id = id
        self.date = date
        self.level = level
        self.message = message
        self.source = source
    }
}

struct ConnectedPeer: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var peerID: UInt64
    var hostname: String
    var virtualIPv4: String
    var version: String
    var copyableIP: String
    var routeCost: Int
    var connectionType: String
    var latencyMilliseconds: Double?
    var lossRate: Double?
    var transmittedBytes: UInt64
    var receivedBytes: UInt64

    var displayName: String {
        if !hostname.isEmpty { return hostname }
        if !virtualIPv4.isEmpty { return virtualIPv4 }
        return "节点 \(peerID)"
    }

    var address: String {
        if !virtualIPv4.isEmpty { return virtualIPv4 }
        return copyableIP
    }

    var healthTitle: String {
        if let lossRate, lossRate >= 0.5 { return "丢包严重" }
        if let latencyMilliseconds, latencyMilliseconds >= 500 { return "高延迟" }
        return "已连接"
    }

    init(
        id: String = UUID().uuidString,
        peerID: UInt64 = 0,
        hostname: String = "",
        virtualIPv4: String = "",
        version: String = "",
        copyableIP: String = "",
        routeCost: Int = 0,
        connectionType: String = "未知",
        latencyMilliseconds: Double? = nil,
        lossRate: Double? = nil,
        transmittedBytes: UInt64 = 0,
        receivedBytes: UInt64 = 0
    ) {
        self.id = id
        self.peerID = peerID
        self.hostname = hostname
        self.virtualIPv4 = virtualIPv4
        self.version = version
        self.copyableIP = copyableIP
        self.routeCost = routeCost
        self.connectionType = connectionType
        self.latencyMilliseconds = latencyMilliseconds
        self.lossRate = lossRate
        self.transmittedBytes = transmittedBytes
        self.receivedBytes = receivedBytes
    }
}

struct TrafficSample: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let date: Date
    let uploadBytesPerSecond: Int
    let downloadBytesPerSecond: Int

    init(id: UUID = UUID(), date: Date = Date(), uploadBytesPerSecond: Int, downloadBytesPerSecond: Int) {
        self.id = id
        self.date = date
        self.uploadBytesPerSecond = uploadBytesPerSecond
        self.downloadBytesPerSecond = downloadBytesPerSecond
    }
}

struct NetworkFeatureFlags: Codable, Hashable, Sendable {
    var disableIPv6 = false
    var ipv6PublicAddressAuto = false
    var useSmoltcp = false
    var enableKCPProxy = false
    var disableKCPInput = false
    var enableQUICProxy = false
    var disableQUICInput = false
    var p2pOnly = false
    var lazyP2P = false
    var bindDevice = true
    var relayAllPeerRPC = false
    var needP2P = false
    var multiThread = true
    var proxyForwardBySystem = false
    var disableTCPHolePunching = false
    var disableUDPHolePunching = false
    var disableUPnP = false
    var enableUDPBroadcastRelay = false
    var disableSymmetricHolePunching = false
    var enableMagicDNS = false
    var enablePrivateMode = false
}

struct PortForwardRule: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var proto: String
    var bindIP: String
    var bindPort: Int
    var destinationIP: String
    var destinationPort: Int

    init(id: UUID = UUID(), proto: String = "tcp", bindIP: String = "0.0.0.0", bindPort: Int = 0, destinationIP: String = "", destinationPort: Int = 0) {
        self.id = id
        self.proto = proto
        self.bindIP = bindIP
        self.bindPort = bindPort
        self.destinationIP = destinationIP
        self.destinationPort = destinationPort
    }
}

struct NetworkProfile: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var name: String
    var hostname: String
    var networkSecret: String
    var credentialFile: String
    var virtualIPv4: String
    var networkLength: Int
    var usesDHCP: Bool
    var devName: String
    var publicServerURL: String
    var networkingMethod: String
    var listenerURLs: [String]
    var mappedListenerURLs: [String]
    var peerURLs: [String]
    var proxyCIDRs: [String]
    var exitNodes: [String]
    var routes: [String]
    var manualRoutesEnabled: Bool
    var socks5Proxy: String
    var socks5Enabled: Bool
    var socks5Port: Int
    var stunServers: [String]
    var stunServersV6: [String]
    var vpnPortalEnabled: Bool
    var vpnPortalListenPort: Int
    var vpnPortalClientNetworkAddress: String
    var vpnPortalClientNetworkLength: Int
    var relayNetworkWhitelistEnabled: Bool
    var relayNetworkWhitelist: [String]
    var instanceReceiveBPSLimit: String
    var featureFlags: NetworkFeatureFlags
    var portForwards: [PortForwardRule]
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
    var peers: [ConnectedPeer]
    var trafficHistory: [TrafficSample]
    var nodeVersion: String
    var deviceName: String
    var lastError: String?
    var tomlConfiguration: String

    static let defaultListenerURLs = ["tcp://0.0.0.0:11010", "udp://0.0.0.0:11010", "wg://0.0.0.0:11011"]

    var addressSummary: String {
        virtualIPv4.isEmpty ? "等待分配虚拟地址" : virtualIPv4
    }

    /// The upstream option is a SOCKS5 server portal. Keep the original URL
    /// for imported profiles, but expose the effective endpoint explicitly.
    var socks5Host: String {
        guard !socks5Proxy.isEmpty else { return "0.0.0.0" }
        let value = socks5Proxy.contains("://") ? socks5Proxy : "socks5://\(socks5Proxy)"
        return URL(string: value)?.host ?? "0.0.0.0"
    }

    var socks5BindEndpoint: String {
        "\(socks5Host):\(socks5Port)"
    }

    /// 0.0.0.0 is a bind address, not an address applications should dial.
    var socks5Endpoint: String {
        "\(socks5Host == "0.0.0.0" ? "127.0.0.1" : socks5Host):\(socks5Port)"
    }

    var socks5URL: String {
        "socks5://\(socks5BindEndpoint)"
    }

    var generatedTOML: String {
        var lines = [
            "instance_name = \(Self.tomlString(name))",
            "instance_id = \(Self.tomlString(id.uuidString.lowercased()))",
            "dhcp = \(usesDHCP ? "true" : "false")",
        ]

        if !hostname.isEmpty { lines.append("hostname = \(Self.tomlString(hostname))") }
        if !credentialFile.isEmpty { lines.append("credential_file = \(Self.tomlString(credentialFile))") }
        if featureFlags.ipv6PublicAddressAuto { lines.append("ipv6_public_addr_auto = true") }
        if !usesDHCP, let address = virtualIPv4.split(separator: "/").first, !address.isEmpty {
            lines.append("ipv4 = \(Self.tomlString(String(address)))")
        }
        lines.append("listeners = \(Self.tomlArray(listenerURLs))")
        if !mappedListenerURLs.isEmpty { lines.append("mapped_listeners = \(Self.tomlArray(mappedListenerURLs))") }
        if !proxyCIDRs.isEmpty {
            for cidr in proxyCIDRs {
                lines += ["", "[[proxy_network]]", "cidr = \(Self.tomlString(cidr))"]
            }
        }
        if !exitNodes.isEmpty { lines.append("exit_nodes = \(Self.tomlArray(exitNodes))") }
        if manualRoutesEnabled && !routes.isEmpty { lines.append("routes = \(Self.tomlArray(routes))") }
        if socks5Enabled { lines.append("socks5_proxy = \(Self.tomlString(socks5URL))") }
        if !stunServers.isEmpty { lines.append("stun_servers = \(Self.tomlArray(stunServers))") }
        if !stunServersV6.isEmpty { lines.append("stun_servers_v6 = \(Self.tomlArray(stunServersV6))") }
        if vpnPortalEnabled {
            lines += [
                "",
                "[vpn_portal_config]",
                "client_cidr = \(Self.tomlString("\(vpnPortalClientNetworkAddress)/\(vpnPortalClientNetworkLength)"))",
                "wireguard_listen = \(Self.tomlString("0.0.0.0:\(vpnPortalListenPort)"))",
            ]
        }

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

        for forward in portForwards where !forward.destinationIP.isEmpty && forward.bindPort > 0 && forward.destinationPort > 0 {
            lines += [
                "", "[[port_forward]]",
                "bind_addr = \(Self.tomlString("\(forward.bindIP):\(forward.bindPort)"))",
                "dst_addr = \(Self.tomlString("\(forward.destinationIP):\(forward.destinationPort)"))",
                "proto = \(Self.tomlString(forward.proto))",
            ]
        }

        lines += [
            "",
            "[flags]",
            "default_protocol = \(Self.tomlString(defaultProtocol))",
            "dev_name = \(Self.tomlString(devName))",
            "enable_encryption = \(enableEncryption ? "true" : "false")",
            "enable_ipv6 = \((enableIPv6 && !featureFlags.disableIPv6) ? "true" : "false")",
            "latency_first = \(latencyFirst ? "true" : "false")",
            "enable_exit_node = \(enableExitNode ? "true" : "false")",
            "no_tun = \(noTun ? "true" : "false")",
            "disable_p2p = \(disableP2P ? "true" : "false")",
            "disable_relay_data = \(disableRelayData ? "true" : "false")",
            "mtu = \(mtu)",
            "use_smoltcp = \(featureFlags.useSmoltcp ? "true" : "false")",
            "enable_kcp_proxy = \(featureFlags.enableKCPProxy ? "true" : "false")",
            "disable_kcp_input = \(featureFlags.disableKCPInput ? "true" : "false")",
            "enable_quic_proxy = \(featureFlags.enableQUICProxy ? "true" : "false")",
            "disable_quic_input = \(featureFlags.disableQUICInput ? "true" : "false")",
            "p2p_only = \(featureFlags.p2pOnly ? "true" : "false")",
            "lazy_p2p = \(featureFlags.lazyP2P ? "true" : "false")",
            "bind_device = \(featureFlags.bindDevice ? "true" : "false")",
            "relay_all_peer_rpc = \(featureFlags.relayAllPeerRPC ? "true" : "false")",
            "need_p2p = \(featureFlags.needP2P ? "true" : "false")",
            "multi_thread = \(featureFlags.multiThread ? "true" : "false")",
            "proxy_forward_by_system = \(featureFlags.proxyForwardBySystem ? "true" : "false")",
            "disable_tcp_hole_punching = \(featureFlags.disableTCPHolePunching ? "true" : "false")",
            "disable_udp_hole_punching = \(featureFlags.disableUDPHolePunching ? "true" : "false")",
            "disable_upnp = \(featureFlags.disableUPnP ? "true" : "false")",
            "enable_udp_broadcast_relay = \(featureFlags.enableUDPBroadcastRelay ? "true" : "false")",
            "disable_sym_hole_punching = \(featureFlags.disableSymmetricHolePunching ? "true" : "false")",
            "accept_dns = \(featureFlags.enableMagicDNS ? "true" : "false")",
            "private_mode = \(featureFlags.enablePrivateMode ? "true" : "false")",
        ]
        if relayNetworkWhitelistEnabled { lines.append("relay_network_whitelist = \(Self.tomlString(relayNetworkWhitelist.joined(separator: " ")))" ) }
        if !instanceReceiveBPSLimit.isEmpty { lines.append("instance_recv_bps_limit = \(instanceReceiveBPSLimit)") }
        return lines.joined(separator: "\n") + "\n"
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, hostname, networkSecret, credentialFile, virtualIPv4, networkLength, usesDHCP
        case devName, publicServerURL, networkingMethod, listenerURLs, mappedListenerURLs, peerURLs, proxyCIDRs
        case exitNodes, routes, manualRoutesEnabled, socks5Proxy, socks5Enabled, socks5Port
        case stunServers, stunServersV6, vpnPortalEnabled, vpnPortalListenPort
        case vpnPortalClientNetworkAddress, vpnPortalClientNetworkLength
        case relayNetworkWhitelistEnabled, relayNetworkWhitelist, instanceReceiveBPSLimit
        case featureFlags, portForwards, secureModeEnabled, mtu
        case defaultProtocol, enableEncryption, enableIPv6, latencyFirst
        case enableExitNode, noTun, disableP2P, disableRelayData
        case enabled, state, connectedPeerCount, uploadBytesPerSecond
        case downloadBytesPerSecond, peers, trafficHistory, nodeVersion, deviceName
        case lastError, tomlConfiguration
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? "未命名网络"
        hostname = try values.decodeIfPresent(String.self, forKey: .hostname) ?? ""
        networkSecret = try values.decodeIfPresent(String.self, forKey: .networkSecret) ?? ""
        credentialFile = try values.decodeIfPresent(String.self, forKey: .credentialFile) ?? ""
        virtualIPv4 = try values.decodeIfPresent(String.self, forKey: .virtualIPv4) ?? ""
        networkLength = try values.decodeIfPresent(Int.self, forKey: .networkLength) ?? 24
        usesDHCP = try values.decodeIfPresent(Bool.self, forKey: .usesDHCP) ?? true
        devName = try values.decodeIfPresent(String.self, forKey: .devName) ?? ""
        publicServerURL = try values.decodeIfPresent(String.self, forKey: .publicServerURL) ?? ""
        networkingMethod = try values.decodeIfPresent(String.self, forKey: .networkingMethod) ?? "manual"
        listenerURLs = try values.decodeIfPresent([String].self, forKey: .listenerURLs) ?? Self.defaultListenerURLs
        mappedListenerURLs = try values.decodeIfPresent([String].self, forKey: .mappedListenerURLs) ?? []
        peerURLs = try values.decodeIfPresent([String].self, forKey: .peerURLs) ?? []
        proxyCIDRs = try values.decodeIfPresent([String].self, forKey: .proxyCIDRs) ?? []
        exitNodes = try values.decodeIfPresent([String].self, forKey: .exitNodes) ?? []
        routes = try values.decodeIfPresent([String].self, forKey: .routes) ?? []
        manualRoutesEnabled = try values.decodeIfPresent(Bool.self, forKey: .manualRoutesEnabled) ?? false
        socks5Proxy = try values.decodeIfPresent(String.self, forKey: .socks5Proxy) ?? ""
        socks5Enabled = try values.decodeIfPresent(Bool.self, forKey: .socks5Enabled) ?? false
        socks5Port = try values.decodeIfPresent(Int.self, forKey: .socks5Port) ?? 1080
        stunServers = try values.decodeIfPresent([String].self, forKey: .stunServers) ?? []
        stunServersV6 = try values.decodeIfPresent([String].self, forKey: .stunServersV6) ?? []
        vpnPortalEnabled = try values.decodeIfPresent(Bool.self, forKey: .vpnPortalEnabled) ?? false
        vpnPortalListenPort = try values.decodeIfPresent(Int.self, forKey: .vpnPortalListenPort) ?? 22022
        vpnPortalClientNetworkAddress = try values.decodeIfPresent(String.self, forKey: .vpnPortalClientNetworkAddress) ?? ""
        vpnPortalClientNetworkLength = try values.decodeIfPresent(Int.self, forKey: .vpnPortalClientNetworkLength) ?? 24
        relayNetworkWhitelistEnabled = try values.decodeIfPresent(Bool.self, forKey: .relayNetworkWhitelistEnabled) ?? false
        relayNetworkWhitelist = try values.decodeIfPresent([String].self, forKey: .relayNetworkWhitelist) ?? []
        instanceReceiveBPSLimit = try values.decodeIfPresent(String.self, forKey: .instanceReceiveBPSLimit) ?? ""
        featureFlags = try values.decodeIfPresent(NetworkFeatureFlags.self, forKey: .featureFlags) ?? NetworkFeatureFlags()
        portForwards = try values.decodeIfPresent([PortForwardRule].self, forKey: .portForwards) ?? []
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
        peers = try values.decodeIfPresent([ConnectedPeer].self, forKey: .peers) ?? []
        trafficHistory = try values.decodeIfPresent([TrafficSample].self, forKey: .trafficHistory) ?? []
        nodeVersion = try values.decodeIfPresent(String.self, forKey: .nodeVersion) ?? ""
        deviceName = try values.decodeIfPresent(String.self, forKey: .deviceName) ?? ""
        lastError = try values.decodeIfPresent(String.self, forKey: .lastError)
        tomlConfiguration = try values.decodeIfPresent(String.self, forKey: .tomlConfiguration) ?? ""
    }

    init(
        id: UUID, name: String, hostname: String = "", networkSecret: String,
        credentialFile: String = "", virtualIPv4: String, networkLength: Int = 24, usesDHCP: Bool,
        devName: String = "", publicServerURL: String = "", networkingMethod: String = "manual",
        listenerURLs: [String] = NetworkProfile.defaultListenerURLs,
        mappedListenerURLs: [String] = [], peerURLs: [String], proxyCIDRs: [String] = [], exitNodes: [String] = [],
        routes: [String] = [], manualRoutesEnabled: Bool = false, socks5Proxy: String = "", socks5Enabled: Bool = false,
        socks5Port: Int = 1080, stunServers: [String] = [], stunServersV6: [String] = [],
        vpnPortalEnabled: Bool = false, vpnPortalListenPort: Int = 22022,
        vpnPortalClientNetworkAddress: String = "", vpnPortalClientNetworkLength: Int = 24,
        relayNetworkWhitelistEnabled: Bool = false, relayNetworkWhitelist: [String] = [],
        instanceReceiveBPSLimit: String = "", featureFlags: NetworkFeatureFlags = NetworkFeatureFlags(),
        portForwards: [PortForwardRule] = [], secureModeEnabled: Bool = false, mtu: Int = 1380,
        defaultProtocol: String = "tcp", enableEncryption: Bool = true,
        enableIPv6: Bool = true, latencyFirst: Bool = false, enableExitNode: Bool = false,
        noTun: Bool = false, disableP2P: Bool = false, disableRelayData: Bool = false,
        enabled: Bool, state: NetworkState, connectedPeerCount: Int,
        uploadBytesPerSecond: Int, downloadBytesPerSecond: Int, peers: [ConnectedPeer] = [],
        trafficHistory: [TrafficSample] = [], nodeVersion: String = "", deviceName: String = "",
        lastError: String?,
        tomlConfiguration: String
    ) {
        self.id = id; self.name = name; self.hostname = hostname; self.networkSecret = networkSecret
        self.credentialFile = credentialFile; self.virtualIPv4 = virtualIPv4; self.networkLength = networkLength
        self.usesDHCP = usesDHCP; self.devName = devName; self.publicServerURL = publicServerURL
        self.networkingMethod = networkingMethod; self.listenerURLs = listenerURLs
        self.mappedListenerURLs = mappedListenerURLs; self.peerURLs = peerURLs; self.proxyCIDRs = proxyCIDRs
        self.exitNodes = exitNodes; self.routes = routes; self.manualRoutesEnabled = manualRoutesEnabled
        self.socks5Proxy = socks5Proxy; self.socks5Enabled = socks5Enabled; self.socks5Port = socks5Port
        self.stunServers = stunServers; self.stunServersV6 = stunServersV6
        self.vpnPortalEnabled = vpnPortalEnabled; self.vpnPortalListenPort = vpnPortalListenPort
        self.vpnPortalClientNetworkAddress = vpnPortalClientNetworkAddress
        self.vpnPortalClientNetworkLength = vpnPortalClientNetworkLength
        self.relayNetworkWhitelistEnabled = relayNetworkWhitelistEnabled
        self.relayNetworkWhitelist = relayNetworkWhitelist; self.instanceReceiveBPSLimit = instanceReceiveBPSLimit
        self.featureFlags = featureFlags; self.portForwards = portForwards
        self.secureModeEnabled = secureModeEnabled; self.mtu = mtu
        self.defaultProtocol = defaultProtocol; self.enableEncryption = enableEncryption
        self.enableIPv6 = enableIPv6; self.latencyFirst = latencyFirst; self.enableExitNode = enableExitNode
        self.noTun = noTun; self.disableP2P = disableP2P; self.disableRelayData = disableRelayData
        self.enabled = enabled; self.state = state; self.connectedPeerCount = connectedPeerCount
        self.uploadBytesPerSecond = uploadBytesPerSecond; self.downloadBytesPerSecond = downloadBytesPerSecond
        self.peers = peers; self.trafficHistory = trafficHistory; self.nodeVersion = nodeVersion; self.deviceName = deviceName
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
        profile.peers = [
            ConnectedPeer(peerID: 101, hostname: "家庭 NAS", virtualIPv4: "10.126.126.3/24", copyableIP: "10.126.126.3/24", connectionType: "直连", latencyMilliseconds: 8),
            ConnectedPeer(peerID: 102, hostname: "MacBook", virtualIPv4: "10.126.126.4/24", copyableIP: "10.126.126.4/24", connectionType: "P2P", latencyMilliseconds: 22),
            ConnectedPeer(peerID: 103, hostname: "树莓派", virtualIPv4: "10.126.126.5/24", copyableIP: "10.126.126.5/24", connectionType: "中继", latencyMilliseconds: 48),
        ]
        profile.trafficHistory = (0..<18).map { index in
            TrafficSample(date: Date().addingTimeInterval(Double(index - 18) * 2), uploadBytesPerSecond: 60_000 + index * 4_000, downloadBytesPerSecond: 300_000 + index * 12_000)
        }
        profile.tomlConfiguration = profile.generatedTOML
        return profile
    }()

    static func imported(from toml: String) throws -> NetworkProfile {
        let document = try SimpleTOMLDocument(toml)
        let bindAddresses = document.strings("port_forward.bind_addr")
        let destinationAddresses = document.strings("port_forward.dst_addr")
        let protocols = document.strings("port_forward.proto")
        let importedForwards = (0..<min(bindAddresses.count, destinationAddresses.count)).map { index in
            let bind = bindAddresses[index].split(separator: ":", maxSplits: 1).map(String.init)
            let destination = destinationAddresses[index].split(separator: ":", maxSplits: 1).map(String.init)
            return PortForwardRule(
                proto: protocols.indices.contains(index) ? protocols[index] : "tcp",
                bindIP: bind.first ?? "0.0.0.0",
                bindPort: Int(bind.dropFirst().first ?? "0") ?? 0,
                destinationIP: destination.first ?? "",
                destinationPort: Int(destination.dropFirst().first ?? "0") ?? 0
            )
        }
        var profile = NetworkProfile.newDefault(name: document.string("instance_name") ?? document.string("network_identity.network_name") ?? "导入网络")
        profile.id = document.string("instance_id").flatMap(UUID.init(uuidString:)) ?? UUID()
        profile.hostname = document.string("hostname") ?? ""
        profile.networkSecret = document.string("network_identity.network_secret") ?? ""
        profile.credentialFile = document.string("credential_file") ?? ""
        profile.virtualIPv4 = document.string("ipv4") ?? ""
        profile.networkLength = document.int("network_length") ?? 24
        profile.usesDHCP = document.bool("dhcp") ?? true
        profile.devName = document.string("flags.dev_name") ?? ""
        profile.networkingMethod = document.string("networking_method") ?? "manual"
        profile.listenerURLs = document.strings("listeners").isEmpty ? Self.defaultListenerURLs : document.strings("listeners")
        profile.mappedListenerURLs = document.strings("mapped_listeners")
        profile.peerURLs = document.strings("peer.uri").isEmpty ? document.strings("peer") : document.strings("peer.uri")
        profile.proxyCIDRs = document.strings("proxy_network.cidr")
        profile.exitNodes = document.strings("exit_nodes")
        profile.routes = document.strings("routes")
        profile.manualRoutesEnabled = !profile.routes.isEmpty
        profile.socks5Proxy = document.string("socks5_proxy") ?? ""
        profile.socks5Enabled = document.string("socks5_proxy") != nil
        let socks5URL = URL(string: profile.socks5Proxy.contains("://") ? profile.socks5Proxy : "socks5://\(profile.socks5Proxy)")
        profile.socks5Port = socks5URL?.port ?? Int((profile.socks5Proxy.split(separator: ":").last ?? "1080")) ?? 1080
        profile.stunServers = document.strings("stun_servers")
        profile.stunServersV6 = document.strings("stun_servers_v6")
        profile.secureModeEnabled = document.bool("secure_mode.enabled") ?? false
        profile.vpnPortalEnabled = document.string("vpn_portal_config.client_cidr") != nil
        profile.vpnPortalListenPort = Int((document.string("vpn_portal_config.wireguard_listen") ?? "").split(separator: ":").last ?? "22022") ?? 22022
        let clientCIDR = document.string("vpn_portal_config.client_cidr") ?? ""
        profile.vpnPortalClientNetworkAddress = clientCIDR.split(separator: "/").first.map(String.init) ?? ""
        profile.vpnPortalClientNetworkLength = Int(clientCIDR.split(separator: "/").last ?? "24") ?? 24
        profile.relayNetworkWhitelistEnabled = document.string("flags.relay_network_whitelist") != nil
        profile.relayNetworkWhitelist = (document.string("flags.relay_network_whitelist") ?? "").split(separator: " ").map(String.init)
        profile.instanceReceiveBPSLimit = document.string("flags.instance_recv_bps_limit") ?? ""
        profile.featureFlags = NetworkFeatureFlags(
            disableIPv6: !(document.bool("flags.enable_ipv6") ?? true),
            ipv6PublicAddressAuto: document.bool("ipv6_public_addr_auto") ?? false,
            useSmoltcp: document.bool("flags.use_smoltcp") ?? false,
            enableKCPProxy: document.bool("flags.enable_kcp_proxy") ?? false,
            disableKCPInput: document.bool("flags.disable_kcp_input") ?? false,
            enableQUICProxy: document.bool("flags.enable_quic_proxy") ?? false,
            disableQUICInput: document.bool("flags.disable_quic_input") ?? false,
            p2pOnly: document.bool("flags.p2p_only") ?? false,
            lazyP2P: document.bool("flags.lazy_p2p") ?? false,
            bindDevice: document.bool("flags.bind_device") ?? true,
            relayAllPeerRPC: document.bool("flags.relay_all_peer_rpc") ?? false,
            needP2P: document.bool("flags.need_p2p") ?? false,
            multiThread: document.bool("flags.multi_thread") ?? true,
            proxyForwardBySystem: document.bool("flags.proxy_forward_by_system") ?? false,
            disableTCPHolePunching: document.bool("flags.disable_tcp_hole_punching") ?? false,
            disableUDPHolePunching: document.bool("flags.disable_udp_hole_punching") ?? false,
            disableUPnP: document.bool("flags.disable_upnp") ?? false,
            enableUDPBroadcastRelay: document.bool("flags.enable_udp_broadcast_relay") ?? false,
            disableSymmetricHolePunching: document.bool("flags.disable_sym_hole_punching") ?? false,
            enableMagicDNS: document.bool("flags.accept_dns") ?? false,
            enablePrivateMode: document.bool("flags.private_mode") ?? false
        )
        profile.portForwards = importedForwards
        profile.mtu = document.int("flags.mtu") ?? 1380
        profile.defaultProtocol = document.string("flags.default_protocol") ?? "tcp"
        profile.enableEncryption = document.bool("flags.enable_encryption") ?? true
        profile.enableIPv6 = document.bool("flags.enable_ipv6") ?? true
        profile.latencyFirst = document.bool("flags.latency_first") ?? false
        profile.enableExitNode = document.bool("flags.enable_exit_node") ?? false
        profile.noTun = document.bool("flags.no_tun") ?? false
        profile.disableP2P = document.bool("flags.disable_p2p") ?? false
        profile.disableRelayData = document.bool("flags.disable_relay_data") ?? false
        if !profile.usesDHCP && !profile.virtualIPv4.isEmpty && !profile.virtualIPv4.contains("/") { profile.virtualIPv4 += "/\(profile.networkLength)" }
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
            if repeatedSection != nil { arrays[fullKey, default: []].append(Self.unquote(rawValue)) }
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
