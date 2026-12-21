import Cocoa
import Darwin
import SwiftUI

// MARK: - Models

enum MoleTerminalApp: String, CaseIterable, Identifiable {
    case auto = "auto"
    case terminal = "Terminal"
    case iterm = "iTerm"
    case ghostty = "Ghostty"
    case warp = "Warp"
    case wezterm = "WezTerm"
    case kitty = "kitty"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "自动检测"
        case .terminal: return "终端 (Terminal)"
        case .iterm: return "iTerm2"
        case .ghostty: return "Ghostty"
        case .warp: return "Warp"
        case .wezterm: return "WezTerm"
        case .kitty: return "Kitty"
        }
    }

    var appPaths: [String] {
        switch self {
        case .auto: return []
        case .terminal: return ["/System/Applications/Utilities/Terminal.app"]
        case .iterm: return ["/Applications/iTerm.app", NSHomeDirectory() + "/Applications/iTerm.app"]
        case .ghostty: return ["/Applications/Ghostty.app", NSHomeDirectory() + "/Applications/Ghostty.app"]
        case .warp: return ["/Applications/Warp.app", NSHomeDirectory() + "/Applications/Warp.app"]
        case .wezterm: return ["/Applications/WezTerm.app", NSHomeDirectory() + "/Applications/WezTerm.app"]
        case .kitty: return ["/Applications/kitty.app", NSHomeDirectory() + "/Applications/kitty.app"]
        }
    }

    var isInstalled: Bool {
        if self == .auto { return true }
        return appPaths.contains { FileManager.default.fileExists(atPath: $0) }
    }
}

struct MoleHistorySession: Identifiable {
    let id: String
    let timestamp: String
    let action: String
    let summary: String
    let freed: String
}

struct MoleHistoryDeletion: Identifiable {
    let id: String
    let timestamp: String
    let path: String
    let size: String
}

struct MoleActionSpec {
    let title: String
    let subtitle: String
    let icon: String
    let tint: Color
    let command: String
    let dryRunArgs: [String]?
}

struct MoleUninstallApp: Identifiable, Equatable {
    let id: String
    let name: String
    let bundleID: String
    let source: String
    let uninstallName: String
    let path: String
    let size: String
    let icon: NSImage

    static func == (lhs: MoleUninstallApp, rhs: MoleUninstallApp) -> Bool {
        lhs.id == rhs.id && lhs.size == rhs.size
    }
}

private struct MoleUninstallAppDTO: Decodable {
    let name: String
    let bundle_id: String?
    let source: String?
    let uninstall_name: String?
    let path: String
    let size: String?
}

// MARK: - Mole CLI Runner & Store

final class MoleModel: ObservableObject {
    static let shared = MoleModel()

    private let terminalPrefKey = "MacKit.Mole.PreferredTerminal.v1"

    @Published var binaryPath: String? = nil
    @Published var version: String = ""
    @Published var diskFreeText: String = "--"
    @Published var logsDirectory: String = NSHomeDirectory() + "/Library/Logs/mole"

    // Live embedded preview runner
    @Published var isRunningPreview: Bool = false
    @Published var previewTitle: String = ""
    @Published var previewCommand: String = ""
    @Published var previewFollowUpCommand: String? = nil
    @Published var previewOutput: String = ""
    @Published var previewExitCode: Int32? = nil

    // History
    @Published var isLoadingHistory: Bool = false
    @Published var sessions: [MoleHistorySession] = []
    @Published var deletions: [MoleHistoryDeletion] = []

    // In-popover GUI Uninstaller (100% powered by official `mo uninstall`)
    @Published var uninstallApps: [MoleUninstallApp] = []
    @Published var isLoadingUninstallApps: Bool = false
    @Published var uninstallAppsError: String? = nil
    @Published var selectedUninstallIDs: Set<String> = []
    @Published var uninstallPermanent: Bool = false
    @Published var uninstallWithData: Bool = false
    @Published var isRunningUninstall: Bool = false
    @Published var uninstallModeLabel: String = ""
    @Published var uninstallOutput: String = ""
    @Published var uninstallExitCode: Int32? = nil
    @Published var uninstallNeedsPassword: Bool = false
    @Published var uninstallWaitingConfirm: Bool = false

    // Install & Update state
    enum UpdateState: Equatable {
        case idle
        case checking
        case upToDate
        case available(String)
        case upgrading
        case failed(String)
    }

    @Published var isInstalling: Bool = false
    @Published var installOutput: String = ""
    @Published var installExitCode: Int32? = nil
    @Published var updateState: UpdateState = .idle

    // Preferences
    @Published var preferredTerminal: MoleTerminalApp {
        didSet {
            UserDefaults.standard.set(preferredTerminal.rawValue, forKey: terminalPrefKey)
        }
    }

    private let lastUpdateCheckKey = "MacKit.Mole.LastUpdateCheck.v1"
    private var activeProcess: Process?
    private var installProcess: Process?
    private var uninstallProcess: Process?
    private var uninstallMasterFD: Int32 = -1
    private let bgQueue = DispatchQueue(label: "com.local.mackit.mole", qos: .userInitiated)

    private init() {
        if let saved = UserDefaults.standard.string(forKey: terminalPrefKey),
           let term = MoleTerminalApp(rawValue: saved) {
            preferredTerminal = term
        } else {
            preferredTerminal = .auto
        }
        detectBinary()
        refreshDiskFree()
    }

    var isInstalled: Bool { binaryPath != nil }

    var brewPath: String? {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first {
            FileManager.default.isExecutableFile(atPath: $0)
        }
    }

    var availableTerminals: [MoleTerminalApp] {
        MoleTerminalApp.allCases.filter { $0.isInstalled }
    }

    func refreshAll() {
        detectBinary()
        refreshDiskFree()
        refreshVersion()
        refreshHistory()
    }

    func detectBinary() {
        let candidates = [
            "/opt/homebrew/bin/mo",
            "/opt/homebrew/bin/mole",
            "/usr/local/bin/mo",
            "/usr/local/bin/mole",
            NSHomeDirectory() + "/.local/bin/mo",
            NSHomeDirectory() + "/.local/bin/mole"
        ]
        let found = candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
        if Thread.isMainThread {
            binaryPath = found
        } else {
            DispatchQueue.main.async { self.binaryPath = found }
        }
    }

    func refreshDiskFree() {
        let url = URL(fileURLWithPath: "/")
        if let vals = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]) {
            let bytes = vals.volumeAvailableCapacityForImportantUsage ?? Int64(vals.volumeAvailableCapacity ?? 0)
            let gb = Double(bytes) / 1_000_000_000.0
            let formatted = String(format: "%.1f GB 可用", gb)
            if Thread.isMainThread {
                diskFreeText = formatted
            } else {
                DispatchQueue.main.async { self.diskFreeText = formatted }
            }
        }
    }

    func refreshVersion(completion: (() -> Void)? = nil) {
        guard let bin = binaryPath else {
            completion?()
            return
        }
        bgQueue.async { [weak self] in
            let out = self?.runSync(executable: bin, args: ["--version"]) ?? ""
            let parsed = out
                .components(separatedBy: .newlines)
                .first(where: { $0.lowercased().contains("mole version") })?
                .replacingOccurrences(of: "Mole version", with: "", options: .caseInsensitive)
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            DispatchQueue.main.async {
                if !parsed.isEmpty {
                    self?.version = parsed
                }
                completion?()
            }
        }
    }

    // MARK: - One-Click Install & Update Check / Upgrade

    func installMole() {
        guard !isInstalling else { return }
        stopInstall()

        let useBrew = brewPath
        let cmdLine: String
        if let brew = useBrew {
            cmdLine = "\(brew) install mole"
        } else {
            cmdLine = "curl -fsSL https://raw.githubusercontent.com/tw93/mole/main/install.sh | bash"
        }

        DispatchQueue.main.async {
            self.isInstalling = true
            self.installExitCode = nil
            self.installOutput = useBrew != nil
                ? "正在通过 Homebrew 安装 Mole (brew install mole)…\n"
                : "未检测到 Homebrew，正在通过官方脚本安装 Mole…\n"
        }

        bgQueue.async { [weak self] in
            guard let self else { return }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
            proc.arguments = ["-lc", cmdLine]

            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:" + (env["PATH"] ?? "")
            env["NO_COLOR"] = "1"
            env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
            proc.environment = env

            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe
            self.installProcess = proc

            pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
                let cleaned = Self.stripANSI(chunk)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.installOutput += cleaned
                    if self.installOutput.count > 16_000 {
                        self.installOutput = String(self.installOutput.suffix(12_000))
                    }
                }
            }

            do {
                try proc.run()
                proc.waitUntilExit()
            } catch {
                DispatchQueue.main.async {
                    self.installOutput += "\n安装启动失败：\(error.localizedDescription)"
                }
            }

            pipe.fileHandleForReading.readabilityHandler = nil
            let code = proc.terminationStatus
            self.installProcess = nil

            DispatchQueue.main.async {
                self.isInstalling = false
                self.installExitCode = code
                if code == 0 {
                    self.installOutput += "\n安装完成，正在刷新 Mole 状态…"
                    self.refreshAll()
                }
            }
        }
    }

    func stopInstall() {
        if let proc = installProcess, proc.isRunning {
            proc.terminate()
        }
        installProcess = nil
        if Thread.isMainThread {
            isInstalling = false
        } else {
            DispatchQueue.main.async { self.isInstalling = false }
        }
    }

    func installMoleInTerminal() {
        let cmd = brewPath != nil
            ? "brew install mole"
            : "curl -fsSL https://raw.githubusercontent.com/tw93/mole/main/install.sh | bash"
        runRawInTerminal(cmd)
    }

    func checkForMoleUpdateIfDue() {
        guard isInstalled else { return }
        let last = UserDefaults.standard.double(forKey: lastUpdateCheckKey)
        if Date().timeIntervalSince1970 - last >= 6 * 3600 {
            checkForMoleUpdate(manual: false)
        }
    }

    func checkForMoleUpdate(manual: Bool) {
        guard isInstalled else { return }
        if case .checking = updateState { return }
        if case .upgrading = updateState { return }

        if manual {
            updateState = .checking
        }

        let performCheck = { [weak self] in
            guard let self else { return }
            guard let url = URL(string: "https://api.github.com/repos/tw93/Mole/releases/latest") else { return }
            var req = URLRequest(url: url, timeoutInterval: 10)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("MacKit", forHTTPHeaderField: "User-Agent")

            URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
                guard let self else { return }
                DispatchQueue.main.async {
                    UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: self.lastUpdateCheckKey)
                    if let error {
                        if manual { self.updateState = .failed("检查失败：\(error.localizedDescription)") }
                        return
                    }
                    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                        if manual { self.updateState = .failed("检查失败 (HTTP \(http.statusCode))") }
                        return
                    }
                    guard let data,
                          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let tagName = json["tag_name"] as? String else {
                        if manual { self.updateState = .failed("无法解析版本信息") }
                        return
                    }

                    let remoteVer = tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
                    let localVer = self.version.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
                    if localVer.isEmpty || UpdateManager.isVersion(remoteVer, newerThan: localVer) {
                        self.updateState = .available(remoteVer)
                    } else {
                        self.updateState = .upToDate
                    }
                }
            }.resume()
        }

        if version.isEmpty {
            refreshVersion { performCheck() }
        } else {
            performCheck()
        }
    }

    func upgradeMole() {
        guard let bin = binaryPath else { return }
        if case .upgrading = updateState { return }
        stopPreview()

        DispatchQueue.main.async {
            self.updateState = .upgrading
            self.isRunningPreview = true
            self.previewTitle = "升级 Mole"
            self.previewCommand = "mo update"
            self.previewFollowUpCommand = nil
            self.previewOutput = "正在升级 Mole 到最新版本…\n"
            self.previewExitCode = nil
        }

        bgQueue.async { [weak self] in
            guard let self else { return }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: bin)
            proc.arguments = ["update"]

            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:" + (env["PATH"] ?? "")
            env["NO_COLOR"] = "1"
            proc.environment = env

            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe
            self.activeProcess = proc

            pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
                let cleaned = Self.stripANSI(chunk)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.previewOutput += cleaned
                    if self.previewOutput.count > 24_000 {
                        self.previewOutput = String(self.previewOutput.suffix(20_000))
                    }
                }
            }

            do {
                try proc.run()
                proc.waitUntilExit()
            } catch {
                DispatchQueue.main.async {
                    self.previewOutput += "\n升级失败：\(error.localizedDescription)"
                }
            }

            pipe.fileHandleForReading.readabilityHandler = nil
            let code = proc.terminationStatus
            self.activeProcess = nil

            DispatchQueue.main.async {
                self.isRunningPreview = false
                self.previewExitCode = code
                if code == 0 {
                    self.refreshVersion {
                        self.updateState = .upToDate
                    }
                } else {
                    self.updateState = .failed("升级失败 (exit \(code))")
                }
            }
        }
    }

    func refreshHistory() {
        guard let bin = binaryPath else { return }
        DispatchQueue.main.async { self.isLoadingHistory = true }
        bgQueue.async { [weak self] in
            guard let self else { return }
            let raw = self.runSync(executable: bin, args: ["history", "--json"])
            let cleaned = Self.stripANSI(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let startIdx = cleaned.firstIndex(of: "{"),
                  let data = String(cleaned[startIdx...]).data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                DispatchQueue.main.async {
                    self.isLoadingHistory = false
                }
                return
            }

            if let logs = obj["logs"] as? [String: Any],
               let opPath = logs["operations"] as? String {
                let dir = (opPath as NSString).deletingLastPathComponent
                DispatchQueue.main.async { self.logsDirectory = dir }
            }

            let rawSessions = (obj["sessions"] as? [[String: Any]]) ?? []
            let parsedSessions: [MoleHistorySession] = rawSessions.enumerated().map { idx, dict in
                let ts = Self.stringVal(dict, keys: ["timestamp", "time", "date", "started_at", "created_at"]) ?? ""
                let action = Self.stringVal(dict, keys: ["command", "action", "type", "operation", "mode"]) ?? "清理任务"
                let freed = Self.stringVal(dict, keys: ["freed", "freed_human", "reclaimed", "size", "space_freed"]) ?? ""
                let summary = Self.stringVal(dict, keys: ["summary", "message", "status", "details"]) ?? ""
                return MoleHistorySession(
                    id: "s-\(idx)-\(ts)",
                    timestamp: ts,
                    action: action,
                    summary: summary,
                    freed: freed
                )
            }

            let rawDeletions = (obj["deletions"] as? [[String: Any]]) ?? []
            let parsedDeletions: [MoleHistoryDeletion] = rawDeletions.prefix(30).enumerated().map { idx, dict in
                let ts = Self.stringVal(dict, keys: ["timestamp", "time", "date"]) ?? ""
                let path = Self.stringVal(dict, keys: ["path", "target", "file", "item"]) ?? ""
                let size = Self.stringVal(dict, keys: ["size", "size_human", "bytes"]) ?? ""
                return MoleHistoryDeletion(
                    id: "d-\(idx)-\(path)",
                    timestamp: ts,
                    path: path,
                    size: size
                )
            }

            DispatchQueue.main.async {
                self.sessions = parsedSessions
                self.deletions = parsedDeletions
                self.isLoadingHistory = false
            }
        }
    }

    func runEmbedded(title: String, args: [String], followUpCommand: String? = nil) {
        guard let bin = binaryPath else { return }
        stopPreview()

        previewTitle = title
        previewCommand = "mo " + args.joined(separator: " ")
        previewFollowUpCommand = followUpCommand
        previewOutput = ""
        previewExitCode = nil
        isRunningPreview = true

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: bin)
        proc.arguments = args
        proc.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser

        var env = ProcessInfo.processInfo.environment
        env["NO_COLOR"] = "1"
        env["TERM"] = "dumb"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        proc.environment = env

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        proc.standardInput = FileHandle.nullDevice

        activeProcess = proc

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            let cleaned = Self.stripANSI(chunk)
            DispatchQueue.main.async {
                guard let self else { return }
                self.previewOutput.append(cleaned)
                if self.previewOutput.count > 16_000 {
                    self.previewOutput = String(self.previewOutput.suffix(12_000))
                }
            }
        }

        proc.terminationHandler = { [weak self] finished in
            pipe.fileHandleForReading.readabilityHandler = nil
            let remaining = pipe.fileHandleForReading.readDataToEndOfFile()
            let tail = String(data: remaining, encoding: .utf8).map(Self.stripANSI) ?? ""
            DispatchQueue.main.async {
                guard let self else { return }
                if !tail.isEmpty {
                    self.previewOutput.append(tail)
                }
                if self.previewOutput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.previewOutput = finished.terminationStatus == 0 ? "执行完成，无额外输出。" : "执行结束（退出码 \(finished.terminationStatus)）。"
                }
                self.previewExitCode = finished.terminationStatus
                self.isRunningPreview = false
                if self.activeProcess === finished {
                    self.activeProcess = nil
                }
                self.refreshDiskFree()
                if args.first == "update" {
                    self.refreshVersion()
                }
            }
        }

        do {
            try proc.run()
        } catch {
            isRunningPreview = false
            previewExitCode = -1
            previewOutput = "启动失败：\(error.localizedDescription)"
            activeProcess = nil
        }
    }

    func stopPreview() {
        if let proc = activeProcess, proc.isRunning {
            proc.terminate()
        }
        activeProcess = nil
        isRunningPreview = false
        stopUninstall()
    }

    func clearPreview() {
        if let proc = activeProcess, proc.isRunning {
            proc.terminate()
        }
        activeProcess = nil
        isRunningPreview = false
        previewTitle = ""
        previewCommand = ""
        previewFollowUpCommand = nil
        previewOutput = ""
        previewExitCode = nil
    }

    // MARK: - In-Popover Mole Uninstaller (`mo uninstall --list` / `--dry-run` / PTY)

    func refreshUninstallApps(force: Bool = false) {
        guard let bin = binaryPath else { return }
        if isLoadingUninstallApps && !force { return }
        if !force && !uninstallApps.isEmpty { return }

        DispatchQueue.main.async {
            self.isLoadingUninstallApps = true
            self.uninstallAppsError = nil
        }

        bgQueue.async { [weak self] in
            guard let self else { return }
            let raw = self.runSync(executable: bin, args: ["uninstall", "--list"])
            let cleaned = Self.stripANSI(raw).trimmingCharacters(in: .whitespacesAndNewlines)

            guard let startIdx = cleaned.firstIndex(of: "["),
                  let endIdx = cleaned.lastIndex(of: "]"),
                  startIdx <= endIdx,
                  let data = String(cleaned[startIdx...endIdx]).data(using: .utf8),
                  let dtos = try? JSONDecoder().decode([MoleUninstallAppDTO].self, from: data) else {
                DispatchQueue.main.async {
                    self.isLoadingUninstallApps = false
                    self.uninstallAppsError = "无法解析 mo uninstall --list 输出"
                }
                return
            }

            let items: [MoleUninstallApp] = dtos.map { dto in
                let icon = NSWorkspace.shared.icon(forFile: dto.path)
                icon.size = NSSize(width: 24, height: 24)
                return MoleUninstallApp(
                    id: dto.path,
                    name: dto.name,
                    bundleID: dto.bundle_id ?? "",
                    source: dto.source ?? "App",
                    uninstallName: (dto.uninstall_name?.isEmpty == false ? dto.uninstall_name! : dto.name),
                    path: dto.path,
                    size: dto.size ?? "N/A",
                    icon: icon
                )
            }

            DispatchQueue.main.async {
                self.uninstallApps = items
                let validIDs = Set(items.map(\.id))
                self.selectedUninstallIDs = self.selectedUninstallIDs.intersection(validIDs)
                self.isLoadingUninstallApps = false
            }
        }
    }

    private func selectedUninstallArgs(dryRun: Bool) -> [String] {
        let targets = uninstallApps.filter { selectedUninstallIDs.contains($0.id) }
        guard !targets.isEmpty else { return [] }
        var args = ["uninstall"]
        if dryRun { args.append("--dry-run") }
        if uninstallPermanent { args.append("--permanent") }
        if uninstallWithData { args.append("--with-data") }
        args.append(contentsOf: targets.map(\.uninstallName))
        return args
    }

    func previewUninstallSelected() {
        guard let bin = binaryPath else { return }
        let args = selectedUninstallArgs(dryRun: true)
        guard !args.isEmpty else { return }

        stopUninstall()
        uninstallModeLabel = "残留预览"
        uninstallOutput = ""
        uninstallExitCode = nil
        uninstallNeedsPassword = false
        isRunningUninstall = true

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: bin)
        proc.arguments = args
        proc.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser

        var env = ProcessInfo.processInfo.environment
        env["NO_COLOR"] = "1"
        env["TERM"] = "dumb"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        proc.environment = env

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        proc.standardInput = FileHandle.nullDevice
        uninstallProcess = proc

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            let cleaned = Self.stripANSI(chunk)
            DispatchQueue.main.async {
                self?.uninstallOutput.append(cleaned)
            }
        }

        proc.terminationHandler = { [weak self] finished in
            pipe.fileHandleForReading.readabilityHandler = nil
            let tail = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8).map(Self.stripANSI) ?? ""
            DispatchQueue.main.async {
                guard let self else { return }
                if !tail.isEmpty { self.uninstallOutput.append(tail) }
                self.uninstallExitCode = (finished.terminationStatus == 4) ? 0 : finished.terminationStatus
                self.isRunningUninstall = false
                if self.uninstallProcess === finished {
                    self.uninstallProcess = nil
                }
            }
        }

        do {
            try proc.run()
        } catch {
            isRunningUninstall = false
            uninstallExitCode = -1
            uninstallOutput = "预览启动失败：\(error.localizedDescription)"
            uninstallProcess = nil
        }
    }

    func executeUninstallSelected() {
        guard let bin = binaryPath else { return }
        let args = selectedUninstallArgs(dryRun: false)
        guard !args.isEmpty else { return }

        stopUninstall()
        uninstallModeLabel = "正在卸载"
        uninstallOutput = ""
        uninstallExitCode = nil
        uninstallNeedsPassword = false
        isRunningUninstall = true

        var masterFD: Int32 = -1
        var slaveFD: Int32 = -1
        var winSize = winsize(ws_row: 30, ws_col: 96, ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&masterFD, &slaveFD, nil, nil, &winSize) == 0 else {
            isRunningUninstall = false
            uninstallExitCode = -1
            uninstallOutput = "无法创建伪终端（openpty 失败），请改用终端执行。"
            return
        }

        let slaveHandle = FileHandle(fileDescriptor: slaveFD, closeOnDealloc: true)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: bin)
        proc.arguments = args
        proc.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser

        var env = ProcessInfo.processInfo.environment
        env["NO_COLOR"] = "1"
        env["TERM"] = "xterm-256color"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        proc.environment = env

        proc.standardInput = slaveHandle
        proc.standardOutput = slaveHandle
        proc.standardError = slaveHandle

        uninstallProcess = proc
        uninstallMasterFD = masterFD

        do {
            try proc.run()
        } catch {
            try? slaveHandle.close()
            Darwin.close(masterFD)
            uninstallMasterFD = -1
            uninstallProcess = nil
            isRunningUninstall = false
            uninstallExitCode = -1
            uninstallOutput = "卸载启动失败：\(error.localizedDescription)"
            return
        }

        try? slaveHandle.close()

        var didAutoConfirm = false
        var recentBuffer = ""

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var buf = [UInt8](repeating: 0, count: 4096)
            while true {
                let n = Darwin.read(masterFD, &buf, buf.count)
                if n <= 0 { break }
                let chunk = String(decoding: buf[0..<n], as: UTF8.self)
                let cleaned = Self.stripANSI(chunk)
                recentBuffer.append(cleaned)
                if recentBuffer.count > 1200 {
                    recentBuffer = String(recentBuffer.suffix(800))
                }

                if !didAutoConfirm && (recentBuffer.contains("confirm, ESC cancel") || recentBuffer.contains("Enter confirm")) {
                    didAutoConfirm = true
                    DispatchQueue.main.async {
                        self?.uninstallWaitingConfirm = true
                    }
                    // Delay past Mole's drain_pending_input() window (~50-150ms for perl startup + 10ms idle)
                    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.45) { [weak self] in
                        DispatchQueue.main.async {
                            guard let self, self.isRunningUninstall, self.uninstallMasterFD == masterFD else { return }
                            self.sendUninstallKey("\r")
                        }
                    }
                }

                let lowerTail = recentBuffer.suffix(240).lowercased()
                let asksPassword = lowerTail.contains("password:") || lowerTail.contains("enter password")

                DispatchQueue.main.async {
                    guard let self else { return }
                    self.uninstallOutput.append(cleaned)
                    if self.uninstallOutput.count > 20_000 {
                        self.uninstallOutput = String(self.uninstallOutput.suffix(15_000))
                    }
                    if asksPassword {
                        self.uninstallNeedsPassword = true
                        self.uninstallWaitingConfirm = false
                    }
                }
            }

            proc.waitUntilExit()
            let code = proc.terminationStatus
            DispatchQueue.main.async {
                guard let self else { return }
                if self.uninstallMasterFD == masterFD {
                    Darwin.close(masterFD)
                    self.uninstallMasterFD = -1
                }
                if self.uninstallProcess === proc {
                    self.uninstallProcess = nil
                }
                self.uninstallNeedsPassword = false
                self.uninstallWaitingConfirm = false
                self.uninstallExitCode = code
                self.isRunningUninstall = false
                if code == 0 {
                    self.selectedUninstallIDs.removeAll()
                }
                self.refreshDiskFree()
                self.refreshHistory()
                self.refreshUninstallApps(force: true)
            }
        }
    }

    func sendUninstallKey(_ sequence: String) {
        let fd = uninstallMasterFD
        guard fd >= 0, isRunningUninstall else { return }
        sequence.withCString { ptr in
            _ = Darwin.write(fd, ptr, strlen(ptr))
        }
        uninstallWaitingConfirm = false
    }

    func submitUninstallPassword(_ password: String) {
        let fd = uninstallMasterFD
        guard fd >= 0, isRunningUninstall else { return }
        let payload = password + "\n"
        payload.withCString { ptr in
            _ = Darwin.write(fd, ptr, strlen(ptr))
        }
        uninstallNeedsPassword = false
    }

    func stopUninstall() {
        if let proc = uninstallProcess, proc.isRunning {
            proc.terminate()
        }
        uninstallProcess = nil
        if uninstallMasterFD >= 0 {
            Darwin.close(uninstallMasterFD)
            uninstallMasterFD = -1
        }
        isRunningUninstall = false
        uninstallNeedsPassword = false
        uninstallWaitingConfirm = false
    }

    func clearUninstallOutput() {
        stopUninstall()
        uninstallModeLabel = ""
        uninstallOutput = ""
        uninstallExitCode = nil
    }

    func runInTerminal(_ subcommand: String) {
        let bin = binaryPath ?? "mo"
        let fullCmd = subcommand.isEmpty ? bin : "\(bin) \(subcommand)"
        runRawInTerminal(fullCmd)
    }

    func runRawInTerminal(_ fullCmd: String) {
        let resolvedTerm = resolveTerminal()
        guard let scriptURL = writeCommandScript(fullCmd) else { return }

        let appPath = resolvedTerm.appPaths.first(where: { FileManager.default.fileExists(atPath: $0) })
            ?? "/System/Applications/Utilities/Terminal.app"

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        if resolvedTerm == .ghostty {
            // `-n` ensures Ghostty opens a new window running `-e` even when Ghostty is already running
            proc.arguments = ["-na", appPath, "--args", "-e", "/bin/zsh", scriptURL.path]
        } else {
            // Opening an executable `.command` file requires zero Automation/AppleEvents permissions
            proc.arguments = ["-a", appPath, scriptURL.path]
        }
        try? proc.run()
    }

    private func resolveTerminal() -> MoleTerminalApp {
        if preferredTerminal != .auto && preferredTerminal.isInstalled {
            return preferredTerminal
        }
        if MoleTerminalApp.iterm.isInstalled {
            return .iterm
        }
        if MoleTerminalApp.ghostty.isInstalled {
            return .ghostty
        }
        return .terminal
    }

    private func writeCommandScript(_ cmd: String) -> URL? {
        let tmpDir = FileManager.default.temporaryDirectory
        let scriptURL = tmpDir.appendingPathComponent("mackit-mole-\(UUID().uuidString.prefix(8)).command")
        let content = """
        #!/bin/zsh
        export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
        rm -f "$0"
        \(cmd)
        exit_code=$?
        echo ""
        echo "Mole 执行结束（退出码: $exit_code），按任意键关闭…"
        read -k 1 -s
        """
        do {
            try content.write(to: scriptURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
            return scriptURL
        } catch {
            return nil
        }
    }

    private func runSync(executable: String, args: [String]) -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        proc.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser

        var env = ProcessInfo.processInfo.environment
        env["NO_COLOR"] = "1"
        env["TERM"] = "dumb"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        proc.environment = env

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        proc.standardInput = FileHandle.nullDevice

        do {
            try proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }

    private static func stringVal(_ dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let s = dict[key] as? String, !s.isEmpty { return s }
            if let n = dict[key] as? NSNumber { return n.stringValue }
        }
        return nil
    }

    private static func stripANSI(_ input: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "\\u{001B}\\[[0-9;?]*[a-zA-Z]|\\u{001B}\\][^\\u{0007}]*\\u{0007}|\\r") else {
            return input
        }
        let range = NSRange(input.startIndex..., in: input)
        return regex.stringByReplacingMatches(in: input, options: [], range: range, withTemplate: "")
    }
}

// MARK: - SwiftUI Popover View

struct MolePopoverView: View {
    @ObservedObject var model: MoleModel
    var onClosePopover: () -> Void
    var onSizeMayChange: () -> Void = {}

    @State private var selectedTab: Int = 0
    @State private var copiedInstallCmd: Bool = false
    @State private var uninstallSearch: String = ""
    @State private var confirmUninstallArmed: Bool = false
    @State private var sudoPasswordInput: String = ""

    private let primaryActions: [MoleActionSpec] = [
        MoleActionSpec(
            title: "深度清理",
            subtitle: "系统 / 应用 / 缓存",
            icon: "sparkles",
            tint: .blue,
            command: "clean",
            dryRunArgs: ["clean", "--dry-run"]
        ),
        MoleActionSpec(
            title: "系统优化",
            subtitle: "刷新服务与缓存",
            icon: "bolt.fill",
            tint: .orange,
            command: "optimize",
            dryRunArgs: ["optimize", "--dry-run"]
        ),
        MoleActionSpec(
            title: "完全卸载",
            subtitle: "彻底移除应用残留",
            icon: "trash.fill",
            tint: .red,
            command: "uninstall",
            dryRunArgs: nil
        ),
        MoleActionSpec(
            title: "磁盘分析",
            subtitle: "探索大文件占用",
            icon: "chart.pie.fill",
            tint: .purple,
            command: "analyze",
            dryRunArgs: nil
        )
    ]

    private let extraActions: [MoleActionSpec] = [
        MoleActionSpec(
            title: "项目瘦身",
            subtitle: "清理旧构建产物",
            icon: "shippingbox.fill",
            tint: .teal,
            command: "purge",
            dryRunArgs: ["purge", "--dry-run"]
        ),
        MoleActionSpec(
            title: "安装包清理",
            subtitle: "扫描 .dmg / .pkg",
            icon: "arrow.down.doc.fill",
            tint: .indigo,
            command: "installer",
            dryRunArgs: ["installer", "--dry-run"]
        ),
        MoleActionSpec(
            title: "架构瘦身",
            subtitle: "移除 Intel 冗余代码",
            icon: "cpu",
            tint: .green,
            command: "slim",
            dryRunArgs: ["slim", "--dry-run"]
        ),
        MoleActionSpec(
            title: "健康监控",
            subtitle: "终端系统诊断面板",
            icon: "waveform.path.ecg",
            tint: .pink,
            command: "status",
            dryRunArgs: nil
        )
    ]

    var body: some View {
        VStack(spacing: 10) {
            headerBar

            if !model.isInstalled {
                notInstalledView
            } else {
                PanelSecondaryTabBar(
                    items: [
                        PanelSecondaryTabItem(value: 0, title: "清理"),
                        PanelSecondaryTabItem(value: 1, title: "卸载"),
                        PanelSecondaryTabItem(value: 2, title: "记录"),
                        PanelSecondaryTabItem(value: 3, title: "配置")
                    ],
                    selection: $selectedTab
                )

                Group {
                    if selectedTab == 0 {
                        actionsTab
                    } else if selectedTab == 1 {
                        uninstallTab
                    } else if selectedTab == 2 {
                        historyTab
                    } else {
                        settingsTab
                    }
                }
            }
        }
        .onAppear {
            model.refreshDiskFree()
            if !model.isInstalled {
                model.detectBinary()
            }
            if model.isInstalled {
                if model.version.isEmpty {
                    model.refreshVersion {
                        model.checkForMoleUpdateIfDue()
                    }
                } else {
                    model.checkForMoleUpdateIfDue()
                }
            }
        }
        .onChange(of: selectedTab) { tab in
            confirmUninstallArmed = false
            if tab == 1 {
                model.refreshUninstallApps()
            } else if tab == 2 {
                model.refreshHistory()
            }
            DispatchQueue.main.async { onSizeMayChange() }
        }
        .onChange(of: model.isInstalled) { _ in
            DispatchQueue.main.async { onSizeMayChange() }
        }
        .onChange(of: model.isInstalling) { _ in
            DispatchQueue.main.async { onSizeMayChange() }
        }
        .onChange(of: model.installOutput.isEmpty) { _ in
            DispatchQueue.main.async { onSizeMayChange() }
        }
        .onChange(of: model.updateState) { _ in
            DispatchQueue.main.async { onSizeMayChange() }
        }
        .onChange(of: model.previewCommand) { _ in
            DispatchQueue.main.async { onSizeMayChange() }
        }
        .onChange(of: model.isRunningPreview) { _ in
            DispatchQueue.main.async { onSizeMayChange() }
        }
        .onChange(of: model.uninstallOutput.isEmpty) { _ in
            DispatchQueue.main.async { onSizeMayChange() }
        }
        .onChange(of: model.uninstallNeedsPassword) { _ in
            DispatchQueue.main.async { onSizeMayChange() }
        }
        .onChange(of: model.isRunningUninstall) { _ in
            DispatchQueue.main.async { onSizeMayChange() }
        }
        .onChange(of: model.sessions.count) { _ in
            DispatchQueue.main.async { onSizeMayChange() }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 7) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.accentColor.opacity(0.16))
                    .frame(width: 24, height: 24)
                Image(systemName: "wand.and.sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.accentColor)
            }

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text("Mole")
                        .font(.system(size: 13, weight: .semibold))
                    if !model.version.isEmpty {
                        Text("v\(model.version)")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(0.06))
                            .cornerRadius(4)
                    }
                }
                Text(model.diskFreeText)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }

            Spacer()

            if model.isInstalled {
                if case let .available(newVer) = model.updateState {
                    Button {
                        selectedTab = 0
                        model.upgradeMole()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 10))
                            Text("升级 v\(newVer)")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(Color.green.opacity(0.2))
                        .foregroundColor(.green)
                        .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    .help("一键升级 Mole 至 v\(newVer)")
                }

                Button {
                    onClosePopover()
                    model.runInTerminal("")
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "terminal")
                            .font(.system(size: 10))
                        Text("主菜单")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(Color.primary.opacity(0.07))
                    .cornerRadius(5)
                }
                .buttonStyle(.plain)
                .help("在终端打开 Mole 交互式主菜单")
            }
        }
    }

    // MARK: - Not Installed

    private var notInstalledView: some View {
        VStack(spacing: 10) {
            Image(systemName: model.isInstalling ? "arrow.down.circle" : "exclamationmark.triangle")
                .font(.system(size: 24))
                .foregroundColor(model.isInstalling ? .accentColor : .orange)
            Text(model.isInstalling ? "正在安装 Mole CLI…" : "未检测到 Mole CLI")
                .font(.system(size: 12.5, weight: .semibold))
            Text(model.brewPath != nil
                 ? "点击下方按钮将自动通过 Homebrew 一键安装 Mole，安装完成后自动生效。"
                 : "未检测到 Homebrew，点击下方按钮将通过官方安装脚本一键安装 Mole。")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 8) {
                if model.isInstalling {
                    Button {
                        model.stopInstall()
                    } label: {
                        HStack(spacing: 4) {
                            ProgressView().controlSize(.mini)
                            Text("停止安装")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.red.opacity(0.18))
                        .foregroundColor(.red)
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        model.installMole()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 11))
                            Text("一键安装 Mole")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.accentColor.opacity(0.22))
                        .foregroundColor(.accentColor)
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                }

                Button("终端安装") {
                    onClosePopover()
                    model.installMoleInTerminal()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color.primary.opacity(0.08))
                .cornerRadius(6)

                Button("重新检测") {
                    model.refreshAll()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color.primary.opacity(0.08))
                .cornerRadius(6)
            }

            if !model.installOutput.isEmpty {
                ScrollView {
                    Text(model.installOutput)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 130)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(0.12)))
            }

            if let code = model.installExitCode, code != 0 {
                HStack(spacing: 6) {
                    Text("安装退出码 \(code)，可尝试「终端安装」或复制命令手动执行")
                        .font(.system(size: 10))
                        .foregroundColor(.orange)
                    Spacer()
                    Button(copiedInstallCmd ? "已复制" : "复制命令") {
                        NSPasteboard.general.clearContents()
                        let cmd = model.brewPath != nil
                            ? "brew install mole"
                            : "curl -fsSL https://raw.githubusercontent.com/tw93/mole/main/install.sh | bash"
                        NSPasteboard.general.setString(cmd, forType: .string)
                        copiedInstallCmd = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            copiedInstallCmd = false
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.accentColor)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
    }

    // MARK: - Tab 0: Actions & Embedded Dry-Run Console

    private var actionsTab: some View {
        VStack(spacing: 8) {
            // Core 2x2 Grid
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    actionTile(primaryActions[0])
                    actionTile(primaryActions[1])
                }
                HStack(spacing: 8) {
                    actionTile(primaryActions[2])
                    actionTile(primaryActions[3])
                }
            }

            // Extra 2x2 Grid
            VStack(alignment: .leading, spacing: 6) {
                Text("专项工具")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 2)

                HStack(spacing: 8) {
                    actionTile(extraActions[0])
                    actionTile(extraActions[1])
                }
                HStack(spacing: 8) {
                    actionTile(extraActions[2])
                    actionTile(extraActions[3])
                }
            }

            // Embedded Dry-Run / Update Console
            if !model.previewCommand.isEmpty {
                previewConsoleCard
            }

            // Footer hint
            HStack {
                Text("点击卡片在终端执行 · 点「预览」弹窗内安全试运行")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                Spacer()
            }
            .padding(.horizontal, 2)
        }
    }

    private func actionTile(_ spec: MoleActionSpec) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                if spec.command == "uninstall" {
                    selectedTab = 1
                    model.refreshUninstallApps()
                    DispatchQueue.main.async { onSizeMayChange() }
                } else {
                    onClosePopover()
                    model.runInTerminal(spec.command)
                }
            } label: {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(spec.tint.opacity(0.16))
                            .frame(width: 26, height: 26)
                        Image(systemName: spec.icon)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(spec.tint)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(spec.title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.primary)
                        Text(spec.subtitle)
                            .font(.system(size: 9.5))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let dryArgs = spec.dryRunArgs {
                HStack(spacing: 4) {
                    Spacer()
                    Button {
                        model.runEmbedded(
                            title: "\(spec.title)预览",
                            args: dryArgs,
                            followUpCommand: spec.command
                        )
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "eye")
                                .font(.system(size: 9))
                            Text("预览")
                                .font(.system(size: 9.5, weight: .medium))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.07))
                        .foregroundColor(.secondary)
                        .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                    .help("运行 mo \(dryArgs.joined(separator: " "))（不修改文件）")
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
    }

    private var previewConsoleCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if model.isRunningPreview {
                    ProgressView()
                        .controlSize(.mini)
                } else if model.previewExitCode == 0 {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.green)
                } else {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.orange)
                }

                Text(model.previewTitle)
                    .font(.system(size: 11, weight: .semibold))
                Text(model.previewCommand)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(1)

                Spacer()

                if model.isRunningPreview {
                    Button("停止") {
                        model.stopPreview()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.orange)
                } else {
                    Button {
                        model.clearPreview()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            ScrollView(.vertical, showsIndicators: true) {
                Text(model.previewOutput.isEmpty ? "正在扫描分析…" : model.previewOutput)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.primary.opacity(0.9))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(height: 120)
            .padding(7)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(0.14)))

            if let followUp = model.previewFollowUpCommand, !model.isRunningPreview {
                HStack {
                    Button("复制结果") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.previewOutput, forType: .string)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)

                    Spacer()

                    Button {
                        onClosePopover()
                        model.runInTerminal(followUp)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "terminal")
                                .font(.system(size: 10))
                            Text("在终端正式执行 mo \(followUp)")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.2))
                        .foregroundColor(.accentColor)
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))
    }

    // MARK: - Tab 1: In-Popover Mole Uninstaller

    private var filteredUninstallApps: [MoleUninstallApp] {
        let q = uninstallSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return model.uninstallApps }
        return model.uninstallApps.filter {
            $0.name.lowercased().contains(q)
                || $0.uninstallName.lowercased().contains(q)
                || $0.bundleID.lowercased().contains(q)
        }
    }

    private var uninstallTab: some View {
        let apps = filteredUninstallApps
        let selectedCount = model.selectedUninstallIDs.count

        return VStack(spacing: 8) {
            // Search + Refresh + Terminal fallback
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                    TextField("搜索已安装应用…", text: $uninstallSearch)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                    if !uninstallSearch.isEmpty {
                        Button {
                            uninstallSearch = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))

                Button {
                    model.refreshUninstallApps(force: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .help("重新扫描应用列表（mo uninstall --list）")

                Button {
                    onClosePopover()
                    model.runInTerminal("uninstall")
                } label: {
                    Image(systemName: "terminal")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.secondary)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .help("在终端中打开 mo uninstall")
            }

            // App list
            if model.isLoadingUninstallApps && model.uninstallApps.isEmpty {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("正在通过 Mole 扫描应用…")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
            } else if let err = model.uninstallAppsError, model.uninstallApps.isEmpty {
                VStack(spacing: 6) {
                    Text(err)
                        .font(.system(size: 11))
                        .foregroundColor(.orange)
                    Button("重试") { model.refreshUninstallApps(force: true) }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.08))
                        .cornerRadius(5)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
            } else if apps.isEmpty {
                Text("未找到匹配应用")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 22)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 3) {
                        ForEach(apps) { app in
                            let selected = model.selectedUninstallIDs.contains(app.id)
                            Button {
                                confirmUninstallArmed = false
                                if selected {
                                    model.selectedUninstallIDs.remove(app.id)
                                } else {
                                    model.selectedUninstallIDs.insert(app.id)
                                }
                            } label: {
                                HStack(spacing: 7) {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 12.5))
                                        .foregroundColor(selected ? .accentColor : .secondary.opacity(0.6))

                                    Image(nsImage: app.icon)
                                        .resizable()
                                        .interpolation(.high)
                                        .frame(width: 20, height: 20)

                                    VStack(alignment: .leading, spacing: 1) {
                                        HStack(spacing: 4) {
                                            Text(app.name)
                                                .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                                                .foregroundColor(.primary)
                                                .lineLimit(1)
                                            if app.source == "Homebrew" {
                                                Text("Brew")
                                                    .font(.system(size: 8.5, weight: .medium))
                                                    .foregroundColor(.orange)
                                                    .padding(.horizontal, 4)
                                                    .padding(.vertical, 0.5)
                                                    .background(Color.orange.opacity(0.14))
                                                    .cornerRadius(3)
                                            }
                                        }
                                        if !app.bundleID.isEmpty {
                                            Text(app.bundleID)
                                                .font(.system(size: 9))
                                                .foregroundColor(.secondary)
                                                .lineLimit(1)
                                        }
                                    }

                                    Spacer(minLength: 4)

                                    Text(app.size)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundColor(.secondary)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(selected ? Color.accentColor.opacity(0.13) : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(4)
                }
                .frame(height: 175)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
            }

            // Options row (maps directly to Mole flags)
            HStack(spacing: 10) {
                Toggle("彻底删除", isOn: $model.uninstallPermanent)
                    .toggleStyle(.checkbox)
                    .controlSize(.mini)
                    .font(.system(size: 10.5))
                    .help("不勾选时默认移入废纸篓；勾选后附加 --permanent")

                Toggle("含个人数据", isOn: $model.uninstallWithData)
                    .toggleStyle(.checkbox)
                    .controlSize(.mini)
                    .font(.system(size: 10.5))
                    .help("附加 --with-data 同时移除个人配置与数据")

                Spacer()

                if selectedCount > 0 {
                    Button("清空") {
                        model.selectedUninstallIDs.removeAll()
                        confirmUninstallArmed = false
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 2)

            // Action bar
            HStack(spacing: 7) {
                Button {
                    confirmUninstallArmed = false
                    model.previewUninstallSelected()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "eye")
                            .font(.system(size: 10))
                        Text("预览残留")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .disabled(selectedCount == 0 || model.isRunningUninstall)
                .opacity(selectedCount == 0 || model.isRunningUninstall ? 0.45 : 1)

                if confirmUninstallArmed && selectedCount > 0 && !model.isRunningUninstall {
                    Button {
                        confirmUninstallArmed = false
                        model.executeUninstallSelected()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "trash.fill")
                                .font(.system(size: 10))
                            Text("确认卸载 (\(selectedCount))")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.red.opacity(0.85)))
                        .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        confirmUninstallArmed = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "trash")
                                .font(.system(size: 10))
                            Text(selectedCount > 0 ? "卸载已选 (\(selectedCount))" : "请选择应用")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.red.opacity(0.18)))
                        .foregroundColor(.red)
                    }
                    .buttonStyle(.plain)
                    .disabled(selectedCount == 0 || model.isRunningUninstall)
                    .opacity(selectedCount == 0 || model.isRunningUninstall ? 0.45 : 1)
                }
            }

            // Uninstall console output + inline sudo password prompt
            if !model.uninstallOutput.isEmpty || model.isRunningUninstall {
                uninstallConsoleCard
            }
        }
    }

    private var uninstallConsoleCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if model.isRunningUninstall {
                    ProgressView().controlSize(.mini)
                } else if model.uninstallExitCode == 0 {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.green)
                } else {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.orange)
                }

                Text(model.uninstallModeLabel.isEmpty ? "Mole 卸载输出" : model.uninstallModeLabel)
                    .font(.system(size: 11, weight: .semibold))

                Spacer()

                if model.isRunningUninstall {
                    Button("中止") {
                        model.stopUninstall()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.orange)
                } else {
                    Button {
                        model.clearUninstallOutput()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(model.uninstallOutput.isEmpty ? "正在调用 Mole 扫描残留文件…" : model.uninstallOutput)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.primary.opacity(0.9))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                        Color.clear
                            .frame(height: 1)
                            .id("uninstall-log-bottom")
                    }
                }
                .frame(height: 110)
                .padding(7)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(0.14)))
                .onChange(of: model.uninstallOutput.count) { _ in
                    proxy.scrollTo("uninstall-log-bottom", anchor: .bottom)
                }
            }

            if model.uninstallNeedsPassword && model.isRunningUninstall {
                HStack(spacing: 6) {
                    SecureField("需要管理员密码以继续…", text: $sudoPasswordInput)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .font(.system(size: 11))
                        .onSubmit {
                            let pwd = sudoPasswordInput
                            sudoPasswordInput = ""
                            model.submitUninstallPassword(pwd)
                        }

                    Button("授权") {
                        let pwd = sudoPasswordInput
                        sudoPasswordInput = ""
                        model.submitUninstallPassword(pwd)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.2))
                    .foregroundColor(.accentColor)
                    .cornerRadius(5)
                }
            } else if model.isRunningUninstall && model.uninstallModeLabel == "正在卸载" {
                HStack(spacing: 6) {
                    Text(model.uninstallWaitingConfirm ? "等待确认中…" : "Mole 运行中，如需手动响应可点右侧按钮")
                        .font(.system(size: 9.5))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button("↵ 回车") {
                        model.sendUninstallKey("\r")
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(model.uninstallWaitingConfirm ? Color.accentColor.opacity(0.24) : Color.primary.opacity(0.09))
                    .foregroundColor(model.uninstallWaitingConfirm ? .accentColor : .primary)
                    .cornerRadius(5)

                    Button("Esc") {
                        model.sendUninstallKey("\u{1B}")
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.08))
                    .foregroundColor(.secondary)
                    .cornerRadius(5)
                }
            }
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))
    }

    // MARK: - Tab 2: History

    private var historyTab: some View {
        VStack(spacing: 8) {
            if model.isLoadingHistory && model.sessions.isEmpty && model.deletions.isEmpty {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("正在读取清理记录…")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
            } else if model.sessions.isEmpty && model.deletions.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 20))
                        .foregroundColor(.secondary.opacity(0.7))
                    Text("暂无清理历史记录")
                        .font(.system(size: 11.5, weight: .medium))
                    Text("执行过深度清理或优化后，记录会自动汇总在这里。")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .padding(.horizontal, 12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 6) {
                        ForEach(model.sessions) { s in
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 12))
                                    .foregroundColor(.green)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(s.action)
                                            .font(.system(size: 11.5, weight: .semibold))
                                        Spacer()
                                        if !s.freed.isEmpty {
                                            Text(s.freed)
                                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                                .foregroundColor(.accentColor)
                                        }
                                    }
                                    if !s.summary.isEmpty {
                                        Text(s.summary)
                                            .font(.system(size: 10))
                                            .foregroundColor(.secondary)
                                            .lineLimit(2)
                                    }
                                    if !s.timestamp.isEmpty {
                                        Text(s.timestamp)
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundColor(.secondary.opacity(0.8))
                                    }
                                }
                            }
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
                        }

                        if model.sessions.isEmpty {
                            ForEach(model.deletions) { d in
                                HStack(spacing: 6) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text((d.path as NSString).lastPathComponent)
                                            .font(.system(size: 11, weight: .medium))
                                            .lineLimit(1)
                                        Text(d.path)
                                            .font(.system(size: 9.5))
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if !d.size.isEmpty {
                                        Text(d.size)
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundColor(.secondary)
                                    }
                                }
                                .padding(7)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.05)))
                            }
                        }
                    }
                }
                .frame(maxHeight: 220)
            }

            HStack(spacing: 8) {
                Button {
                    model.refreshHistory()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10))
                        Text("刷新")
                            .font(.system(size: 10.5))
                    }
                    .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)

                Spacer()

                Button("终端查看详情") {
                    onClosePopover()
                    model.runInTerminal("history")
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)

                Button("打开日志目录") {
                    onClosePopover()
                    let url = URL(fileURLWithPath: model.logsDirectory, isDirectory: true)
                    if FileManager.default.fileExists(atPath: url.path) {
                        NSWorkspace.shared.open(url)
                    } else {
                        NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/Library/Logs", isDirectory: true))
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(.accentColor)
            }
            .padding(.horizontal, 2)
        }
    }

    // MARK: - Tab 2: Settings & Maintenance

    private var settingsTab: some View {
        VStack(spacing: 8) {
            // Terminal selector
            VStack(spacing: 7) {
                HStack {
                    Text("交互终端")
                        .font(.system(size: 11.5))
                    Spacer()
                    Picker("", selection: $model.preferredTerminal) {
                        ForEach(model.availableTerminals) { term in
                            Text(term.label).tag(term)
                        }
                    }
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .labelsHidden()
                    .frame(width: 145)
                }

                if let bin = model.binaryPath {
                    HStack {
                        Text("路径")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(bin)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))

            // Whitelist & Configuration shortcuts
            VStack(spacing: 6) {
                configRow(icon: "shield.lefthalf.filled", title: "清理白名单", subtitle: "管理受保护缓存") {
                    onClosePopover()
                    model.runInTerminal("clean --whitelist")
                }
                Divider().opacity(0.3)
                configRow(icon: "slider.horizontal.3", title: "优化白名单", subtitle: "管理跳过的优化项") {
                    onClosePopover()
                    model.runInTerminal("optimize --whitelist")
                }
                Divider().opacity(0.3)
                configRow(icon: "folder.badge.gearshape", title: "项目扫描目录", subtitle: "配置 purge 扫描路径") {
                    onClosePopover()
                    model.runInTerminal("purge --paths")
                }
                Divider().opacity(0.3)
                configRow(icon: "touchid", title: "Touch ID 提权", subtitle: "配置 sudo 指纹认证") {
                    onClosePopover()
                    model.runInTerminal("touchid")
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))

            // Check update & Upgrade Mole bar
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    switch model.updateState {
                    case .checking:
                        HStack(spacing: 5) {
                            ProgressView().controlSize(.mini)
                            Text("正在检查 Mole 更新…")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                    case .upgrading:
                        HStack(spacing: 5) {
                            ProgressView().controlSize(.mini)
                            Text("正在升级 Mole…")
                                .font(.system(size: 11))
                                .foregroundColor(.accentColor)
                        }
                    case let .available(latest):
                        Button {
                            selectedTab = 0
                            model.upgradeMole()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up.circle.fill")
                                    .font(.system(size: 11))
                                Text("升级至 v\(latest)")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.green.opacity(0.2))
                            .foregroundColor(.green)
                            .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                    case .upToDate:
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundColor(.green)
                            Text("已是最新" + (model.version.isEmpty ? "" : " v\(model.version)"))
                                .font(.system(size: 11))
                                .foregroundColor(.green)
                            Button("重查") {
                                model.checkForMoleUpdate(manual: true)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                        }
                    case let .failed(msg):
                        Button {
                            model.checkForMoleUpdate(manual: true)
                        } label: {
                            Text(msg)
                                .font(.system(size: 10.5))
                                .foregroundColor(.orange)
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                    case .idle:
                        Button {
                            model.checkForMoleUpdate(manual: true)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 10.5))
                                Text("检查 Mole 更新")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.accentColor.opacity(0.16))
                            .foregroundColor(.accentColor)
                            .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    Button("直接升级") {
                        selectedTab = 0
                        model.upgradeMole()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(.secondary)
                    .help("立即执行 mo update")

                    Button("官网") {
                        onClosePopover()
                        if let url = URL(string: "https://mole.fit") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func configRow(icon: String, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundColor(.accentColor)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.primary)
                Spacer()
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundColor(.secondary.opacity(0.7))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
