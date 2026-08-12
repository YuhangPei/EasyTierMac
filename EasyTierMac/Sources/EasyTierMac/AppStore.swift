import Foundation
import Observation

@MainActor
@Observable
final class AppStore {
    private let client: any EasyTierCoreClient
    let helper: PrivilegedHelperController
    private var reportedRuntimeErrors: [UUID: String] = [:]

    var selection: NavigationItem = .overview
    var coreState: CoreState = .stopped
    var networks: [NetworkProfile] = []
    var isBusy = false
    var errorMessage: String?
    var tunStatus: TunCapabilityStatus = .notRequired
    var showTunSetup = false
    var authorizationInProgress = false
    var selectedLogLevel: LogLevel = .info
    var logs: [LogEntry] = []
    var activities: [ActivityItem] = [
        ActivityItem(
            title: "核心已启动",
            detail: "EasyTier 本地核心正在运行",
            date: Date(),
            isError: false
        ),
    ]

    init(client: any EasyTierCoreClient, helper: PrivilegedHelperController? = nil) {
        self.client = client
        self.helper = helper ?? PrivilegedHelperController()
    }

    var isGlobalRunning: Bool {
        coreState == .running || coreState == .starting || coreState == .degraded
    }

    var activeNetworkCount: Int {
        networks.filter { $0.state == .running }.count
    }

    var enabledNetworkCount: Int {
        networks.filter(\.enabled).count
    }

    var visibleLogs: [LogEntry] {
        guard selectedLogLevel != .off else { return [] }
        return logs.filter { $0.level == .off || $0.level.rank <= selectedLogLevel.rank }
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
        await helper.load()
        coreState = await client.isCoreRunning() ? .running : .stopped
        await refreshNetworks()
        // A missing or outdated helper must be surfaced immediately. Once the
        // v2 helper is installed this remains quiet on subsequent launches.
        evaluateTunCapability(showPrompt: true)
    }

    func monitor() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await helper.refresh()
            coreState = await client.isCoreRunning() ? .running : (coreState == .failed ? .failed : .stopped)
            await refreshNetworks()
        }
    }

    func setLogLevel(_ level: LogLevel) async {
        do {
            if isGlobalRunning {
                try await client.setLogLevel(level)
            }
            record("日志等级已切换", detail: level.title)
        } catch {
            present(error)
        }
    }

    func refreshNetworks() async {
        do {
            networks = try await client.listNetworks()
            for profile in networks {
                guard let message = profile.lastError, !message.isEmpty else {
                    reportedRuntimeErrors.removeValue(forKey: profile.id)
                    continue
                }
                if reportedRuntimeErrors[profile.id] != message {
                    reportedRuntimeErrors[profile.id] = message
                    presentRuntimeError(profile.name, message: message)
                    if message.localizedCaseInsensitiveContains("operation not permitted") || message.localizedCaseInsensitiveContains("rust tun") {
                        tunStatus = .permissionDenied
                        if isGlobalRunning {
                            showTunSetup = true
                        }
                    }
                }
            }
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
                await refreshNetworks()
                evaluateTunCapability(showPrompt: true)
                let requiresTun = networks.contains { $0.enabled && !$0.noTun }
                guard (!requiresTun || helper.isInstalled), !tunStatus.needsAction else {
                    coreState = .stopped
                    isBusy = false
                    return
                }
                try await client.startCore()
                coreState = .running
                record("核心已启动", detail: "已由系统 helper 恢复所有启用的网络")
            } else {
                try await client.stopCore()
                coreState = .stopped
                record("核心已停止", detail: "网络配置已保留，未删除任何实例")
            }
            networks = try await client.listNetworks()
        } catch {
            coreState = .failed
            present(error)
            if error is CoreClientError {
                await helper.load()
                if !helper.isInstalled {
                    tunStatus = .helperNotInstalled
                    showTunSetup = true
                }
            }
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
            await refreshNetworks()
            let name = profile(id: id)?.name ?? "网络"
            if enabled && !isGlobalRunning {
                record("网络已设为自动运行", detail: "核心启动后将运行：\(name)")
            } else {
                record(enabled ? "已启用网络" : "已停止网络", detail: name)
            }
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

    func retryTunDetection() {
        errorMessage = nil
        Task {
            await helper.load()
            evaluateTunCapability(showPrompt: true)
        }
    }

    func installPrivilegedHelper() async {
        guard !authorizationInProgress else { return }
        authorizationInProgress = true
        errorMessage = nil
        defer { authorizationInProgress = false }

        do {
            let shouldResumeCore = isGlobalRunning
            try await helper.install()
            tunStatus = .ready
            showTunSetup = false
            if shouldResumeCore {
                try await client.startCore()
                coreState = .running
                record("系统网络组件已更新", detail: "已自动重新启动 EasyTier，之后不再重复输入管理员密码")
            } else {
                coreState = .stopped
                record("系统网络组件已安装", detail: "之后启动或切换网络不再重复输入管理员密码")
            }
            await refreshNetworks()
        } catch {
            present(error)
        }
    }

    func uninstallPrivilegedHelper() async {
        guard !authorizationInProgress else { return }
        authorizationInProgress = true
        errorMessage = nil
        defer { authorizationInProgress = false }

        do {
            var coreIsRunning = isGlobalRunning
            if !coreIsRunning {
                coreIsRunning = await client.isCoreRunning()
            }
            if coreIsRunning {
                try await client.stopCore()
                coreState = .stopped
            }
            try await helper.uninstall()
            tunStatus = .helperNotInstalled
            record("系统网络组件已卸载", detail: "网络配置已保留；再次使用虚拟网卡时可从设置重新安装")
        } catch {
            present(error)
            await helper.load()
        }
    }

    func enableNoTunModeForEnabledNetworks() async {
        let candidates = networks.filter { $0.enabled && !$0.noTun }
        for profile in candidates {
            var updated = profile
            updated.noTun = true
            updated.tomlConfiguration = updated.generatedTOML
            replaceProfile(updated)
            do {
                try await client.validateConfiguration(updated.tomlConfiguration)
                try await client.saveNetwork(updated)
            } catch {
                present(error)
                return
            }
        }
        evaluateTunCapability(showPrompt: false)
        record("已切换为无网卡模式", detail: "不创建虚拟网卡；已启用的 SOCKS5 服务仍可访问虚拟局域网")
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

    private func evaluateTunCapability(showPrompt: Bool) {
        let requiresTun = networks.contains { $0.enabled && !$0.noTun }
        guard requiresTun else {
            tunStatus = .notRequired
            return
        }

        #if os(macOS)
        if helper.isInstalled {
            tunStatus = .ready
        } else {
            tunStatus = .helperNotInstalled
        }
        #else
        tunStatus = .ready
        #endif

        if showPrompt && tunStatus.needsAction {
            showTunSetup = true
        }
    }


    private func record(_ title: String, detail: String) {
        activities.insert(
            ActivityItem(title: title, detail: detail, date: Date(), isError: false),
            at: 0
        )
        activities = Array(activities.prefix(8))
        logs.insert(LogEntry(level: .info, message: "\(title)：\(detail)"), at: 0)
        logs = Array(logs.prefix(500))
    }

    private func present(_ error: Error) {
        errorMessage = error.localizedDescription
        record("操作失败", detail: error.localizedDescription)
        if !logs.isEmpty {
            logs[0] = LogEntry(id: logs[0].id, date: logs[0].date, level: .warn, message: logs[0].message, source: logs[0].source)
        }
    }

    private func presentRuntimeError(_ name: String, message: String) {
        errorMessage = "\(name)：\(message)"
        logs.insert(LogEntry(level: .warn, message: "\(name)：\(message)", source: "EasyTier core"), at: 0)
        logs = Array(logs.prefix(500))
    }
}
