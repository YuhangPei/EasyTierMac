import Darwin
import Foundation

@main
struct CoreSelfTest {
    static func main() async throws {
        let profile = NetworkProfile.newDefault(name: "自测网络")
        precondition(EasyTierMacStorage().rootURL.lastPathComponent == ".easytiermac")
        precondition(profile.tomlConfiguration.contains("instance_name = \"自测网络\""))
        precondition(profile.tomlConfiguration.contains("[network_identity]"))
        precondition(profile.tomlConfiguration.contains("listeners = ["))

        let imported = try NetworkProfile.imported(from: """
        instance_name = "导入网络"
        instance_id = "018f85a8-a9d0-7d4c-b73d-4ab62c048a20"
        dhcp = false
        ipv4 = "10.10.10.2"
        listeners = ["tcp://0.0.0.0:11010"]

        [network_identity]
        network_name = "导入网络"
        network_secret = "import-secret"

        [[peer]]
        uri = "tcp://relay.example.com:11010"

        [flags]
        mtu = 1420
        latency_first = true
        """)
        precondition(imported.name == "导入网络")
        precondition(imported.peerURLs == ["tcp://relay.example.com:11010"])
        precondition(imported.virtualIPv4 == "10.10.10.2/24")
        precondition(imported.mtu == 1420)
        precondition(imported.latencyFirst)

        var advanced = NetworkProfile.newDefault(name: "高级配置网络")
        advanced.proxyCIDRs = ["10.20.0.0/16"]
        advanced.noTun = true
        advanced.socks5Enabled = true
        advanced.socks5Port = 1086
        advanced.vpnPortalEnabled = true
        advanced.vpnPortalClientNetworkAddress = "10.30.0.0"
        advanced.portForwards = [PortForwardRule(proto: "tcp", bindPort: 8080, destinationIP: "10.20.0.5", destinationPort: 80)]
        precondition(advanced.generatedTOML.contains("[[proxy_network]]"))
        precondition(advanced.generatedTOML.contains("[vpn_portal_config]"))
        precondition(advanced.generatedTOML.contains("[[port_forward]]"))
        precondition(advanced.generatedTOML.contains("socks5_proxy = \"socks5://0.0.0.0:1086\""))
        precondition(advanced.socks5Endpoint == "127.0.0.1:1086")
        precondition(advanced.generatedTOML.range(of: "socks5_proxy")!.lowerBound < advanced.generatedTOML.range(of: "[network_identity]")!.lowerBound)

        let client = DemoCoreClient()
        let initial = try await client.listNetworks()
        precondition(initial.count == 2)

        try await client.startCore()
        let runningAfterStart = await client.isCoreRunning()
        precondition(runningAfterStart)

        let first = try unwrap(initial.first)
        try await client.setNetworkEnabled(first.id, enabled: false)
        let stopped = try await client.refreshNetwork(first.id)
        precondition(!stopped.enabled)
        precondition(stopped.state == .stopped)

        try await client.stopCore()
        let runningAfterStop = await client.isCoreRunning()
        precondition(!runningAfterStop)

        let second = try unwrap(initial.last)
        try await client.setNetworkEnabled(second.id, enabled: true)
        let waiting = try await client.refreshNetwork(second.id)
        precondition(waiting.enabled)
        precondition(waiting.state == .stopped)
        try await client.startCore()
        let resumed = try await client.refreshNetwork(second.id)
        precondition(resumed.state == .running)

        if let ffiPath = UpstreamCoreClient.discoveredLibraryPath() {
            let ffiClient = try UpstreamCoreClient(libraryPath: ffiPath, seed: [])
            try await ffiClient.validateConfiguration(profile.tomlConfiguration)
            try await ffiClient.validateConfiguration(imported.generatedTOML)
            try await ffiClient.validateConfiguration(advanced.generatedTOML)
            let temporaryHome = FileManager.default.temporaryDirectory.appendingPathComponent("easytiermac-self-test-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: temporaryHome, withIntermediateDirectories: true)
            setenv("EASYTIERMAC_USER_HOME", temporaryHome.path, 1)
            defer {
                unsetenv("EASYTIERMAC_USER_HOME")
                try? FileManager.default.removeItem(at: temporaryHome)
            }
            var socksOnly = NetworkProfile.newDefault(name: "无 TUN SOCKS5 自测")
            socksOnly.enabled = true
            socksOnly.noTun = true
            socksOnly.socks5Enabled = true
            socksOnly.socks5Port = 49183
            socksOnly.listenerURLs = []
            socksOnly.peerURLs = []
            socksOnly.networkSecret = "self-test"
            socksOnly.tomlConfiguration = socksOnly.generatedTOML
            let noTunClient = try UpstreamCoreClient(libraryPath: ffiPath, seed: [socksOnly])
            try await noTunClient.startCore()
            let noTunRunning = await noTunClient.isCoreRunning()
            precondition(noTunRunning)
            try await noTunClient.stopCore()
            print("EasyTier FFI load test passed: \(ffiPath)")
        }

        print("EasyTier core self-test passed")
    }

    private static func unwrap<T>(_ value: T?) throws -> T {
        guard let value else { throw SelfTestError.missingValue }
        return value
    }
}

private enum SelfTestError: Error {
    case missingValue
}
