import Foundation

@main
struct CoreSelfTest {
    static func main() async throws {
        let profile = NetworkProfile.newDefault(name: "自测网络")
        precondition(profile.tomlConfiguration.contains("instance_name = \"自测网络\""))
        precondition(profile.tomlConfiguration.contains("[network_identity]"))
        precondition(profile.tomlConfiguration.contains("listeners = ["))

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
