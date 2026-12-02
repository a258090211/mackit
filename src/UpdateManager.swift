import Cocoa
import Foundation

final class UpdateManager: ObservableObject {
    static let shared = UpdateManager()

    static let repoSlug = "a258090211/mackit"
    private let latestReleaseURL = URL(string: "https://api.github.com/repos/a258090211/mackit/releases/latest")!
    private let lastCheckKey = "MacKit.Update.LastCheckTime"
    private let checkInterval: TimeInterval = 24 * 3600

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(version: String, downloadURL: URL, notes: String)
        case downloading(progress: Double)
        case installing
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    private var autoCheckTimer: Timer?

    var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    private init() {}

    func startAutoCheck() {
        // Delay initial check so app launch stays instant
        DispatchQueue.main.asyncAfter(deadline: .now() + 12.0) { [weak self] in
            self?.checkIfDue()
        }
        autoCheckTimer?.invalidate()
        autoCheckTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            self?.checkIfDue()
        }
    }

    private func checkIfDue() {
        let last = UserDefaults.standard.double(forKey: lastCheckKey)
        if Date().timeIntervalSince1970 - last >= checkInterval {
            checkForUpdates(manual: false)
        }
    }

    func checkForUpdates(manual: Bool) {
        if case .checking = state { return }
        if case .downloading = state { return }
        if case .installing = state { return }

        if manual {
            state = .checking
        }

        var req = URLRequest(url: latestReleaseURL, timeoutInterval: 10)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("MacKit/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
            guard let self else { return }
            DispatchQueue.main.async {
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: self.lastCheckKey)

                if let error {
                    if manual { self.state = .failed("检查失败：\(error.localizedDescription)") }
                    return
                }
                if let http = response as? HTTPURLResponse, http.statusCode == 404 {
                    if manual { self.state = .upToDate }
                    return
                }
                guard let data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tagName = json["tag_name"] as? String else {
                    if manual { self.state = .failed("无法解析发布信息") }
                    return
                }

                let remoteVer = tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
                guard Self.isVersion(remoteVer, newerThan: self.currentVersion) else {
                    if manual { self.state = .upToDate }
                    return
                }

                let assets = (json["assets"] as? [[String: Any]]) ?? []
                let zipAsset = assets.first { asset in
                    let name = (asset["name"] as? String ?? "").lowercased()
                    return name.hasSuffix(".zip") && name.contains("mackit")
                } ?? assets.first { ($0["name"] as? String ?? "").lowercased().hasSuffix(".zip") }

                guard let urlStr = zipAsset?["browser_download_url"] as? String,
                      let downloadURL = URL(string: urlStr) else {
                    if manual { self.state = .failed("新版本 v\(remoteVer) 未包含 .zip 安装包") }
                    return
                }

                let notes = (json["body"] as? String) ?? ""
                self.state = .available(version: remoteVer, downloadURL: downloadURL, notes: notes)
            }
        }.resume()
    }

    func installAvailableUpdate() {
        guard case let .available(_, downloadURL, _) = state else { return }
        state = .downloading(progress: 0.05)

        let task = URLSession.shared.downloadTask(with: downloadURL) { [weak self] tempURL, _, error in
            guard let self else { return }
            if let error {
                DispatchQueue.main.async { self.state = .failed("下载失败：\(error.localizedDescription)") }
                return
            }
            guard let tempURL else {
                DispatchQueue.main.async { self.state = .failed("下载文件无效") }
                return
            }

            let stageDir = URL(fileURLWithPath: "/tmp/MacKit-update-\(UUID().uuidString)")
            let zipDest = stageDir.appendingPathComponent("MacKit.zip")
            let extractDir = stageDir.appendingPathComponent("extracted")

            do {
                try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: tempURL, to: zipDest)
            } catch {
                DispatchQueue.main.async { self.state = .failed("暂存失败：\(error.localizedDescription)") }
                return
            }

            DispatchQueue.main.async { self.state = .installing }

            // Extract with ditto to preserve code signature & resource forks
            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-xk", zipDest.path, extractDir.path]
            do {
                try ditto.run()
                ditto.waitUntilExit()
            } catch {
                DispatchQueue.main.async { self.state = .failed("解压失败：\(error.localizedDescription)") }
                return
            }
            guard ditto.terminationStatus == 0 else {
                DispatchQueue.main.async { self.state = .failed("解压失败 (exit \(ditto.terminationStatus))") }
                return
            }

            let newApp = extractDir.appendingPathComponent("MacKit.app")
            guard FileManager.default.fileExists(atPath: newApp.path) else {
                DispatchQueue.main.async { self.state = .failed("安装包中未找到 MacKit.app") }
                return
            }

            // Spawn detached updater script to replace /Applications/MacKit.app and relaunch cleanly
            let targetApp = "/Applications/MacKit.app"
            let uid = getuid()
            let script = """
            sleep 0.5
            rm -rf "\(targetApp)"
            /usr/bin/ditto "\(newApp.path)" "\(targetApp)"
            /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "\(targetApp)"
            rm -rf "\(stageDir.path)"
            if launchctl print "gui/\(uid)/com.local.mackit" >/dev/null 2>&1; then
                launchctl kickstart -k "gui/\(uid)/com.local.mackit"
            else
                open "\(targetApp)"
            fi
            """
            let sh = Process()
            sh.executableURL = URL(fileURLWithPath: "/bin/sh")
            sh.arguments = ["-c", script]
            do {
                try sh.run()
            } catch {
                DispatchQueue.main.async { self.state = .failed("启动替换脚本失败：\(error.localizedDescription)") }
                return
            }

            DispatchQueue.main.async {
                HardwareControl.shared.stopCaffeinate()
                MouseFixEngine.shared.stop()
                LogitechButtonDiverter.shared.restoreNativeBehavior()
                NSApp.terminate(nil)
            }
        }
        task.resume()
    }

    static func isVersion(_ lhs: String, newerThan rhs: String) -> Bool {
        let a = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let b = rhs.split(separator: ".").map { Int($0) ?? 0 }
        let n = max(a.count, b.count)
        for i in 0..<n {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }
}
