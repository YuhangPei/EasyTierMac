import Foundation
import Observation

@MainActor
@Observable
final class AppStore {
    private let client: any EasyTierCoreClient

    var selection: NavigationItem = .overview
    var coreState: CoreState = .stopped
    var networks: [NetworkProfile] = []
    var isBusy = false
    var errorMessage: String?
    var activities: [ActivityItem] = [
        ActivityItem(
            title: "核心已启动",
            detail: "EasyTier 本地核心正在运行",
            date: Date(),
            isError: false
        ),
    ]

    init(client: any EasyTierCoreClient) {
        self.client = client
    }

    var isGlobalRunning: Bool {
        coreState == .running || coreState == .starting || coreState == .degraded
    }

    var activeNetworkCount: Int {
        networks.filter { $0.state == .running }.count
    }

    var connectedPeerCount: Int {
        networks.reduce(0) { $0 + $1.connectedPeerCount }
    }

    var summary: NetworkSummary {
        NetworkSummary(
            connectedPeers: connectedPeerCount,
            uploadBytesPerSecond: networks.reduce(0) { $0 + $1.uploadBytesPerSecond },
            downloadBytesPerSecond: networks.reduce(0) { $0 + $1.downloadBytesPerSecond }
        )
    }

    func bootstrap() async {
        await refreshNetworks()
        coreState = await client.isCoreRunning() ? .running : .stopped
    }

    func refreshNetworks() async {
        do {
            networks = try await client.listNetworks()
        } catch {
            present(error)
        }
    }

    func toggleGlobal() {
        Task { await setGlobalRunning(!isGlobalRunning) }
    }

    func setGlobalRunning(_ shouldRun: Bool) async {
        guard !isBusy else { return }
        isBusy = true
        errorMessage = nil
        coreState = shouldRun ? .starting : .stopping

        do {
            if shouldRun {
                try await client.startCore()
                coreState = .running
                record("核心已启动", detail: "已恢复所有标记为自动运行的网络")
            } else {
                try await client.stopCore()
                coreState = .stopped
                record("核心已停止", detail: "网络配置已保留，未删除任何实例")
            }
            networks = try await client.listNetworks()
        } catch {
            coreState = .failed
            present(error)
        }

        isBusy = false
    }

    func toggleNetwork(_ id: UUID) {
        guard let profile = profile(id: id), !isBusy else { return }
        Task { await setNetworkEnabled(id, enabled: !profile.enabled) }
    }

    func setNetworkEnabled(_ id: UUID, enabled: Bool) async {
        guard !isBusy else { return }
        isBusy = true
        errorMessage = nil

        do {
            try await client.setNetworkEnabled(id, enabled: enabled)
            networks = try await client.listNetworks()
            let name = profile(id: id)?.name ?? "网络"
            record(enabled ? "已启用网络" : "已停止网络", detail: name)
        } catch {
            present(error)
        }

        isBusy = false
    }

    func refreshNetwork(_ id: UUID) async {
        do {
            let updated = try await client.refreshNetwork(id)
            guard let index = networks.firstIndex(where: { $0.id == id }) else { return }
            networks[index] = updated
        } catch {
            present(error)
        }
    }

    func updateProfile(_ id: UUID, _ mutation: (inout NetworkProfile) -> Void) {
        guard let index = networks.firstIndex(where: { $0.id == id }) else { return }
        mutation(&networks[index])
    }

    func replaceProfile(_ profile: NetworkProfile) {
        guard let index = networks.firstIndex(where: { $0.id == profile.id }) else { return }
        networks[index] = profile
    }

    func persistProfile(_ id: UUID) async {
        guard let profile = profile(id: id) else { return }
        var updated = profile
        updated.tomlConfiguration = updated.generatedTOML
        replaceProfile(updated)
        do {
            try await client.validateConfiguration(updated.tomlConfiguration)
            try await client.saveNetwork(updated)
            record("配置已保存", detail: updated.name)
        } catch {
            present(error)
        }
    }

    func createNetwork() {
        let profile = NetworkProfile.newDefault(name: "新网络")
        networks.append(profile)
        selection = .network(profile.id)
        Task {
            do {
                try await client.saveNetwork(profile)
                record("已创建网络", detail: profile.name)
            } catch {
                present(error)
            }
        }
    }

    func importNetwork(from url: URL) {
        let hasScopedAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasScopedAccess { url.stopAccessingSecurityScopedResource() }
        }

        do {
            let source = try String(contentsOf: url, encoding: .utf8)
            var profile = try NetworkProfile.imported(from: source)
            if networks.contains(where: { $0.id == profile.id }) {
                profile.id = UUID()
            }
            networks.append(profile)
            selection = .network(profile.id)
            Task {
                do {
                    try await client.validateConfiguration(profile.generatedTOML)
                    try await client.saveNetwork(profile)
                    record("已导入网络", detail: profile.name)
                } catch {
                    networks.removeAll { $0.id == profile.id }
                    selection = .networks
                    present(error)
                }
            }
        } catch {
            present(error)
        }
    }

    func deleteNetwork(_ id: UUID) {
        let name = profile(id: id)?.name ?? "网络"
        Task {
            do {
                try await client.deleteNetwork(id)
                networks.removeAll { $0.id == id }
                selection = .networks
                record("已删除网络", detail: name)
            } catch {
                present(error)
            }
        }
    }

    func profile(id: UUID) -> NetworkProfile? {
        networks.first(where: { $0.id == id })
    }

    private func record(_ title: String, detail: String) {
        activities.insert(
            ActivityItem(title: title, detail: detail, date: Date(), isError: false),
            at: 0
        )
        activities = Array(activities.prefix(8))
    }

    private func present(_ error: Error) {
        errorMessage = error.localizedDescription
        record("操作失败", detail: error.localizedDescription)
    }
}
