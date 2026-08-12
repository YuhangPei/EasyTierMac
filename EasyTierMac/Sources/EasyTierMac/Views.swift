import AppKit
import Charts
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        NavigationSplitView {
            SidebarView()
        } detail: {
            DetailView()
        }
        .navigationSplitViewStyle(.balanced)
        .task {
            await store.bootstrap()
            await store.monitor()
        }
        .sheet(isPresented: $store.showTunSetup) {
            TunSetupView()
                .environment(store)
                .frame(width: 560, height: 440)
        }
    }
}

struct TunSetupView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 34))
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 4) {
                    Text("安装 EasyTier 网络支持")
                        .font(.title2.weight(.semibold))
                    Text(store.tunStatus.title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Text("当前启用的网络需要虚拟网卡来承载虚拟 IPv4、出口节点或代理网段。")
                .fixedSize(horizontal: false, vertical: true)

            GroupBox("检测结果") {
                VStack(alignment: .leading, spacing: 8) {
                    Label(store.tunStatus.detail, systemImage: store.tunStatus.needsAction ? "exclamationmark.triangle" : "checkmark.circle")
                        .foregroundStyle(store.tunStatus.needsAction ? .orange : .green)
                    Text("首次安装需要一次管理员授权。helper 由 launchd 按需启动，主 App 不会以 root 权限运行，之后打开或启动 EasyTier 不需要重复输入密码。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
            }

            if let errorMessage = store.errorMessage, !errorMessage.isEmpty {
                Label {
                    Text(errorMessage)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "xmark.octagon.fill")
                }
                .font(.callout)
                .foregroundStyle(.red)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }

            Spacer()

            HStack {
                Button(store.authorizationInProgress ? "正在安装系统组件…" : "安装并允许系统网络组件") {
                    Task { await store.installPrivilegedHelper() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.authorizationInProgress)
                Button("重新检测") {
                    store.retryTunDetection()
                }
                Spacer()
                Button("暂时使用无网卡模式") {
                    Task {
                        await store.enableNoTunModeForEnabledNetworks()
                        dismiss()
                    }
                }
                .buttonStyle(.bordered)
                Button("关闭", role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(26)
    }

}

struct SidebarView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store

        List(selection: $store.selection) {
            Section("EasyTier") {
                Label("概览", systemImage: "rectangle.grid.2x2")
                    .tag(NavigationItem.overview)
                Label("网络", systemImage: "point.3.connected.trianglepath.dotted")
                    .tag(NavigationItem.networks)
                Label("诊断", systemImage: "waveform.path.ecg")
                    .tag(NavigationItem.diagnostics)
            }

            Section("运行中的网络") {
                if store.networks.isEmpty {
                    Text("暂无网络配置")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.networks) { profile in
                        NetworkSidebarRow(profile: profile)
                            .tag(NavigationItem.network(profile.id))
                    }
                }
            }

            Section {
                Label("日志", systemImage: "doc.text.magnifyingglass")
                    .tag(NavigationItem.logs)
                Label("设置", systemImage: "gearshape")
                    .tag(NavigationItem.settings)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top, spacing: 0) {
            GlobalControlCard()
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
        }
        .navigationTitle("EasyTier")
    }
}

struct GlobalControlCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("本机网络", systemImage: store.coreState.icon)
                    .font(.headline)
                Spacer()
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
            }

            Toggle(
                "核心运行",
                isOn: Binding(
                    get: { store.isGlobalRunning },
                    set: { _ in store.toggleGlobal() }
                )
            )
            .toggleStyle(.switch)
            .disabled(store.isBusy)

            Text(store.isGlobalRunning ? "核心负责承载已启用的网络" : "网络开关仍可设置，启动核心后自动运行")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
    }

    @MainActor private var statusColor: Color {
        switch store.coreState {
        case .running: .green
        case .starting, .stopping, .degraded: .orange
        case .permissionRequired, .failed: .red
        case .stopped: .secondary
        }
    }
}

struct NetworkSidebarRow: View {
    let profile: NetworkProfile

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: profile.state.icon)
                .foregroundStyle(profile.state == .running ? .green : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name)
                    .lineLimit(1)
                Text(profile.addressSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if profile.connectedPeerCount > 0 {
                Text("\(profile.connectedPeerCount)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
    }
}

struct DetailView: View {
    @Environment(AppStore.self) private var store

    @ViewBuilder
    var body: some View {
        switch store.selection {
        case .overview:
            OverviewView()
        case .networks:
            NetworksView()
        case .diagnostics:
            DiagnosticsView()
        case .logs:
            LogsView()
        case .settings:
            SettingsView()
        case .network(let id):
            NetworkDetailView(profileID: id)
        }
    }
}

struct OverviewView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PageHeader(
                    title: "概览",
                    subtitle: "管理本机 EasyTier 核心和所有网络实例"
                )

                HStack(spacing: 12) {
                    MetricCard(title: "运行中的网络", value: "\(store.activeNetworkCount)", icon: "point.3.connected.trianglepath.dotted", color: .blue)
                    MetricCard(title: "已连接节点", value: "\(store.connectedPeerCount)", icon: "person.2", color: .green)
                    MetricCard(title: "核心状态", value: store.coreState.title, icon: store.coreState.icon, color: .orange)
                }

                if let errorMessage = store.errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                }

                GroupBox("流量") {
                    HStack(spacing: 28) {
                        TrafficValue(title: "上传", value: store.summary.uploadBytesPerSecond, icon: "arrow.up.circle")
                        TrafficValue(title: "下载", value: store.summary.downloadBytesPerSecond, icon: "arrow.down.circle")
                        Spacer()
                    }
                    .padding(.vertical, 8)
                }

                GroupBox("最近活动") {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(store.activities) { activity in
                            ActivityRow(activity: activity)
                            if activity.id != store.activities.last?.id {
                                Divider()
                            }
                        }
                    }
                }

                GroupBox("网络") {
                    if store.networks.isEmpty {
                        Text("暂无网络配置")
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 10)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(store.networks) { profile in
                                NetworkOverviewCard(profile: profile)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 980, alignment: .leading)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(store.isGlobalRunning ? "停止核心" : "启动核心") {
                    store.toggleGlobal()
                }
                .disabled(store.isBusy)
            }
        }
    }
}

struct NetworkOverviewCard: View {
    let profile: NetworkProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: profile.state.icon)
                    .foregroundStyle(profile.state == .running ? .green : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name)
                        .font(.headline)
                    Text("\(profile.addressSummary) · \(profile.state.title)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                TrafficValue(title: "上传", value: profile.uploadBytesPerSecond, icon: "arrow.up")
                TrafficValue(title: "下载", value: profile.downloadBytesPerSecond, icon: "arrow.down")
            }

            HStack(alignment: .top, spacing: 16) {
                TrafficChartView(samples: profile.trafficHistory)
                    .frame(height: 86)
                    .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 6) {
                    Text("节点")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    if profile.peers.isEmpty {
                        Text("暂无已连接节点")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    } else {
                        ForEach(Array(profile.peers.prefix(3))) { peer in
                            HStack(spacing: 6) {
                                Circle().fill(.green).frame(width: 6, height: 6)
                                Text(peer.displayName)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                if let latency = peer.latencyMilliseconds {
                                    Text("\(Int(latency)) ms")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .font(.caption)
                        }
                        if profile.peers.count > 3 {
                            Text("还有 \(profile.peers.count - 3) 个节点")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: 220, alignment: .leading)
            }

            if profile.socks5Enabled {
                Label {
                    Text("SOCKS5：(profile.socks5Endpoint)")
                        .textSelection(.enabled)
                } icon: {
                    Image(systemName: "network.badge.shield.half.filled")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.quaternary))
    }
}

struct TrafficChartView: View {
    let samples: [TrafficSample]

    var body: some View {
        Chart(samples) { sample in
            LineMark(
                x: .value("时间", sample.date),
                y: .value("上传", sample.uploadBytesPerSecond)
            )
            .foregroundStyle(.blue)
            .interpolationMethod(.catmullRom)
            LineMark(
                x: .value("时间", sample.date),
                y: .value("下载", sample.downloadBytesPerSecond)
            )
            .foregroundStyle(.green)
            .interpolationMethod(.catmullRom)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .overlay {
            if samples.isEmpty {
                Text("等待流量数据")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

struct NetworksView: View {
    @Environment(AppStore.self) private var store
    @State private var isImportingTOML = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: "网络", subtitle: "选择一个网络查看状态或整理配置")
                .padding(.horizontal, 28)
                .padding(.top, 28)

            if store.networks.isEmpty {
                ContentUnavailableView("暂无网络", systemImage: "point.3.connected.trianglepath.dotted", description: Text("点击右上角添加网络，保存本机的 EasyTier 网络实例。"))
            } else {
                List {
                    ForEach(store.networks) { profile in
                        Button {
                            store.selection = .network(profile.id)
                        } label: {
                            NetworkListRow(profile: profile)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listStyle(.inset)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("新网络", systemImage: "plus.circle") {
                        store.createNetwork()
                    }
                    Button("从本地 TOML 导入…", systemImage: "doc.badge.arrow.up") {
                        isImportingTOML = true
                    }
                } label: {
                    Label("添加网络", systemImage: "plus")
                }
            }
        }
        .fileImporter(
            isPresented: $isImportingTOML,
            allowedContentTypes: [UTType(filenameExtension: "toml") ?? .plainText],
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            store.importNetwork(from: url)
        }
    }
}

struct NetworkListRow: View {
    let profile: NetworkProfile

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: profile.state.icon)
                .font(.title2)
                .foregroundStyle(profile.state == .running ? .green : .secondary)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(profile.name)
                    .font(.headline)
                Text(profile.addressSummary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(profile.state.title)
                    .foregroundStyle(.secondary)
                Text("\(profile.connectedPeerCount) 个节点")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Image(systemName: "chevron.right")
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

struct NetworkDetailView: View {
    @Environment(AppStore.self) private var store
    let profileID: UUID
    @State private var showDeleteConfirmation = false

    var body: some View {
        if let profile = store.profile(id: profileID) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    PageHeader(title: profile.name, subtitle: profile.addressSummary)

                    HStack(spacing: 12) {
                        StatusCard(profile: profile)
                        GroupBox("连接") {
                            VStack(alignment: .leading, spacing: 6) {
                                Label("\(profile.connectedPeerCount) 个对等节点", systemImage: "person.2")
                                Text(profile.peerURLs.first ?? "尚未配置初始节点")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    ConnectedPeersSection(profile: profile)

                    NetworkConfigurationView(profileID: profileID)
                }
                .padding(28)
                .frame(maxWidth: 980, alignment: .leading)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Toggle(
                        "运行此网络",
                        isOn: Binding(
                            get: { profile.enabled },
                            set: { _ in store.toggleNetwork(profileID) }
                        )
                    )
                    .toggleStyle(.switch)
                    .disabled(store.isBusy)
                }
                ToolbarItem(placement: .automatic) {
                    Button("删除网络", systemImage: "trash", role: .destructive) {
                        showDeleteConfirmation = true
                    }
                    .disabled(store.isBusy)
                }
            }
            .confirmationDialog(
                "删除此网络？",
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("删除", role: .destructive) {
                    store.deleteNetwork(profileID)
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("网络配置和本机保存的实例信息都会被删除。")
            }
        } else {
            ContentUnavailableView("网络不存在", systemImage: "questionmark.circle")
        }
    }
}

struct ConnectedPeersSection: View {
    let profile: NetworkProfile

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("连接节点")
                        .font(.title2.weight(.semibold))
                    Spacer()
                    Text("\(profile.peers.count) 个节点")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if profile.peers.isEmpty {
                    ContentUnavailableView {
                        Label(
                            profile.state == .running ? "暂时没有节点路由" : "网络未运行",
                            systemImage: profile.state == .running ? "person.2.slash" : "pause.circle"
                        )
                    } description: {
                        Text(profile.state == .running ? "网络已启动，但核心尚未返回可用的对等节点。" : "开启此网络后，这里会显示节点地址、路径和连接质量。")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                } else {
                    VStack(spacing: 0) {
                        ForEach(profile.peers) { peer in
                            ConnectedPeerRow(peer: peer)
                            if peer.id != profile.peers.last?.id { Divider() }
                        }
                    }
                }

                Divider()
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                    if profile.noTun {
                        Text("当前网络已禁用虚拟网卡，只能使用代理/转发能力。")
                    } else if profile.state == .running && profile.deviceName.isEmpty {
                        Text("macOS 使用系统 utun 承载虚拟网络，核心未指定固定设备名 · 本机地址：\(profile.addressSummary)")
                    } else {
                        Text("虚拟网卡：\(profile.deviceName.isEmpty ? "未返回" : profile.deviceName) · 本机地址：\(profile.addressSummary)")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
        }
    }
}

struct ConnectedPeerRow: View {
    let peer: ConnectedPeer
    @State private var copied = false

    var body: some View {
        HStack(spacing: 14) {
            Circle()
                .fill(peer.healthTitle == "已连接" ? Color.green : Color.orange)
                .frame(width: 9, height: 9)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(peer.displayName)
                        .font(.headline)
                    Text(peer.healthTitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(peer.healthTitle == "已连接" ? .green : .orange)
                }
                HStack(spacing: 12) {
                    Label(peer.address.isEmpty ? "无虚拟地址" : peer.address, systemImage: "network")
                    Label(peer.connectionType, systemImage: peer.connectionType == "中继" ? "arrow.triangle.branch" : "bolt.horizontal")
                    if let latency = peer.latencyMilliseconds {
                        Label(String(format: "%.1f ms", latency), systemImage: "timer")
                    }
                    if let loss = peer.lossRate {
                        Label(String(format: "丢包 %.1f%%", loss * 100), systemImage: "waveform.path.ecg")
                    }
                    Label("↑ \(formatPeerBytes(peer.transmittedBytes))", systemImage: "arrow.up")
                    Label("↓ \(formatPeerBytes(peer.receivedBytes))", systemImage: "arrow.down")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            VStack(alignment: .trailing, spacing: 5) {
                Text("路由代价 \(peer.routeCost)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !peer.version.isEmpty {
                    Text(peer.version)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                }
            }

            if !peer.copyableIP.isEmpty {
                Button {
                    NSPasteboard.general.clearContents()
                    let ip = peer.copyableIP.split(separator: "/", maxSplits: 1).first.map(String.init) ?? peer.copyableIP
                    NSPasteboard.general.setString(ip, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
                } label: {
                    Label(copied ? "已复制" : "复制 IP", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 12)
        .textSelection(.enabled)
    }
}

private func formatPeerBytes(_ bytes: UInt64) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(min(bytes, UInt64(Int64.max))), countStyle: .binary)
}

struct NetworkConfigurationView: View {
    @Environment(AppStore.self) private var store
    let profileID: UUID

    var body: some View {
        @Bindable var store = store
        guard let index = store.networks.firstIndex(where: { $0.id == profileID }) else { return AnyView(ContentUnavailableView("网络不存在", systemImage: "questionmark.circle")) }

        return AnyView(VStack(alignment: .leading, spacing: 18) {
            Text("配置")
                .font(.title2.weight(.semibold))

            GroupBox("基本信息") {
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 12) {
                    GridRow {
                        Text("网络名称")
                            .foregroundStyle(.secondary)
                        TextField("例如：家庭网络", text: Binding(get: { store.networks[index].name }, set: { store.networks[index].name = $0 }))
                    }
                    GridRow {
                        Text("主机名")
                            .foregroundStyle(.secondary)
                        TextField("可选", text: Binding(get: { store.networks[index].hostname }, set: { store.networks[index].hostname = $0 }))
                    }
                    GridRow {
                        Text("凭据文件")
                            .foregroundStyle(.secondary)
                        TextField("可选的 credential 文件路径", text: Binding(get: { store.networks[index].credentialFile }, set: { store.networks[index].credentialFile = $0 }))
                    }
                    GridRow {
                        Text("网络接入方式")
                            .foregroundStyle(.secondary)
                        Picker("网络接入方式", selection: Binding(get: { store.networks[index].networkingMethod }, set: { store.networks[index].networkingMethod = $0 })) {
                            Text("手动节点").tag("manual")
                            Text("公共服务器").tag("public_server")
                            Text("自动发现").tag("auto")
                        }
                        .labelsHidden()
                    }
                    GridRow {
                        Text("默认协议")
                            .foregroundStyle(.secondary)
                        Picker("默认协议", selection: Binding(get: { store.networks[index].defaultProtocol }, set: { store.networks[index].defaultProtocol = $0 })) {
                            Text("TCP").tag("tcp")
                            Text("UDP").tag("udp")
                            Text("QUIC").tag("quic")
                            Text("WebSocket").tag("ws")
                            Text("WireGuard").tag("wg")
                        }
                        .labelsHidden()
                    }
                }
                .textFieldStyle(.roundedBorder)
                .padding(.vertical, 6)
            }

            GroupBox("网络身份") {
                VStack(alignment: .leading, spacing: 12) {
                    SecureField("网络密钥", text: Binding(get: { store.networks[index].networkSecret }, set: { store.networks[index].networkSecret = $0 }))
                    Toggle("安全模式", isOn: Binding(get: { store.networks[index].secureModeEnabled }, set: { store.networks[index].secureModeEnabled = $0 }))
                    Toggle("启用加密", isOn: Binding(get: { store.networks[index].enableEncryption }, set: { store.networks[index].enableEncryption = $0 }))
                }
                .textFieldStyle(.roundedBorder)
                .padding(.vertical, 6)
            }

            GroupBox("虚拟地址") {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("通过 DHCP 自动分配 IPv4", isOn: Binding(get: { store.networks[index].usesDHCP }, set: { store.networks[index].usesDHCP = $0 }))
                    TextField("虚拟 IPv4 / 掩码，例如 10.126.126.2/24", text: Binding(get: { store.networks[index].virtualIPv4 }, set: { store.networks[index].virtualIPv4 = $0 }))
                        .disabled(store.networks[index].usesDHCP)
                    Stepper("网络长度：/\(store.networks[index].networkLength)", value: Binding(get: { store.networks[index].networkLength }, set: { store.networks[index].networkLength = $0 }), in: 8...32)
                    Toggle("启用 IPv6", isOn: Binding(get: { store.networks[index].enableIPv6 }, set: { store.networks[index].enableIPv6 = $0 }))
                    Toggle("自动获取 IPv6 公网地址", isOn: Binding(get: { store.networks[index].featureFlags.ipv6PublicAddressAuto }, set: { store.networks[index].featureFlags.ipv6PublicAddressAuto = $0 }))
                }
                .textFieldStyle(.roundedBorder)
                .padding(.vertical, 6)
            }

            StringListEditor(title: "初始节点", placeholder: "tcp://host:11010", values: Binding(get: { store.networks[index].peerURLs }, set: { store.networks[index].peerURLs = $0 }))
            StringListEditor(title: "监听地址", placeholder: "tcp://0.0.0.0:11010", values: Binding(get: { store.networks[index].listenerURLs }, set: { store.networks[index].listenerURLs = $0 }))
            StringListEditor(title: "映射监听地址", placeholder: "可选", values: Binding(get: { store.networks[index].mappedListenerURLs }, set: { store.networks[index].mappedListenerURLs = $0 }))
            StringListEditor(title: "代理网段", placeholder: "例如 10.0.0.0/24 或 10.0.0.0/24->192.168.0.0/24", values: Binding(get: { store.networks[index].proxyCIDRs }, set: { store.networks[index].proxyCIDRs = $0 }))

            GroupBox("路由与服务") {
                VStack(alignment: .leading, spacing: 14) {
                    StringListEditor(title: "出口节点", placeholder: "节点 IPv4 或 IPv6", values: Binding(get: { store.networks[index].exitNodes }, set: { store.networks[index].exitNodes = $0 }))
                    Toggle("启用手动路由", isOn: Binding(get: { store.networks[index].manualRoutesEnabled }, set: { store.networks[index].manualRoutesEnabled = $0 }))
                    StringListEditor(title: "静态路由", placeholder: "例如 192.168.1.0/24", values: Binding(get: { store.networks[index].routes }, set: { store.networks[index].routes = $0 }))
                    Toggle("启用 SOCKS5 服务", isOn: Binding(get: { store.networks[index].socks5Enabled }, set: { store.networks[index].socks5Enabled = $0 }))
                    if store.networks[index].socks5Enabled {
                        TextField("监听地址，例如 socks5://127.0.0.1:1080", text: Binding(get: { store.networks[index].socks5Proxy }, set: { store.networks[index].socks5Proxy = $0 }))
                        Stepper("监听端口：\(store.networks[index].socks5Port)", value: Binding(get: { store.networks[index].socks5Port }, set: { store.networks[index].socks5Port = $0 }), in: 1...65535)
                        LabeledContent("应用连接地址", value: store.networks[index].socks5Endpoint)
                        Text(store.networks[index].noTun
                             ? "无 TUN 模式已启用：其他程序可通过此 SOCKS5 地址访问虚拟局域网。"
                             : "其他程序可通过此 SOCKS5 地址访问虚拟局域网；如不需要虚拟网卡，可同时开启下方的无 TUN 模式。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    StringListEditor(title: "中继网络白名单", placeholder: "网络名称", values: Binding(get: { store.networks[index].relayNetworkWhitelist }, set: { store.networks[index].relayNetworkWhitelist = $0 }))
                    Toggle("启用中继网络白名单", isOn: Binding(get: { store.networks[index].relayNetworkWhitelistEnabled }, set: { store.networks[index].relayNetworkWhitelistEnabled = $0 }))
                }
                .textFieldStyle(.roundedBorder)
                .padding(.vertical, 6)
            }

            GroupBox("发现与性能") {
                VStack(alignment: .leading, spacing: 12) {
                    StringListEditor(title: "STUN 服务器", placeholder: "host:port", values: Binding(get: { store.networks[index].stunServers }, set: { store.networks[index].stunServers = $0 }))
                    StringListEditor(title: "IPv6 STUN 服务器", placeholder: "host:port", values: Binding(get: { store.networks[index].stunServersV6 }, set: { store.networks[index].stunServersV6 = $0 }))
                    Stepper("MTU：\(store.networks[index].mtu)", value: Binding(get: { store.networks[index].mtu }, set: { store.networks[index].mtu = $0 }), in: 576...9000)
                    Toggle("优先低延迟路径", isOn: Binding(get: { store.networks[index].latencyFirst }, set: { store.networks[index].latencyFirst = $0 }))
                    Toggle("启用出口节点能力", isOn: Binding(get: { store.networks[index].enableExitNode }, set: { store.networks[index].enableExitNode = $0 }))
                    Toggle("禁用虚拟网卡（仅代理/转发）", isOn: Binding(get: { store.networks[index].noTun }, set: { store.networks[index].noTun = $0 }))
                    Toggle("禁用 P2P 打洞", isOn: Binding(get: { store.networks[index].disableP2P }, set: { store.networks[index].disableP2P = $0 }))
                    Toggle("禁用中继数据", isOn: Binding(get: { store.networks[index].disableRelayData }, set: { store.networks[index].disableRelayData = $0 }))
                }
                .padding(.vertical, 6)
            }

            GroupBox("VPN Portal") {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("启用 VPN Portal", isOn: Binding(get: { store.networks[index].vpnPortalEnabled }, set: { store.networks[index].vpnPortalEnabled = $0 }))
                    if store.networks[index].vpnPortalEnabled {
                        TextField("客户端网段，例如 10.10.0.0", text: Binding(get: { store.networks[index].vpnPortalClientNetworkAddress }, set: { store.networks[index].vpnPortalClientNetworkAddress = $0 }))
                        Stepper("客户端网络长度：/\(store.networks[index].vpnPortalClientNetworkLength)", value: Binding(get: { store.networks[index].vpnPortalClientNetworkLength }, set: { store.networks[index].vpnPortalClientNetworkLength = $0 }), in: 8...30)
                        Stepper("WireGuard 监听端口：\(store.networks[index].vpnPortalListenPort)", value: Binding(get: { store.networks[index].vpnPortalListenPort }, set: { store.networks[index].vpnPortalListenPort = $0 }), in: 1...65535)
                    }
                }
                .padding(.vertical, 6)
            }

            GroupBox("高级协议选项") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("仅 P2P", isOn: Binding(get: { store.networks[index].featureFlags.p2pOnly }, set: { store.networks[index].featureFlags.p2pOnly = $0 }))
                    Toggle("延迟建立 P2P", isOn: Binding(get: { store.networks[index].featureFlags.lazyP2P }, set: { store.networks[index].featureFlags.lazyP2P = $0 }))
                    Toggle("启用 KCP 代理", isOn: Binding(get: { store.networks[index].featureFlags.enableKCPProxy }, set: { store.networks[index].featureFlags.enableKCPProxy = $0 }))
                    Toggle("启用 QUIC 代理", isOn: Binding(get: { store.networks[index].featureFlags.enableQUICProxy }, set: { store.networks[index].featureFlags.enableQUICProxy = $0 }))
                    Toggle("禁用 TCP 打洞", isOn: Binding(get: { store.networks[index].featureFlags.disableTCPHolePunching }, set: { store.networks[index].featureFlags.disableTCPHolePunching = $0 }))
                    Toggle("禁用 UDP 打洞", isOn: Binding(get: { store.networks[index].featureFlags.disableUDPHolePunching }, set: { store.networks[index].featureFlags.disableUDPHolePunching = $0 }))
                    Toggle("禁用 UPnP", isOn: Binding(get: { store.networks[index].featureFlags.disableUPnP }, set: { store.networks[index].featureFlags.disableUPnP = $0 }))
                    Toggle("启用 UDP 广播中继", isOn: Binding(get: { store.networks[index].featureFlags.enableUDPBroadcastRelay }, set: { store.networks[index].featureFlags.enableUDPBroadcastRelay = $0 }))
                    Toggle("启用 Magic DNS", isOn: Binding(get: { store.networks[index].featureFlags.enableMagicDNS }, set: { store.networks[index].featureFlags.enableMagicDNS = $0 }))
                    Toggle("启用私有模式", isOn: Binding(get: { store.networks[index].featureFlags.enablePrivateMode }, set: { store.networks[index].featureFlags.enablePrivateMode = $0 }))
                    TextField("接收带宽限制（留空不限速）", text: Binding(get: { store.networks[index].instanceReceiveBPSLimit }, set: { store.networks[index].instanceReceiveBPSLimit = $0 }))
                }
                .textFieldStyle(.roundedBorder)
                .padding(.vertical, 6)
            }

            PortForwardEditor(values: Binding(get: { store.networks[index].portForwards }, set: { store.networks[index].portForwards = $0 }))

            HStack {
                Spacer()
                Button("保存配置") { Task { await store.persistProfile(profileID) } }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isBusy)
            }
        })
    }
}

struct StringListEditor: View {
    let title: String
    let placeholder: String
    @Binding var values: [String]

    var body: some View {
        GroupBox(title) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(values.indices, id: \.self) { index in
                    HStack {
                        TextField(placeholder, text: $values[index])
                        Button("删除", systemImage: "minus.circle", role: .destructive) {
                            values.remove(at: index)
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    }
                }
                Button("添加", systemImage: "plus") {
                    values.append("")
                }
                .buttonStyle(.borderless)
            }
            .textFieldStyle(.roundedBorder)
            .padding(.vertical, 6)
        }
    }
}

struct PortForwardEditor: View {
    @Binding var values: [PortForwardRule]

    var body: some View {
        GroupBox("端口转发") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(values.indices, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Picker("协议", selection: $values[index].proto) {
                                Text("TCP").tag("tcp")
                                Text("UDP").tag("udp")
                            }
                            .frame(width: 110)
                            Spacer()
                            Button("删除", systemImage: "minus.circle", role: .destructive) {
                                values.remove(at: index)
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                        }
                        HStack {
                            TextField("绑定地址", text: $values[index].bindIP)
                            TextField("端口", value: $values[index].bindPort, format: .number)
                                .frame(width: 90)
                            Text("→")
                            TextField("目标地址", text: $values[index].destinationIP)
                            TextField("端口", value: $values[index].destinationPort, format: .number)
                                .frame(width: 90)
                        }
                    }
                    .padding(10)
                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                }
                Button("添加端口转发", systemImage: "plus") {
                    values.append(PortForwardRule())
                }
                .buttonStyle(.borderless)
            }
            .textFieldStyle(.roundedBorder)
            .padding(.vertical, 6)
        }
    }
}

struct DiagnosticsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageHeader(title: "诊断", subtitle: "查看节点、连接和路由健康状况")
                ForEach(store.networks.filter { $0.state == .running }) { profile in
                    GroupBox(profile.name) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Label(profile.addressSummary, systemImage: "network")
                                Spacer()
                                Text("\(profile.connectedPeerCount) 个节点")
                                    .foregroundStyle(.secondary)
                            }
                            Divider()
                            HStack(spacing: 24) {
                                TrafficValue(title: "上传", value: profile.uploadBytesPerSecond, icon: "arrow.up")
                                TrafficValue(title: "下载", value: profile.downloadBytesPerSecond, icon: "arrow.down")
                                Label("实时 RPC 数据待接入", systemImage: "clock")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 8)
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 980, alignment: .leading)
        }
    }
}

struct LogsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom) {
                PageHeader(title: "日志", subtitle: "直接查看 EasyTierMac 与核心操作日志")
                Spacer()
                Picker("日志等级", selection: $store.selectedLogLevel) {
                    ForEach(LogLevel.allCases, id: \.self) { level in
                        Text(level.title).tag(level)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 280)
            }
            .padding(28)

            if store.visibleLogs.isEmpty {
                ContentUnavailableView(
                    store.selectedLogLevel == .off ? "日志显示已关闭" : "暂无日志",
                    systemImage: "doc.text.magnifyingglass",
                    description: Text(store.selectedLogLevel == .off ? "将日志等级切换为信息或更详细级别即可查看。" : "核心启动或网络操作后，日志会直接显示在这里。")
                )
            } else {
                List(store.visibleLogs) { entry in
                    LogEntryRow(entry: entry)
                }
                .listStyle(.inset)
            }
        }
        .onChange(of: store.selectedLogLevel) { _, level in
            Task { await store.setLogLevel(level) }
        }
    }
}

struct LogEntryRow: View {
    let entry: LogEntry

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(entry.level.rawValue.uppercased())
                .font(.caption2.monospaced().weight(.semibold))
                .foregroundStyle(entry.level == .warn ? .orange : .secondary)
                .frame(width: 48, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.message)
                    .textSelection(.enabled)
                Text(entry.source)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            Text(entry.date, format: .dateTime.hour().minute().second())
                .font(.caption.monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 7)
    }
}

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    private let storage = EasyTierMacStorage()
    @State private var confirmUninstall = false

    var body: some View {
        Form {
            Section("后台核心") {
                Toggle("登录时启动 EasyTier", isOn: .constant(false))
                Toggle("关闭窗口后继续运行", isOn: .constant(true))
                LabeledContent("本地 RPC 地址", value: "tcp://127.0.0.1:15999")
                LabeledContent("配置目录", value: storage.rootURL.path)
            }
            Section("系统网络组件") {
                LabeledContent("Helper 状态", value: store.helper.statusTitle)
                LabeledContent("按需启动", value: "launchd")
                Text("系统 helper 只负责创建 TUN、配置路由和承载 EasyTier 核心。网络配置保存在用户目录，卸载组件不会删除配置。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Button(store.authorizationInProgress ? "正在处理…" : (store.helper.isInstalled ? "重新安装 / 修复" : "安装系统组件")) {
                        Task { await store.installPrivilegedHelper() }
                    }
                    .disabled(store.authorizationInProgress)
                    Button("重新检测") {
                        store.retryTunDetection()
                    }
                    Spacer()
                    Button("卸载系统组件", role: .destructive) {
                        confirmUninstall = true
                    }
                    .disabled(store.authorizationInProgress || !store.helper.isInstalled)
                }
                if let error = store.errorMessage, !error.isEmpty {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            Section("上游同步") {
                LabeledContent("核心来源", value: "EasyTier/EasyTier")
                LabeledContent("接入状态", value: "官方 FFI 动态加载")
                Text("SwiftUI 层不复制上游网络核心；更新 EasyTier 时更新源码快照、FFI 和协议映射，再运行同步脚本与自测。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("界面") {
                Toggle("在菜单栏显示 EasyTier", isOn: .constant(true))
                Picker("外观", selection: .constant(0)) {
                    Text("跟随系统").tag(0)
                    Text("浅色").tag(1)
                    Text("深色").tag(2)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("设置")
        .confirmationDialog("卸载 EasyTier 系统组件？", isPresented: $confirmUninstall, titleVisibility: .visible) {
            Button("卸载并停止核心", role: .destructive) {
                Task { await store.uninstallPrivilegedHelper() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("这会停止当前核心并删除系统 helper、动态库和 launchd 配置，但不会删除网络配置。以后可从这里重新安装。")
        }
    }
}

struct MenuBarView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text("核心：\(store.coreState.title)")
            .font(.headline)

        Button(store.isGlobalRunning ? "停止核心" : "启动核心") {
            store.toggleGlobal()
        }
        .disabled(store.isBusy)

        Divider()

        if store.networks.isEmpty {
            Text("暂无网络配置")
                .foregroundStyle(.secondary)
        } else {
            ForEach(store.networks) { profile in
                Menu {
                    Button(profile.enabled ? "停用此网络" : "启用此网络") {
                        store.toggleNetwork(profile.id)
                    }
                    .disabled(store.isBusy)

                    if profile.socks5Enabled {
                        Button {
                            copyPeerAddress(profile.socks5Endpoint)
                        } label: {
                            Label("复制 SOCKS5：\(profile.socks5Endpoint)", systemImage: "network.badge.shield.half.filled")
                        }
                    }

                    Divider()
                    if profile.peers.isEmpty {
                        Text(profile.state == .running ? "暂无已连接节点" : "网络未运行")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("已连接节点")
                        ForEach(profile.peers) { peer in
                            Button {
                                copyPeerAddress(peer.copyableIP)
                            } label: {
                                Label("\(peer.displayName) · \(peer.copyableIP)", systemImage: "doc.on.doc")
                            }
                        }
                    }
                } label: {
                    Label {
                        Text("\(profile.name) · \(profile.state.title)")
                    } icon: {
                        Image(systemName: profile.state.icon)
                    }
                }
            }
        }

        Divider()

        Button("打开 EasyTier") {
            openMainWindow()
        }

        Button("退出 EasyTierMac", role: .destructive) {
            NSApplication.shared.terminate(nil)
        }

        Text("\(store.activeNetworkCount) 个网络运行中 · \(store.connectedPeerCount) 个节点")
            .foregroundStyle(.secondary)
        .onChange(of: store.showTunSetup) { _, isPresented in
            if isPresented {
                openMainWindow()
            }
        }
    }

    private func copyPeerAddress(_ address: String) {
        let value = address.split(separator: "/").first.map(String.init) ?? address
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }

    private func openMainWindow() {
        openWindow(id: "main")
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

struct PageHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.largeTitle.weight(.bold))
            Text(subtitle)
                .foregroundStyle(.secondary)
        }
    }
}

struct MetricCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text(value)
                .font(.title2.weight(.semibold))
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct StatusCard: View {
    let profile: NetworkProfile

    var body: some View {
        GroupBox("状态") {
            HStack(spacing: 10) {
                Image(systemName: profile.state.icon)
                    .font(.title2)
                    .foregroundStyle(profile.state == .running ? .green : .orange)
                VStack(alignment: .leading, spacing: 3) {
                    Text(profile.state.title)
                        .font(.headline)
                    Text(profile.lastError ?? "状态正常")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
        }
    }
}

struct TrafficValue: View {
    let title: String
    let value: Int
    let icon: String

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(byteRate(value))
                    .font(.headline.monospacedDigit())
            }
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(.blue)
        }
    }

    private func byteRate(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) B/s" }
        if bytes < 1024 * 1024 { return "\(bytes / 1024) KB/s" }
        return String(format: "%.1f MB/s", Double(bytes) / 1024 / 1024)
    }
}

struct ActivityRow: View {
    let activity: ActivityItem

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: activity.isError ? "xmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(activity.isError ? .red : .green)
            VStack(alignment: .leading, spacing: 3) {
                Text(activity.title)
                    .font(.subheadline.weight(.medium))
                Text(activity.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(activity.date, style: .time)
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 9)
    }
}
