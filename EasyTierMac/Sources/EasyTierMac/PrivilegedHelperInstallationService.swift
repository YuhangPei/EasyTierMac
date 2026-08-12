import Foundation

enum PrivilegedHelperInstallationError: LocalizedError, Sendable {
    case bundledHelperMissing
    case installationFailed(String)
    case authorizationTimedOut

    var errorDescription: String? {
        switch self {
        case .bundledHelperMissing:
            "应用包中没有包含 EasyTierPrivilegedHelper，请重新打包。"
        case .installationFailed(let message):
            "系统 helper 安装失败：\(message)"
        case .authorizationTimedOut:
            "管理员授权超时。请关闭安装窗口后重试。"
        }
    }
}

enum PrivilegedHelperInstallationService {
    static let label = HelperSocketClient.label
    static let helperPath = "/Library/PrivilegedHelperTools/EasyTierPrivilegedHelper"
    static let ffiPath = "/Library/PrivilegedHelperTools/libeasytier_ffi.dylib"
    static let daemonPath = "/Library/LaunchDaemons/\(label).plist"

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: helperPath) &&
            FileManager.default.fileExists(atPath: ffiPath) &&
            FileManager.default.fileExists(atPath: daemonPath)
    }

    static func install() async throws {
        let bundledHelper = Bundle.main.bundleURL.appendingPathComponent("Contents/Library/PrivilegedHelperTools/EasyTierPrivilegedHelper")
        guard FileManager.default.isExecutableFile(atPath: bundledHelper.path) else {
            throw PrivilegedHelperInstallationError.bundledHelperMissing
        }
        let bundledFFI = Bundle.main.bundleURL.appendingPathComponent("Contents/Library/PrivilegedHelperTools/libeasytier_ffi.dylib")
        guard FileManager.default.fileExists(atPath: bundledFFI.path) else {
            throw PrivilegedHelperInstallationError.bundledHelperMissing
        }

        let temporaryPlist = FileManager.default.temporaryDirectory.appendingPathComponent("\(label).plist")
        let temporaryScript = FileManager.default.temporaryDirectory.appendingPathComponent("\(label)-install.sh")
        try makeDaemonPlist().write(to: temporaryPlist, atomically: true, encoding: .utf8)

        let uid = getuid()
        let script = """
        /bin/mkdir -p /Library/PrivilegedHelperTools
        /usr/bin/install -m 755 \(shellQuote(bundledHelper.path)) \(shellQuote(helperPath))
        /usr/bin/install -m 755 \(shellQuote(bundledFFI.path)) \(shellQuote(ffiPath))
        /usr/sbin/chown root:wheel \(shellQuote(helperPath)) \(shellQuote(ffiPath))
        /usr/bin/install -m 644 \(shellQuote(temporaryPlist.path)) \(shellQuote(daemonPath))
        /usr/sbin/chown root:wheel \(shellQuote(daemonPath))
        /bin/launchctl bootout system/\(label) 2>/dev/null || true
        /bin/launchctl bootstrap system \(shellQuote(daemonPath))
        /usr/bin/touch \(shellQuote("/tmp/easytiermac-\(uid)-installed"))
        """
        try script.write(to: temporaryScript, atomically: true, encoding: .utf8)
        defer {
            try? FileManager.default.removeItem(at: temporaryPlist)
            try? FileManager.default.removeItem(at: temporaryScript)
        }

        let result = try await runAppleScript("do shell script \"/bin/sh \(appleScriptQuote(temporaryScript.path))\" with administrator privileges")
        guard result.status == 0 else {
            throw PrivilegedHelperInstallationError.installationFailed(result.error.isEmpty ? "管理员授权未完成" : result.error)
        }
    }

    static func uninstall() async throws {
        let temporaryScript = FileManager.default.temporaryDirectory.appendingPathComponent("(label)-uninstall.sh")
        let uid = getuid()
        let script = """
        /bin/launchctl bootout system/\(label) 2>/dev/null || true
        /bin/rm -f \(shellQuote(helperPath)) \(shellQuote(ffiPath)) \(shellQuote(daemonPath)) \(shellQuote(HelperSocketClient.socketPath)) \(shellQuote("/tmp/easytiermac-\(uid)-installed"))
        """
        try script.write(to: temporaryScript, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: temporaryScript) }

        let result = try await runAppleScript("do shell script \"/bin/sh \(appleScriptQuote(temporaryScript.path))\" with administrator privileges")
        guard result.status == 0 else {
            throw PrivilegedHelperInstallationError.installationFailed(result.error.isEmpty ? "管理员授权未完成" : result.error)
        }
    }

    private final class ProcessCompletionState: @unchecked Sendable {
        let lock = NSLock()
        var finished = false
        var timeoutWorkItem: DispatchWorkItem?
    }

    private static func makeDaemonPlist() -> String {
        let socket = HelperSocketClient.socketPath
        let uid = getuid()
        let gid = getgid()
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        <key>Label</key><string>\(label)</string>
        <key>ProgramArguments</key><array>
        <string>\(helperPath)</string><string>--daemon</string><string>--socket</string><string>\(socket)</string>
        <string>--uid</string><string>\(uid)</string><string>--gid</string><string>\(gid)</string>
        <string>--ffi</string><string>\(ffiPath)</string>
        </array>
        <key>UserName</key><string>root</string>
        <key>GroupName</key><string>wheel</string>
        <key>RunAtLoad</key><false/>
        <key>KeepAlive</key><false/>
        <key>ThrottleInterval</key><integer>2</integer>
        <key>inetdCompatibility</key><dict><key>Wait</key><true/></dict>
        <key>Sockets</key><dict><key>Listener</key><dict>
        <key>SockFamily</key><string>Unix</string><key>SockPathName</key><string>\(socket)</string>
        <key>SockPathMode</key><integer>438</integer><key>SockPathOwner</key><integer>\(uid)</integer><key>SockPathGroup</key><integer>\(gid)</integer>
        </dict></dict>
        </dict></plist>
        """
    }

    private static func shellQuote(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    private static func appleScriptQuote(_ value: String) -> String {
        "\\\"\(value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\\\""
    }

    private static func runAppleScript(_ source: String) async throws -> (status: Int32, error: String) {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            let output = Pipe()
            let error = Pipe()
            let state = ProcessCompletionState()

            @Sendable func finish(_ result: Result<(status: Int32, error: String), Error>) {
                state.lock.lock()
                guard !state.finished else {
                    state.lock.unlock()
                    return
                }
                state.finished = true
                state.lock.unlock()
                state.timeoutWorkItem?.cancel()
                switch result {
                case .success(let value): continuation.resume(returning: value)
                case .failure(let error): continuation.resume(throwing: error)
                }
            }

            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", source]
            process.standardOutput = output
            process.standardError = error
            process.terminationHandler = { process in
                let data = error.fileHandleForReading.readDataToEndOfFile()
                finish(.success((process.terminationStatus, String(data: data, encoding: .utf8) ?? "")))
            }
            do {
                try process.run()
                state.timeoutWorkItem = DispatchWorkItem {
                    guard process.isRunning else { return }
                    process.terminate()
                    finish(.failure(PrivilegedHelperInstallationError.authorizationTimedOut))
                }
                if let timeoutWorkItem = state.timeoutWorkItem {
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 60, execute: timeoutWorkItem)
                }
            } catch {
                finish(.failure(error))
            }
        }
    }
}
