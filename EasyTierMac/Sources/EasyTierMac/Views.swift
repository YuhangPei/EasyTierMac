import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        NavigationSplitView {
            SidebarView()
        } detail: {
            DetailView()
        }
        .navigationSplitViewStyle(.balanced)
        .task {
            await store.bootstrap()
        }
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
                "全局运行",
                isOn: Binding(
                    get: { store.isGlobalRunning },
                    set: { _ in store.toggleGlobal() }
                )
            )
            .toggleStyle(.switch)
            .disabled(store.isBusy)

            Text(store.coreState.title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
    }

    private var statusColor: Color {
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
            }
            .padding(28)
            .frame(maxWidth: 980, alignment: .leading)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(store.isGlobalRunning ? "停止全部网络" : "启动全部网络") {
                    store.toggleGlobal()
                }
                .disabled(store.isBusy)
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
                    .disabled(store.isBusy || !store.isGlobalRunning)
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
                    Toggle("启用 IPv6", isOn: Binding(get: { store.networks[index].enableIPv6 }, set: { store.networks[index].enableIPv6 = $0 }))
                }
                .textFieldStyle(.roundedBorder)
                .padding(.vertical, 6)
            }

            StringListEditor(title: "初始节点", placeholder: "tcp://host:11010", values: Binding(get: { store.networks[index].peerURLs }, set: { store.networks[index].peerURLs = $0 }))
            StringListEditor(title: "监听地址", placeholder: "tcp://0.0.0.0:11010", values: Binding(get: { store.networks[index].listenerURLs }, set: { store.networks[index].listenerURLs = $0 }))
            StringListEditor(title: "映射监听地址", placeholder: "可选", values: Binding(get: { store.networks[index].mappedListenerURLs }, set: { store.networks[index].mappedListenerURLs = $0 }))

            GroupBox("路由与服务") {
                VStack(alignment: .leading, spacing: 14) {
                    StringListEditor(title: "出口节点", placeholder: "节点 IPv4 或 IPv6", values: Binding(get: { store.networks[index].exitNodes }, set: { store.networks[index].exitNodes = $0 }))
                    StringListEditor(title: "静态路由", placeholder: "例如 192.168.1.0/24", values: Binding(get: { store.networks[index].routes }, set: { store.networks[index].routes = $0 }))
                    TextField("SOCKS5 代理地址（可选）", text: Binding(get: { store.networks[index].socks5Proxy }, set: { store.networks[index].socks5Proxy = $0 }))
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
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: "日志", subtitle: "记录核心启动、网络连接和配置错误")
                .padding(28)
            List(store.activities) { activity in
                ActivityRow(activity: activity)
            }
            .listStyle(.inset)
        }
    }
}

struct SettingsView: View {
    var body: some View {
        Form {
            Section("后台核心") {
                Toggle("登录时启动 EasyTier", isOn: .constant(false))
                Toggle("关闭窗口后继续运行", isOn: .constant(true))
                LabeledContent("本地 RPC 地址", value: "tcp://127.0.0.1:15999")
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
    }
}

struct MenuBarView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(store.isGlobalRunning ? "停止全部网络" : "启动全部网络") {
            store.toggleGlobal()
        }
        .disabled(store.isBusy)

        Divider()

        Button("打开 EasyTier") {
            openWindow(id: "main")
        }

        Text("\(store.activeNetworkCount) 个网络运行中")
            .foregroundStyle(.secondary)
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
