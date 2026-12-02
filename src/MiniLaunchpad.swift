import Cocoa
import SwiftUI

// MARK: - App Model

struct LaunchpadAppItem: Identifiable, Equatable {
    let id: String
    let name: String
    let englishName: String
    let bundleID: String
    let url: URL
    let icon: NSImage
    let searchNameLower: String
    let searchEnglishLower: String
    let searchPinyinFull: String
    let searchPinyinInitials: String
    let searchAcronym: String

    static func == (lhs: LaunchpadAppItem, rhs: LaunchpadAppItem) -> Bool {
        lhs.id == rhs.id && lhs.name == rhs.name
    }
}

enum LaunchpadFilterMode: String, CaseIterable, Identifiable {
    case all = "all"
    case frequent = "frequent"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .all: return "全部"
        case .frequent: return "常用"
        }
    }
}

// MARK: - Pinyin & Search Helper

private enum LaunchpadSearchHelper {
    static func pinyinTokens(for text: String) -> (full: String, initials: String) {
        let mutable = NSMutableString(string: text) as CFMutableString
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
        let latin = (mutable as String).lowercased()
        let words = latin.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let full = words.joined()
        let initials = words.compactMap { $0.first }.map(String.init).joined()
        return (full, initials)
    }

    static func acronym(for text: String) -> String {
        let words = text.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        if words.count > 1 {
            return words.compactMap { $0.first }.map(String.init).joined().lowercased()
        }
        // CamelCase initials fallback (e.g. "MacKit" -> "mk")
        let uppers = text.filter { $0.isUppercase }
        if uppers.count >= 2 {
            return uppers.lowercased()
        }
        return ""
    }

    static func matchScore(item: LaunchpadAppItem, query: String) -> Int? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return 0 }

        if item.searchNameLower == q || item.searchEnglishLower == q { return 1000 }
        if item.searchNameLower.hasPrefix(q) { return 900 }
        if item.searchEnglishLower.hasPrefix(q) { return 850 }
        if !item.searchPinyinInitials.isEmpty && item.searchPinyinInitials.hasPrefix(q) { return 800 }
        if !item.searchAcronym.isEmpty && item.searchAcronym.hasPrefix(q) { return 780 }
        if !item.searchPinyinFull.isEmpty && item.searchPinyinFull.hasPrefix(q) { return 750 }
        if item.searchNameLower.contains(q) { return 650 }
        if item.searchEnglishLower.contains(q) { return 600 }
        if !item.searchPinyinInitials.isEmpty && item.searchPinyinInitials.contains(q) { return 550 }
        if !item.searchPinyinFull.isEmpty && item.searchPinyinFull.contains(q) { return 500 }

        // Fuzzy subsequence match on pinyin or English name
        if isSubsequence(q, in: item.searchEnglishLower) || isSubsequence(q, in: item.searchPinyinFull) {
            return 300
        }
        return nil
    }

    private static func isSubsequence(_ needle: String, in haystack: String) -> Bool {
        guard !needle.isEmpty, needle.count <= haystack.count else { return false }
        var idx = needle.startIndex
        for ch in haystack {
            if ch == needle[idx] {
                idx = needle.index(after: idx)
                if idx == needle.endIndex { return true }
            }
        }
        return false
    }
}

// MARK: - Store

final class MiniLaunchpadStore: ObservableObject {
    static let shared = MiniLaunchpadStore()

    private let pinnedKey = "MacKit.MiniLaunchpad.Pinned.v1"
    private let usageKey = "MacKit.MiniLaunchpad.Usage.v1"
    private let lastUsedKey = "MacKit.MiniLaunchpad.LastUsed.v1"

    @Published var apps: [LaunchpadAppItem] = []
    @Published var isScanning: Bool = false
    @Published var pinnedIDs: [String] = []
    @Published var usageCounts: [String: Int] = [:]
    @Published var lastUsedAt: [String: TimeInterval] = [:]

    private var lastScanTime: TimeInterval = 0
    private let scanQueue = DispatchQueue(label: "com.local.mackit.launchpad.scan", qos: .userInitiated)

    private init() {
        pinnedIDs = UserDefaults.standard.stringArray(forKey: pinnedKey) ?? []
        usageCounts = (UserDefaults.standard.dictionary(forKey: usageKey) as? [String: Int]) ?? [:]
        lastUsedAt = (UserDefaults.standard.dictionary(forKey: lastUsedKey) as? [String: TimeInterval]) ?? [:]
    }

    func preloadIfNeeded() {
        if apps.isEmpty || ProcessInfo.processInfo.systemUptime - lastScanTime > 20 {
            refreshApps(force: apps.isEmpty)
        }
    }

    func refreshApps(force: Bool = false) {
        if isScanning && !force { return }
        DispatchQueue.main.async {
            if self.apps.isEmpty {
                self.isScanning = true
            }
        }
        scanQueue.async { [weak self] in
            guard let self else { return }
            let scanned = self.scanInstalledApps()
            DispatchQueue.main.async {
                self.apps = scanned
                self.isScanning = false
                self.lastScanTime = ProcessInfo.processInfo.systemUptime
            }
        }
    }

    func isPinned(_ item: LaunchpadAppItem) -> Bool {
        pinnedIDs.contains(item.id)
    }

    func togglePin(_ item: LaunchpadAppItem) {
        if let idx = pinnedIDs.firstIndex(of: item.id) {
            pinnedIDs.remove(at: idx)
        } else {
            pinnedIDs.append(item.id)
        }
        UserDefaults.standard.set(pinnedIDs, forKey: pinnedKey)
    }

    func recordLaunch(_ item: LaunchpadAppItem) {
        usageCounts[item.id] = (usageCounts[item.id] ?? 0) + 1
        lastUsedAt[item.id] = Date().timeIntervalSince1970
        UserDefaults.standard.set(usageCounts, forKey: usageKey)
        UserDefaults.standard.set(lastUsedAt, forKey: lastUsedKey)
    }

    func filteredApps(query: String, mode: LaunchpadFilterMode) -> [LaunchpadAppItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let pinnedRank: [String: Int] = Dictionary(uniqueKeysWithValues: pinnedIDs.enumerated().map { ($0.element, $0.offset) })

        if !trimmed.isEmpty {
            let scored: [(LaunchpadAppItem, Int)] = apps.compactMap { item in
                guard let score = LaunchpadSearchHelper.matchScore(item: item, query: trimmed) else { return nil }
                return (item, score)
            }
            return scored.sorted { a, b in
                if a.1 != b.1 { return a.1 > b.1 }
                let pinA = pinnedRank[a.0.id]
                let pinB = pinnedRank[b.0.id]
                if (pinA != nil) != (pinB != nil) { return pinA != nil }
                let useA = usageCounts[a.0.id] ?? 0
                let useB = usageCounts[b.0.id] ?? 0
                if useA != useB { return useA > useB }
                return a.0.name.localizedStandardCompare(b.0.name) == .orderedAscending
            }.map(\.0)
        }

        let base: [LaunchpadAppItem]
        if mode == .frequent {
            base = apps.filter { pinnedRank[$0.id] != nil || (usageCounts[$0.id] ?? 0) > 0 }
        } else {
            base = apps
        }

        return base.sorted { a, b in
            let pinA = pinnedRank[a.id]
            let pinB = pinnedRank[b.id]
            if let pa = pinA, let pb = pinB { return pa < pb }
            if pinA != nil { return true }
            if pinB != nil { return false }

            if mode == .frequent {
                let useA = usageCounts[a.id] ?? 0
                let useB = usageCounts[b.id] ?? 0
                if useA != useB { return useA > useB }
                let timeA = lastUsedAt[a.id] ?? 0
                let timeB = lastUsedAt[b.id] ?? 0
                if timeA != timeB { return timeA > timeB }
            }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    private func scanInstalledApps() -> [LaunchpadAppItem] {
        let fm = FileManager.default
        let homeApps = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        let searchRoots: [URL] = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            homeApps,
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Cryptexes/App/System/Applications", isDirectory: true)
        ]

        var foundURLs: [URL] = []
        for root in searchRoots {
            collectAppBundles(in: root, maxDepth: 2, currentDepth: 0, fileManager: fm, results: &foundURLs)
        }

        var seenBundleIDs = Set<String>()
        var seenPaths = Set<String>()
        var items: [LaunchpadAppItem] = []
        let myBundleID = Bundle.main.bundleIdentifier ?? "com.local.mackit"

        for url in foundURLs {
            let resolvedURL = url.resolvingSymlinksInPath()
            let canonicalPath = resolvedURL.path
            guard !seenPaths.contains(canonicalPath) else { continue }

            let bundle = Bundle(url: resolvedURL)
            let info = bundle?.infoDictionary
            if let bgOnly = info?["LSBackgroundOnly"] as? Bool, bgOnly {
                continue
            }
            if let bgOnlyStr = info?["LSBackgroundOnly"] as? String, bgOnlyStr == "1" || bgOnlyStr.lowercased() == "true" {
                continue
            }

            let bundleID = bundle?.bundleIdentifier ?? ""
            if bundleID == myBundleID { continue }
            if !bundleID.isEmpty && seenBundleIDs.contains(bundleID) { continue }

            seenPaths.insert(canonicalPath)
            if !bundleID.isEmpty {
                seenBundleIDs.insert(bundleID)
            }

            let rawDisplay = fm.displayName(atPath: resolvedURL.path)
            let displayName = rawDisplay.hasSuffix(".app") ? String(rawDisplay.dropLast(4)) : rawDisplay
            let englishName = resolvedURL.deletingPathExtension().lastPathComponent

            let icon = NSWorkspace.shared.icon(forFile: resolvedURL.path)
            icon.size = NSSize(width: 48, height: 48)

            let pinyin = LaunchpadSearchHelper.pinyinTokens(for: displayName)
            let acronym = LaunchpadSearchHelper.acronym(for: englishName)

            items.append(LaunchpadAppItem(
                id: canonicalPath,
                name: displayName,
                englishName: englishName,
                bundleID: bundleID,
                url: resolvedURL,
                icon: icon,
                searchNameLower: displayName.lowercased(),
                searchEnglishLower: englishName.lowercased(),
                searchPinyinFull: pinyin.full,
                searchPinyinInitials: pinyin.initials,
                searchAcronym: acronym
            ))
        }

        return items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func collectAppBundles(
        in dir: URL,
        maxDepth: Int,
        currentDepth: Int,
        fileManager fm: FileManager,
        results: inout [URL]
    ) {
        guard currentDepth <= maxDepth else { return }
        guard let entries = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for entry in entries {
            let ext = entry.pathExtension.lowercased()
            if ext == "app" {
                results.append(entry)
                continue
            }
            if currentDepth < maxDepth {
                let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                if values?.isDirectory == true && values?.isPackage != true {
                    collectAppBundles(in: entry, maxDepth: maxDepth, currentDepth: currentDepth + 1, fileManager: fm, results: &results)
                }
            }
        }
    }
}

// MARK: - View State

final class MiniLaunchpadViewState: ObservableObject {
    @Published var query: String = ""
    @Published var filterMode: LaunchpadFilterMode = .all
    @Published var selectedIndex: Int = 0
    @Published var focusToken: Int = 0
}

// MARK: - Native Visual Effect & Auto-Focusing Search Field

private struct LaunchpadVisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

private struct LaunchpadSearchTextField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var focusToken: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSTextField {
        let tf = NSTextField()
        tf.isBordered = false
        tf.drawsBackground = false
        tf.focusRingType = .none
        tf.font = NSFont.systemFont(ofSize: 14, weight: .regular)
        tf.placeholderString = placeholder
        tf.delegate = context.coordinator
        tf.lineBreakMode = .byTruncatingTail
        tf.usesSingleLineMode = true
        return tf
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
        if context.coordinator.lastFocusToken != focusToken {
            context.coordinator.lastFocusToken = focusToken
            DispatchQueue.main.async {
                nsView.window?.makeFirstResponder(nsView)
                if let editor = nsView.currentEditor() {
                    editor.selectedRange = NSRange(location: nsView.stringValue.count, length: 0)
                }
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        @Binding var text: String
        var lastFocusToken: Int = -1

        init(text: Binding<String>) {
            _text = text
        }

        func controlTextDidChange(_ obj: Notification) {
            if let tf = obj.object as? NSTextField {
                text = tf.stringValue
            }
        }
    }
}

// MARK: - SwiftUI View

struct MiniLaunchpadView: View {
    @ObservedObject var store = MiniLaunchpadStore.shared
    @ObservedObject var state: MiniLaunchpadViewState
    var onLaunch: (LaunchpadAppItem) -> Void
    var onDismiss: () -> Void

    @State private var hoveredID: String? = nil

    static let columnsCount = 6
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: MiniLaunchpadView.columnsCount)

    private var displayedApps: [LaunchpadAppItem] {
        store.filteredApps(query: state.query, mode: state.filterMode)
    }

    var body: some View {
        let items = displayedApps

        ZStack {
            LaunchpadVisualEffectBackground()

            VStack(spacing: 0) {
                // Header: Search Bar + Mode Switcher
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundColor(.secondary)

                        LaunchpadSearchTextField(
                            text: $state.query,
                            placeholder: "搜索应用（支持中文 / 拼音 / 首字母）…",
                            focusToken: state.focusToken
                        )
                        .frame(height: 22)

                        if !state.query.isEmpty {
                            Button {
                                state.query = ""
                                state.selectedIndex = 0
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                    )

                    HStack(spacing: 2) {
                        ForEach(LaunchpadFilterMode.allCases) { mode in
                            let active = state.filterMode == mode && state.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            Button {
                                state.filterMode = mode
                                state.selectedIndex = 0
                            } label: {
                                Text(mode.label)
                                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(active ? Color.accentColor.opacity(0.22) : Color.clear)
                                    )
                                    .foregroundColor(active ? .accentColor : .secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
                }
                .padding(.horizontal, 16)
                .padding(.top, 15)
                .padding(.bottom, 12)

                Divider().opacity(0.35)

                // Main App Grid
                if store.isScanning && items.isEmpty {
                    VStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.regular)
                        Text("正在扫描已安装应用…")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if items.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: state.query.isEmpty ? "star" : "magnifyingglass")
                            .font(.system(size: 26))
                            .foregroundColor(.secondary.opacity(0.6))
                        Text(state.query.isEmpty ? "暂无常用应用，打开或右键置顶后会显示在这里" : "未找到匹配「\(state.query)」的应用")
                            .font(.system(size: 12.5))
                            .foregroundColor(.secondary)
                        if !state.query.isEmpty {
                            Button("清除搜索") {
                                state.query = ""
                                state.selectedIndex = 0
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.primary.opacity(0.08))
                            .cornerRadius(6)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            LazyVGrid(columns: columns, spacing: 10) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                    appCell(
                                        item: item,
                                        isSelected: index == state.selectedIndex,
                                        isHovered: hoveredID == item.id,
                                        isPinned: store.isPinned(item)
                                    )
                                    .id(item.id)
                                    .onHover { inside in
                                        hoveredID = inside ? item.id : (hoveredID == item.id ? nil : hoveredID)
                                    }
                                    .onTapGesture {
                                        onLaunch(item)
                                    }
                                    .contextMenu {
                                        Button("打开「\(item.name)」") {
                                            onLaunch(item)
                                        }
                                        Button(store.isPinned(item) ? "取消置顶" : "置顶到前排") {
                                            store.togglePin(item)
                                        }
                                        Divider()
                                        Button("在访达中显示") {
                                            onDismiss()
                                            NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                        }
                        .onChange(of: state.selectedIndex) { newIdx in
                            let current = displayedApps
                            if newIdx >= 0 && newIdx < current.count {
                                withAnimation(.easeOut(duration: 0.12)) {
                                    proxy.scrollTo(current[newIdx].id, anchor: .center)
                                }
                            }
                        }
                    }
                }

                Divider().opacity(0.35)

                // Footer Status Bar
                HStack(spacing: 8) {
                    if !state.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("找到 \(items.count) 个应用")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    } else {
                        Text("\(items.count) 个应用")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    Text("↵ 打开 · 方向键选择 · 右键置顶 · Esc 关闭")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary.opacity(0.85))

                    Button {
                        store.refreshApps(force: true)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("重新扫描应用列表")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
        .frame(width: 684, height: 472)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.primary.opacity(0.14), lineWidth: 0.75)
        )
        .onChange(of: state.query) { _ in
            state.selectedIndex = 0
        }
    }

    private func appCell(item: LaunchpadAppItem, isSelected: Bool, isHovered: Bool, isPinned: Bool) -> some View {
        VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Image(nsImage: item.icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 48, height: 48)
                    .shadow(color: .black.opacity(0.16), radius: 2, y: 1)

                if isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundColor(.white)
                        .padding(3)
                        .background(Circle().fill(Color.accentColor))
                        .offset(x: 5, y: -3)
                }
            }
            .padding(.top, 4)

            Text(item.name)
                .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                .foregroundColor(.primary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .truncationMode(.tail)
                .frame(height: 29, alignment: .top)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    isSelected
                        ? Color.accentColor.opacity(0.2)
                        : (isHovered ? Color.primary.opacity(0.08) : Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isSelected ? Color.accentColor.opacity(0.65) : Color.clear, lineWidth: 1.2)
        )
        .contentShape(Rectangle())
    }
}

// MARK: - Floating Panel & Controller

private final class MiniLaunchpadPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class MiniLaunchpadController: NSObject {
    static let shared = MiniLaunchpadController()

    private var panel: MiniLaunchpadPanel?
    private let state = MiniLaunchpadViewState()
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var previousApp: NSRunningApplication?
    private var isVisible: Bool = false

    private override init() {
        super.init()
    }

    func preload() {
        MiniLaunchpadStore.shared.preloadIfNeeded()
    }

    func toggle() {
        DispatchQueue.main.async {
            if self.isVisible {
                self.hide(restorePreviousApp: true)
            } else {
                self.show()
            }
        }
    }

    func show() {
        DispatchQueue.main.async {
            self.showOnMain()
        }
    }

    func hide(restorePreviousApp: Bool = false) {
        DispatchQueue.main.async {
            self.hideOnMain(restorePreviousApp: restorePreviousApp)
        }
    }

    private func showOnMain() {
        if isVisible {
            panel?.makeKeyAndOrderFront(nil)
            return
        }

        let front = NSWorkspace.shared.frontmostApplication
        if front?.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp = front
        } else {
            previousApp = nil
        }

        MiniLaunchpadStore.shared.preloadIfNeeded()
        state.query = ""
        state.selectedIndex = 0
        state.focusToken += 1

        let panel = ensurePanel()
        positionPanelOnCurrentScreen(panel)

        isVisible = true
        panel.alphaValue = 0
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }

        installMonitors()
    }

    private func hideOnMain(restorePreviousApp: Bool) {
        guard isVisible else { return }
        isVisible = false
        removeMonitors()
        panel?.orderOut(nil)

        if restorePreviousApp, let prev = previousApp, !prev.isTerminated {
            prev.activate(options: [])
        }
        previousApp = nil
    }

    private func ensurePanel() -> MiniLaunchpadPanel {
        if let existing = panel {
            return existing
        }

        let size = NSSize(width: 684, height: 472)
        let p = MiniLaunchpadPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        p.isMovableByWindowBackground = false
        p.hidesOnDeactivate = false

        let rootView = MiniLaunchpadView(
            state: state,
            onLaunch: { [weak self] item in
                self?.launch(item)
            },
            onDismiss: { [weak self] in
                self?.hide(restorePreviousApp: false)
            }
        )
        let hosting = NSHostingController(rootView: rootView)
        hosting.view.frame = NSRect(origin: .zero, size: size)
        p.contentViewController = hosting

        self.panel = p
        return p
    }

    private func positionPanelOnCurrentScreen(_ panel: NSPanel) {
        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let targetFrame = screen?.visibleFrame else { return }

        let size = panel.frame.size
        let x = targetFrame.midX - size.width / 2
        let y = targetFrame.midY - size.height / 2 + 24
        panel.setFrameOrigin(NSPoint(x: round(x), y: round(y)))
    }

    private func launch(_ item: LaunchpadAppItem) {
        MiniLaunchpadStore.shared.recordLaunch(item)
        hideOnMain(restorePreviousApp: false)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: item.url, configuration: config, completionHandler: nil)
    }

    private func installMonitors() {
        removeMonitors()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, self.isVisible, let panel = self.panel else { return }
            let loc = NSEvent.mouseLocation
            if !panel.frame.contains(loc) {
                self.hideOnMain(restorePreviousApp: false)
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else { return event }
            return self.handleKeyDown(event)
        }
    }

    private func removeMonitors() {
        if let m = globalClickMonitor {
            NSEvent.removeMonitor(m)
            globalClickMonitor = nil
        }
        if let m = localKeyMonitor {
            NSEvent.removeMonitor(m)
            localKeyMonitor = nil
        }
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        // Respect IME composition (e.g. Chinese Pinyin candidate selection)
        if let textView = panel?.firstResponder as? NSTextView, textView.hasMarkedText() {
            return event
        }

        let items = MiniLaunchpadStore.shared.filteredApps(query: state.query, mode: state.filterMode)
        let cols = MiniLaunchpadView.columnsCount

        switch event.keyCode {
        case 53: // Escape
            if !state.query.isEmpty {
                state.query = ""
                state.selectedIndex = 0
            } else {
                hideOnMain(restorePreviousApp: true)
            }
            return nil

        case 36, 76: // Return / Keypad Enter
            guard !items.isEmpty else { return nil }
            let idx = max(0, min(state.selectedIndex, items.count - 1))
            launch(items[idx])
            return nil

        case 123: // Left arrow
            guard state.query.isEmpty, !items.isEmpty else { return event }
            state.selectedIndex = max(0, state.selectedIndex - 1)
            return nil

        case 124: // Right arrow
            guard state.query.isEmpty, !items.isEmpty else { return event }
            state.selectedIndex = min(items.count - 1, state.selectedIndex + 1)
            return nil

        case 126: // Up arrow
            guard !items.isEmpty else { return nil }
            if state.selectedIndex >= cols {
                state.selectedIndex -= cols
            } else if !state.query.isEmpty && state.selectedIndex > 0 {
                state.selectedIndex -= 1
            }
            return nil

        case 125: // Down arrow
            guard !items.isEmpty else { return nil }
            if state.selectedIndex + cols < items.count {
                state.selectedIndex += cols
            } else if !state.query.isEmpty && state.selectedIndex + 1 < items.count {
                state.selectedIndex += 1
            }
            return nil

        default:
            return event
        }
    }
}
