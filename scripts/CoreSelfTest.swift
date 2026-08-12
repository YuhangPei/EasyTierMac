import Foundation

@main
struct CoreSelfTest {
    static func main() async throws {
        let profile = NetworkProfile.newDefault(name: "自测网络")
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

        if let ffiPath = UpstreamCoreClient.discoveredLibraryPath() {
            let ffiClient = try UpstreamCoreClient(libraryPath: ffiPath, seed: [])
            try await ffiClient.validateConfiguration(profile.tomlConfiguration)
            try await ffiClient.validateConfiguration(imported.generatedTOML)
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
