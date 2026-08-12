import Darwin
import Foundation
import launch

private struct HelperNetworkConfiguration: Codable {
    let name: String
    let toml: String
}

private struct HelperRequest: Codable {
    let command: String
    let networks: [HelperNetworkConfiguration]
    let level: String?
}

private struct HelperPeerStatus: Codable {
    let id: String
    let peerID: UInt64
    let hostname: String
    let virtualIPv4: String
    let version: String
    let copyableIP: String
    let routeCost: Int
    let connectionType: String
    let latencyMilliseconds: Double?
    let lossRate: Double?
    let transmittedBytes: UInt64
    let receivedBytes: UInt64
}

private struct HelperNetworkStatus: Codable {
    let name: String
    let running: Bool
    let errorMessage: String?
    let virtualIPv4: String
    let nodeVersion: String
    let deviceName: String
    let peers: [HelperPeerStatus]
    let transmittedBytes: UInt64
    let receivedBytes: UInt64
    let events: [String]
}

private struct HelperResponse: Codable {
    let protocolVersion: Int
    let ok: Bool
    let running: Bool
    let error: String?
    let networks: [HelperNetworkStatus]

    static func success(running: Bool, networks: [HelperNetworkStatus] = []) -> HelperResponse {
        HelperResponse(protocolVersion: 5, ok: true, running: running, error: nil, networks: networks)
    }

    static func failure(_ error: String) -> HelperResponse {
        HelperResponse(protocolVersion: 5, ok: false, running: false, error: error, networks: [])
    }
}

private struct FFIKeyValuePair {
    var key: UnsafePointer<CChar>?
    var value: UnsafePointer<CChar>?
}

private struct EasyTierFFIFunctions: @unchecked Sendable {
    typealias ParseConfig = @convention(c) (UnsafePointer<CChar>) -> Int32
    typealias RunNetwork = @convention(c) (UnsafePointer<CChar>) -> Int32
    typealias RetainNetworks = @convention(c) (UnsafePointer<UnsafePointer<CChar>?>?, Int) -> Int32
    typealias ListNetworks = @convention(c) (UnsafeMutableRawPointer?, Int) -> Int32
    typealias CallJSONRPC = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>, UnsafePointer<CChar>?, UnsafePointer<CChar>, UnsafeMutablePointer<UnsafePointer<CChar>?>) -> Int32
    typealias GetError = @convention(c) (UnsafeMutablePointer<UnsafePointer<CChar>?>) -> Void
    typealias FreeString = @convention(c) (UnsafePointer<CChar>?) -> Void

    let parseConfig: ParseConfig
    let runNetwork: RunNetwork
    let retainNetworks: RetainNetworks
    let listNetworks: ListNetworks
    let collectNetworkInfos: ListNetworks
    let callJSONRPC: CallJSONRPC
    let getError: GetError
    let freeString: FreeString

    init(handle: UnsafeMutableRawPointer) throws {
        func resolve<T>(_ name: String, as type: T.Type) throws -> T {
            guard let symbol = name.withCString({ dlsym(handle, $0) }) else {
                throw HelperError("EasyTier FFI 缺少函数：\(name)")
            }
            return unsafeBitCast(symbol, to: type)
        }
        parseConfig = try resolve("parse_config", as: ParseConfig.self)
        runNetwork = try resolve("run_network_instance", as: RunNetwork.self)
        retainNetworks = try resolve("retain_network_instance", as: RetainNetworks.self)
        listNetworks = try resolve("list_instance", as: ListNetworks.self)
        collectNetworkInfos = try resolve("collect_network_infos", as: ListNetworks.self)
        callJSONRPC = try resolve("call_json_rpc", as: CallJSONRPC.self)
        getError = try resolve("get_error_msg", as: GetError.self)
        freeString = try resolve("free_string", as: FreeString.self)
    }
}

private struct HelperError: Error, LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

private final class CoreHost {
    private let ffi: EasyTierFFIFunctions
    private var running = false

    init(libraryPath: String) throws {
        guard let handle = libraryPath.withCString({ dlopen($0, RTLD_NOW | RTLD_LOCAL) }) else {
            throw HelperError("找不到 EasyTier FFI：\(libraryPath)")
        }
        do {
            ffi = try EasyTierFFIFunctions(handle: handle)
        } catch {
            dlclose(handle)
            throw error
        }
    }

    func handle(_ request: HelperRequest) -> HelperResponse {
        do {
            switch request.command {
            case "ping", "status":
                return .success(running: running, networks: try status())
            case "start", "restart":
                try stop()
                for network in request.networks {
                    try validate(network.toml)
                    try run(network.toml)
                }
                running = true
                return .success(running: true, networks: try status())
            case "stop":
                try stop()
                return .success(running: false)
            case "set_log_level":
                if let level = request.level {
                    try setLogLevel(level)
                }
                return .success(running: running, networks: try status())
            default:
                return .failure("未知 helper 命令：\(request.command)")
            }
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    private func validate(_ toml: String) throws {
        guard !toml.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw HelperError("TOML 配置不能为空")
        }
        try toml.withCString { pointer in try check(ffi.parseConfig(pointer)) }
    }

    private func run(_ toml: String) throws {
        try toml.withCString { pointer in try check(ffi.runNetwork(pointer)) }
    }

    private func stop() throws {
        try check(ffi.retainNetworks(nil, 0))
        running = false
    }

    private func setLogLevel(_ level: String) throws {
        let upstream: String
        switch level {
        case "off": upstream = "DISABLED"
        case "warn": upstream = "WARNING"
        case "debug": upstream = "DEBUG"
        case "trace": upstream = "TRACE"
        default: upstream = "INFO"
        }
        var response: UnsafePointer<CChar>?
        let status = "api.logger.LoggerRpcService".withCString { service in
            "set_logger_config".withCString { method in
                "{\"level\":\"\(upstream)\"}".withCString { payload in
                    ffi.callJSONRPC(service, method, nil, payload, &response)
                }
            }
        }
        if let response { ffi.freeString(response) }
        if status < 0 {
            let message = lastError()
            if !message.localizedCaseInsensitiveContains("logger is not initialized") { throw HelperError(message) }
        }
    }

    private func status() throws -> [HelperNetworkStatus] {
        var pairs = Array(repeating: FFIKeyValuePair(key: nil, value: nil), count: 128)
        let count = pairs.withUnsafeMutableBufferPointer { buffer in
            ffi.collectNetworkInfos(buffer.baseAddress.map { UnsafeMutableRawPointer($0) }, buffer.count)
        }
        try check(count)
        var result: [HelperNetworkStatus] = []
        for index in 0..<min(Int(count), pairs.count) {
            defer { freePair(pairs[index]) }
            guard let key = pairs[index].key, let value = pairs[index].value,
                  let data = String(cString: value).data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            result.append(snapshot(name: String(cString: key), object: object))
        }
        return result
    }

    private func snapshot(name: String, object: [String: Any]) -> HelperNetworkStatus {
        let running = object["running"] as? Bool ?? false
        let events = object["events"] as? [String] ?? []
        let eventState = tunEventState(events)
        let error = (object["error_msg"] as? String) ?? eventState.error
        let configuredDevice = object["dev_name"] as? String ?? ""
        let device = eventState.device ?? configuredDevice
        var virtualIPv4 = ""
        var version = ""
        if let node = object["my_node_info"] as? [String: Any] {
            virtualIPv4 = ipv4(node["virtual_ipv4"])
            version = node["version"] as? String ?? ""
        }
        var peers: [HelperPeerStatus] = []
        var txTotal: UInt64 = 0
        var rxTotal: UInt64 = 0
        if let pairs = object["peer_route_pairs"] as? [[String: Any]] {
            for pair in pairs {
                guard let route = pair["route"] as? [String: Any] else { continue }
                let peer = pair["peer"] as? [String: Any]
                let peerID = uint64(route["peer_id"] ?? peer?["peer_id"]) ?? 0
                let peerIP = ipv4(route["ipv4_addr"])
                let hostname = route["hostname"] as? String ?? ""
                var tx: UInt64 = 0
                var rx: UInt64 = 0
                var latency: Double?
                var loss: Double?
                var remoteIP = ""
                if let connections = peer?["conns"] as? [[String: Any]] {
                    for connection in connections {
                        if connection["is_closed"] as? Bool == true { continue }
                        if let stats = connection["stats"] as? [String: Any] {
                            tx &+= uint64(stats["tx_bytes"]) ?? 0
                            rx &+= uint64(stats["rx_bytes"]) ?? 0
                            if let value = double(stats["latency_us"]) { latency = min(latency ?? value, value) }
                        }
                        if let value = double(connection["loss_rate"]) { loss = max(loss ?? value, value) }
                        if remoteIP.isEmpty, let tunnel = connection["tunnel"] as? [String: Any] {
                            remoteIP = host(tunnel["resolved_remote_addr"] ?? tunnel["remote_addr"])
                        }
                    }
                }
                let nextHop = uint64(route["next_hop_peer_id"]) ?? peerID
                peers.append(HelperPeerStatus(
                    id: "\(peerID)-\(peerIP)-\(hostname)", peerID: peerID, hostname: hostname,
                    virtualIPv4: peerIP, version: route["version"] as? String ?? "",
                    copyableIP: peerIP.isEmpty ? remoteIP : peerIP,
                    routeCost: Int(uint64(route["cost"]) ?? 0), connectionType: nextHop == peerID ? "直连" : "中继",
                    latencyMilliseconds: latency.map { $0 / 1000 }, lossRate: loss,
                    transmittedBytes: tx, receivedBytes: rx
                ))
                txTotal &+= tx
                rxTotal &+= rx
            }
        }
        return HelperNetworkStatus(name: name, running: running, errorMessage: error, virtualIPv4: virtualIPv4,
                                   nodeVersion: version, deviceName: device, peers: peers,
                                   transmittedBytes: txTotal, receivedBytes: rxTotal, events: events)
    }

    private func tunEventState(_ events: [String]) -> (device: String?, error: String?) {
        var device: String?
        var error: String?
        for rawEvent in events {
            guard let data = rawEvent.data(using: .utf8),
                  let envelope = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let event = envelope["event"] as? [String: Any] else { continue }
            if let ready = event["TunDeviceReady"] as? String, !ready.isEmpty {
                device = ready
            }
            if let failed = event["TunDeviceError"] as? String, !failed.isEmpty {
                error = "TUN：\(failed)"
            }
        }
        return (device, error)
    }

    private func check(_ status: Int32) throws {
        guard status >= 0 else { throw HelperError(lastError()) }
    }

    private func lastError() -> String {
        var pointer: UnsafePointer<CChar>?
        ffi.getError(&pointer)
        guard let pointer else { return "EasyTier FFI 调用失败" }
        let message = String(cString: pointer)
        ffi.freeString(pointer)
        return message
    }

    private func freePair(_ pair: FFIKeyValuePair) {
        if let key = pair.key { ffi.freeString(key) }
        if let value = pair.value { ffi.freeString(value) }
    }

    private func uint64(_ value: Any?) -> UInt64? {
        if let value = value as? UInt64 { return value }
        if let value = value as? Int { return value >= 0 ? UInt64(value) : nil }
        if let value = value as? NSNumber { return value.uint64Value }
        if let value = value as? String { return UInt64(value) }
        return nil
    }

    private func double(_ value: Any?) -> Double? {
        if let value = value as? Double { return value }
        if let value = value as? NSNumber { return value.doubleValue }
        if let value = value as? String { return Double(value) }
        return nil
    }

    private func ipv4(_ value: Any?) -> String {
        guard let inet = value as? [String: Any] else { return "" }
        let address = (inet["address"] as? [String: Any]) ?? inet
        guard let number = uint64(address["addr"]), number <= UInt64(UInt32.max) else { return "" }
        let value = UInt32(number)
        return "\((value >> 24) & 255).\((value >> 16) & 255).\((value >> 8) & 255).\(value & 255)/\(uint64(inet["network_length"]) ?? 24)"
    }

    private func host(_ value: Any?) -> String {
        guard let dictionary = value as? [String: Any], let raw = dictionary["url"] as? String else { return "" }
        return URL(string: raw)?.host ?? raw
    }
}

@main
struct EasyTierPrivilegedHelperMain {
    static func main() {
        do {
            let arguments = CommandLine.arguments
            let socketPath = value(after: "--socket", in: arguments) ?? "/tmp/easytiermac-\(getuid()).sock"
            let allowedUID = uid(after: "--uid", in: arguments) ?? getuid()
            let ffiPath = value(after: "--ffi", in: arguments) ?? "/Library/PrivilegedHelperTools/libeasytier_ffi.dylib"
            let host = try CoreHost(libraryPath: ffiPath)
            let launchSocket: (fd: Int32, listening: Bool)
            if let socket = stdioSocket() {
                launchSocket = socket
            } else if let fd = try launchdListener() {
                launchSocket = (fd, true)
            } else {
                launchSocket = (try makeListener(path: socketPath), true)
            }
            defer { close(launchSocket.fd) }
            if launchSocket.listening {
                serve(listener: launchSocket.fd, allowedUID: allowedUID, host: host)
            } else {
                _ = serve(client: launchSocket.fd, allowedUID: allowedUID, host: host)
            }
        } catch {
            let message = "EasyTierPrivilegedHelper: \(error.localizedDescription)\n"
            FileHandle.standardError.write(Data(message.utf8))
            try? message.data(using: .utf8)?.write(to: URL(fileURLWithPath: "/tmp/easytiermac-helper-error.log"), options: .atomic)
            exit(1)
        }
    }

    private static func serve(listener: Int32, allowedUID: uid_t, host: CoreHost) {
        while true {
            var pollfd = Darwin.pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
            // The descriptor is supplied by launchd and remains the helper's
            // activation endpoint. Do not probe the FFI here to decide whether
            // the process is idle: immediately after `start`, the upstream
            // runtime may not have published its instance snapshot yet, and a
            // transient empty/error snapshot must not tear down the helper (and
            // with it every TUN instance owned by the helper).
            let result = Darwin.poll(&pollfd, 1, -1)
            if result < 0 {
                // A signal delivered by the EasyTier runtime or by launchd can
                // interrupt poll(). The listener is still valid; returning
                // here makes launchd tear down the helper immediately after a
                // successful request, which also stops all network instances.
                if errno == EINTR {
                    continue
                }
                usleep(100_000)
                continue
            }
            if result == 0 { continue }
            let client = accept(listener, nil, nil)
            guard client >= 0 else { continue }
            let shouldExit = serve(client: client, allowedUID: allowedUID, host: host)
            close(client)
            if shouldExit { return }
        }
    }

    private static func serve(client: Int32, allowedUID: uid_t, host: CoreHost) -> Bool {
        guard isAllowed(client, uid: allowedUID) else {
            writeResponse(.failure("拒绝未授权用户的 helper 请求"), to: client)
            return false
        }
        guard let data = readLine(from: client), let request = try? JSONDecoder().decode(HelperRequest.self, from: data) else {
            writeResponse(.failure("helper 请求格式无效"), to: client)
            return false
        }
        writeResponse(host.handle(request), to: client)
        // A stopped core no longer needs a privileged process. Exiting after
        // the response lets launchd reactivate the helper on the next request.
        return request.command == "stop"
    }

    private static func isAllowed(_ descriptor: Int32, uid: uid_t) -> Bool {
        var peerUID: uid_t = 0
        var peerGID: gid_t = 0
        return getpeereid(descriptor, &peerUID, &peerGID) == 0 && peerUID == uid
    }

    private static func writeResponse(_ response: HelperResponse, to descriptor: Int32) {
        guard var data = try? JSONEncoder().encode(response) else { return }
        data.append(10)
        data.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            _ = Darwin.write(descriptor, base, bytes.count)
        }
    }

    private static func readLine(from descriptor: Int32) -> Data? {
        var data = Data()
        var byte: UInt8 = 0
        while data.count < 8 * 1024 * 1024 {
            let count = Darwin.read(descriptor, &byte, 1)
            if count <= 0 { return data.isEmpty ? nil : data }
            if byte == 10 { return data }
            data.append(byte)
        }
        return nil
    }

    private static func makeListener(path: String) throws -> Int32 {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw HelperError("无法创建 helper socket") }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        path.withCString { source in
            withUnsafeMutableBytes(of: &address.sun_path) { destination in
                destination.copyBytes(from: UnsafeRawBufferPointer(start: source, count: min(path.utf8.count, destination.count - 1)))
            }
        }
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(descriptor, $0, length) }
        }
        guard result == 0 else {
            close(descriptor)
            throw HelperError("无法绑定 helper socket：\(String(cString: strerror(errno)) )")
        }
        path.withCString { _ = chmod($0, mode_t(0o666)) }
        guard listen(descriptor, 16) == 0 else {
            close(descriptor)
            throw HelperError("无法监听 helper socket")
        }
        return descriptor
    }

    private static func launchdListener() throws -> Int32? {
        // launch_activate_socket uses an out-parameter typed as `int **` in
        // the C API. Swift imports it as a non-optional pointer, so provide a
        // harmless placeholder; launchd replaces it with its allocated array
        // on success.
        var descriptors = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
        var count = 0
        let result = "Listener".withCString { name in
            launch_activate_socket(name, &descriptors, &count)
        }
        guard result == 0 else {
            descriptors.deallocate()
            if result != ESRCH {
                throw HelperError("launchd 无法激活 Listener socket：\(String(cString: strerror(result))) (\(result))")
            }
            return nil
        }
        guard count > 0 else {
            throw HelperError("launchd Listener socket 没有返回文件描述符")
        }
        let listener = descriptors[0]
        free(descriptors)
        return listener
    }

    private static func stdioSocket() -> (fd: Int32, listening: Bool)? {
        for descriptor in 0..<3 {
            var address = sockaddr_un()
            var addressLength = socklen_t(MemoryLayout<sockaddr_un>.size)
            let addressResult = withUnsafeMutablePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    getsockname(Int32(descriptor), $0, &addressLength)
                }
            }
            guard addressResult == 0, address.sun_family == sa_family_t(AF_UNIX) else { continue }
            // The installed launchd plist uses inetdCompatibility/Wait=true.
            // In that mode launchd hands the daemon the listening socket and
            // expects the daemon to accept requests and stay alive while the
            // core is running. Serving this descriptor as a one-shot client
            // makes the helper exit immediately after `start`, which also
            // tears down every EasyTier instance it owns.
            return (Int32(descriptor), true)
        }
        return nil
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    private static func uid(after flag: String, in arguments: [String]) -> uid_t? {
        guard let value = value(after: flag, in: arguments), let number = UInt32(value) else { return nil }
        return uid_t(number)
    }
}
