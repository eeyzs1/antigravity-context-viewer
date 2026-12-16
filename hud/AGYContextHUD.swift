import Cocoa
import CoreGraphics

// MARK: - Models

struct QuotaPoolItem: Decodable {
    let title: String
    let w5hPct: Double?
    let w5hReset: String
    let w7dPct: Double?
    let w7dReset: String
}

struct SessionStats: Decodable {
    let totalTokens: Double
    let inputTokens: Double
    let outputTokens: Double
    let cacheReadTokens: Double
    let costUSD: Double
    let turnCount: Int
    let callCount: Int
}

struct ProjectStats: Decodable {
    let name: String
    let sessionCount: Int
    let totalTokens: Double
    let costUSD: Double
}

struct HudPayload: Decodable {
    let ok: Bool
    let ts: Double?
    let running: Bool?
    let lsConnected: Bool?
    let conversationId: String?
    let title: String?
    let project: String?
    let modelLabel: String?
    let contextUsed: Double?
    let contextBudget: Double?
    let contextPct: Double?
    let cacheHitPct: Double?
    let tps: Double?
    let ttftSec: Double?
    let speedPhase: String?
    let quotaPoolTitle: String?
    let quota5hPct: Double?
    let quota5hReset: String?
    let quota7dPct: Double?
    let quota7dReset: String?
    let pools: [QuotaPoolItem]?
    let session: SessionStats?
    let projectTotal: ProjectStats?
    let todayTokens: Double?
    let grandTotalTokens: Double?
    let totalCostUSD: Double?
    let error: String?
}

// MARK: - Formatting Helpers

func fmtTokens(_ raw: Double?) -> String {
    guard let v = raw, v.isFinite else { return "--" }
    if v >= 1e9 { return String(format: "%.2fB", v / 1e9) }
    if v >= 1e6 { return String(format: "%.1fM", v / 1e6) }
    if v >= 1e3 { return String(format: "%.1fK", v / 1e3) }
    return "\(Int(v.rounded()))"
}

func fmtUsd(_ raw: Double?) -> String {
    guard let v = raw, v.isFinite else { return "--" }
    if v == 0 { return "$0.00" }
    if v < 0.01 { return "<$0.01" }
    return String(format: "$%.2f", v)
}

func fmtPct(_ raw: Double?, decimals: Int = 1) -> String {
    guard let v = raw, v.isFinite else { return "--%" }
    if decimals == 0 { return "\(Int(v.rounded()))%" }
    return String(format: "%.\(decimals)f%%", v)
}

// MARK: - Floating Pill Panel

final class FloatingPillPanel: NSPanel {
    var onDragFinished: ((NSPoint) -> Void)?
    var onClick: (() -> Void)?
    private var dragStartScreen: NSPoint = .zero
    private var dragStartOrigin: NSPoint = .zero
    private var didDrag = false
    private(set) var isDragging = false

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func mouseDown(with event: NSEvent) {
        dragStartScreen = NSEvent.mouseLocation
        dragStartOrigin = frame.origin
        didDrag = false
        isDragging = true
    }

    override func mouseDragged(with event: NSEvent) {
        let cur = NSEvent.mouseLocation
        let dx = cur.x - dragStartScreen.x
        let dy = cur.y - dragStartScreen.y
        if hypot(dx, dy) > 4 {
            didDrag = true
            setFrameOrigin(NSPoint(x: dragStartOrigin.x + dx, y: dragStartOrigin.y + dy))
        }
    }

    override func mouseUp(with event: NSEvent) {
        isDragging = false
        if didDrag {
            onDragFinished?(frame.origin)
        } else {
            onClick?()
        }
        didDrag = false
    }
}

// MARK: - Popover Content View

final class HudPopoverViewController: NSViewController {
    private let titleLabel = NSTextField(labelWithString: "等待会话…")
    private let metaLabel = NSTextField(labelWithString: "--")
    private let ctxLabel = NSTextField(labelWithString: "上下文: --")
    private let speedLabel = NSTextField(labelWithString: "速率: --")
    private let sessLabel = NSTextField(labelWithString: "会话累计: --")
    private let projLabel = NSTextField(labelWithString: "项目累计: --")
    private let todayLabel = NSTextField(labelWithString: "今日 / 总计: --")
    private let quotaStack = NSStackView()
    private let followBtn = NSButton(title: "跟随 Antigravity: 开", target: nil, action: nil)

    var onToggleFollow: (() -> Void)?
    var onResetDock: (() -> Void)?
    var onRefresh: (() -> Void)?
    var onQuit: (() -> Void)?
    var followEnabled: Bool = true {
        didSet {
            followBtn.title = followEnabled ? "跟随 Antigravity: 开" : "始终置顶显示"
        }
    }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 348, height: 310))

        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1

        metaLabel.font = .systemFont(ofSize: 11)
        metaLabel.textColor = .secondaryLabelColor
        metaLabel.lineBreakMode = .byTruncatingTail

        for lbl in [ctxLabel, speedLabel, sessLabel, projLabel, todayLabel] {
            lbl.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
            lbl.lineBreakMode = .byTruncatingTail
        }

        quotaStack.orientation = .vertical
        quotaStack.alignment = .leading
        quotaStack.spacing = 4

        let sep1 = NSBox(); sep1.boxType = .separator
        let sep2 = NSBox(); sep2.boxType = .separator
        let sep3 = NSBox(); sep3.boxType = .separator

        followBtn.bezelStyle = .rounded
        followBtn.controlSize = .small
        followBtn.target = self
        followBtn.action = #selector(handleToggleFollow)

        let dockBtn = NSButton(title: "停靠左下角", target: self, action: #selector(handleResetDock))
        dockBtn.bezelStyle = .rounded
        dockBtn.controlSize = .small

        let refreshBtn = NSButton(title: "刷新", target: self, action: #selector(handleRefresh))
        refreshBtn.bezelStyle = .rounded
        refreshBtn.controlSize = .small

        let quitBtn = NSButton(title: "退出", target: self, action: #selector(handleQuit))
        quitBtn.bezelStyle = .rounded
        quitBtn.controlSize = .small

        let btnRow = NSStackView(views: [followBtn, dockBtn, refreshBtn, quitBtn])
        btnRow.orientation = .horizontal
        btnRow.spacing = 6

        let stack = NSStackView(views: [
            titleLabel,
            metaLabel,
            sep1,
            ctxLabel,
            speedLabel,
            sessLabel,
            projLabel,
            todayLabel,
            sep2,
            quotaStack,
            sep3,
            btnRow
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
            sep1.widthAnchor.constraint(equalTo: stack.widthAnchor),
            sep2.widthAnchor.constraint(equalTo: stack.widthAnchor),
            sep3.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])

        self.view = root
    }

    func update(with data: HudPayload?) {
        guard let d = data, d.ok else {
            titleLabel.stringValue = "AGY-Context HUD"
            metaLabel.stringValue = data?.error ?? "正在连接本地数据…"
            return
        }
        titleLabel.stringValue = d.title ?? "当前会话"
        let proj = d.project ?? "--"
        let model = d.modelLabel ?? "--"
        metaLabel.stringValue = "[\(proj)]  \(model)"

        let ctxPctStr = fmtPct(d.contextPct, decimals: 1)
        let usedStr = fmtTokens(d.contextUsed)
        let capStr = fmtTokens(d.contextBudget)
        let cacheStr = fmtPct(d.cacheHitPct, decimals: 0)
        ctxLabel.stringValue = "上下文: \(ctxPctStr) (\(usedStr) / \(capStr)) · 缓存命中 \(cacheStr)"

        let tpsStr = d.tps != nil ? String(format: "%.1f tok/s", d.tps!) : "-- tok/s"
        let ttftStr = d.ttftSec != nil ? String(format: "%.2fs", d.ttftSec!) : "--"
        speedLabel.stringValue = "速率: \(tpsStr) · 首字 \(ttftStr) · \(d.running == true ? "生成中" : "就绪")"

        if let s = d.session {
            sessLabel.stringValue = "本会话: \(fmtTokens(s.totalTokens)) (入 \(fmtTokens(s.inputTokens)) / 出 \(fmtTokens(s.outputTokens)) · \(fmtUsd(s.costUSD)))"
        }
        if let p = d.projectTotal {
            projLabel.stringValue = "本项目(\(p.name)): \(fmtTokens(p.totalTokens)) · \(p.sessionCount) 会话 · \(fmtUsd(p.costUSD))"
        }
        todayLabel.stringValue = "今日: \(fmtTokens(d.todayTokens)) · 累计: \(fmtTokens(d.grandTotalTokens)) (\(fmtUsd(d.totalCostUSD)))"

        quotaStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if let pools = d.pools, !pools.isEmpty {
            for pool in pools.prefix(3) {
                let p5 = fmtPct(pool.w5hPct, decimals: 0)
                let p7 = fmtPct(pool.w7dPct, decimals: 0)
                let r5 = pool.w5hReset.isEmpty ? "" : "(\(pool.w5hReset))"
                let r7 = pool.w7dReset.isEmpty ? "" : "(\(pool.w7dReset))"
                let row = NSTextField(labelWithString: "\(pool.title): 5H \(p5)\(r5) · 7D \(p7)\(r7)")
                row.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
                row.textColor = .secondaryLabelColor
                quotaStack.addArrangedSubview(row)
            }
        } else {
            let empty = NSTextField(labelWithString: "配额: 等待语言服务器就绪")
            empty.font = .systemFont(ofSize: 11)
            empty.textColor = .secondaryLabelColor
            quotaStack.addArrangedSubview(empty)
        }
    }

    @objc private func handleToggleFollow() { onToggleFollow?() }
    @objc private func handleResetDock() { onResetDock?() }
    @objc private func handleRefresh() { onRefresh?() }
    @objc private func handleQuit() { onQuit?() }
}

// MARK: - App Delegate

final class HudAppDelegate: NSObject, NSApplicationDelegate {
    private var panel: FloatingPillPanel!
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private let popoverVC = HudPopoverViewController()

    private let dotView = NSView()
    private let ctxField = NSTextField(labelWithString: "Ctx --%")
    private let speedField = NSTextField(labelWithString: "-- tok/s")
    private let quotaField = NSTextField(labelWithString: "5H --% · 7D --%")
    private let sessField = NSTextField(labelWithString: "Sess --")

    private var bridgeProc: Process?
    private var bridgeStdin: Pipe?
    private var stdoutBuffer = Data()
    private var latestPayload: HudPayload?

    private var followAntigravity = true
    private var manualHidden = false
    private var lastDockedWindowFrame: NSRect?
    private let defaults = UserDefaults.standard
    private let kOffsetX = "hud_offset_x"
    private let kOffsetY = "hud_offset_y"
    private let kFollow = "hud_follow_antigravity"

    private var offsetX: CGFloat = 16
    private var offsetY: CGFloat = 10

    func applicationDidFinishLaunching(_ notification: Notification) {
        if defaults.object(forKey: kOffsetX) != nil {
            offsetX = CGFloat(defaults.double(forKey: kOffsetX))
            offsetY = CGFloat(defaults.double(forKey: kOffsetY))
        }
        if defaults.object(forKey: kFollow) != nil {
            followAntigravity = defaults.bool(forKey: kFollow)
        }

        setupFloatingPanel()
        setupStatusBar()
        setupPopover()
        startBridgeWorker()

        Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            self?.syncWindowPositionAndVisibility()
        }
        syncWindowPositionAndVisibility()
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopBridgeWorker()
    }

    private func setupFloatingPanel() {
        panel = FloatingPillPanel(
            contentRect: NSRect(x: 200, y: 120, width: 390, height: 28),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false

        let fx = NSVisualEffectView(frame: panel.contentView!.bounds)
        fx.autoresizingMask = [.width, .height]
        fx.material = .hudWindow
        fx.blendingMode = .behindWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 11
        fx.layer?.masksToBounds = true
        fx.layer?.borderWidth = 0.75
        fx.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        panel.contentView = fx

        dotView.wantsLayer = true
        dotView.layer?.cornerRadius = 3.5
        dotView.layer?.backgroundColor = NSColor.systemGreen.cgColor
        dotView.translatesAutoresizingMaskIntoConstraints = false

        for f in [ctxField, speedField, quotaField, sessField] {
            f.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
            f.textColor = .labelColor
            f.lineBreakMode = .byClipping
        }
        quotaField.textColor = .secondaryLabelColor
        sessField.textColor = .secondaryLabelColor

        let sep1 = makeSep()
        let sep2 = makeSep()
        let sep3 = makeSep()

        let stack = NSStackView(views: [dotView, ctxField, sep1, speedField, sep2, quotaField, sep3, sessField])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 7
        stack.translatesAutoresizingMaskIntoConstraints = false
        fx.addSubview(stack)

        NSLayoutConstraint.activate([
            dotView.widthAnchor.constraint(equalToConstant: 7),
            dotView.heightAnchor.constraint(equalToConstant: 7),
            stack.leadingAnchor.constraint(equalTo: fx.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: fx.trailingAnchor, constant: -10),
            stack.centerYAnchor.constraint(equalTo: fx.centerYAnchor)
        ])

        panel.onClick = { [weak self] in self?.togglePopover() }
        panel.onDragFinished = { [weak self] newOrigin in
            guard let self else { return }
            if let win = self.lastDockedWindowFrame {
                self.offsetX = newOrigin.x - win.origin.x
                self.offsetY = newOrigin.y - win.origin.y
                self.defaults.set(Double(self.offsetX), forKey: self.kOffsetX)
                self.defaults.set(Double(self.offsetY), forKey: self.kOffsetY)
            }
        }
    }

    private func makeSep() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.45).cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
        v.widthAnchor.constraint(equalToConstant: 1).isActive = true
        v.heightAnchor.constraint(equalToConstant: 11).isActive = true
        return v
    }

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "AGY"
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)

        let menu = NSMenu()
        menu.addItem(withTitle: "显示 / 隐藏悬浮条", action: #selector(toggleManualHide), keyEquivalent: "")
        menu.addItem(withTitle: "切换跟随 Antigravity", action: #selector(toggleFollowMode), keyEquivalent: "")
        menu.addItem(withTitle: "重置到左下角", action: #selector(resetDockPosition), keyEquivalent: "")
        menu.addItem(withTitle: "立即刷新数据", action: #selector(forceRefresh), keyEquivalent: "")
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "退出 AGY-Context HUD", action: #selector(quitApp), keyEquivalent: "q")
        statusItem.menu = menu
    }

    private func setupPopover() {
        popover.contentViewController = popoverVC
        popover.behavior = .transient
        popoverVC.followEnabled = followAntigravity
        popoverVC.onToggleFollow = { [weak self] in self?.toggleFollowMode() }
        popoverVC.onResetDock = { [weak self] in self?.resetDockPosition() }
        popoverVC.onRefresh = { [weak self] in self?.forceRefresh() }
        popoverVC.onQuit = { [weak self] in self?.quitApp() }
    }

    private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else if let content = panel.contentView {
            popoverVC.update(with: latestPayload)
            popover.show(relativeTo: content.bounds, of: content, preferredEdge: .maxY)
        }
    }

    @objc private func toggleManualHide() {
        manualHidden.toggle()
        syncWindowPositionAndVisibility()
    }

    @objc private func toggleFollowMode() {
        followAntigravity.toggle()
        defaults.set(followAntigravity, forKey: kFollow)
        popoverVC.followEnabled = followAntigravity
        syncWindowPositionAndVisibility()
    }

    @objc private func resetDockPosition() {
        offsetX = 16
        offsetY = 10
        defaults.set(Double(offsetX), forKey: kOffsetX)
        defaults.set(Double(offsetY), forKey: kOffsetY)
        syncWindowPositionAndVisibility()
    }

    @objc private func forceRefresh() {
        guard let stdinPipe = bridgeStdin else { return }
        if let d = "force\n".data(using: .utf8) {
            try? stdinPipe.fileHandleForWriting.write(contentsOf: d)
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Window Tracking

    private func findAntigravityWindowCocoaFrame() -> NSRect? {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        var bestFrame: NSRect?
        var bestArea: CGFloat = 0

        for win in info {
            guard let owner = win[kCGWindowOwnerName as String] as? String, owner == "Antigravity" else { continue }
            let layer = win[kCGWindowLayer as String] as? Int ?? 0
            if layer != 0 { continue }
            guard let boundsDict = win[kCGWindowBounds as String] as? [String: Any],
                  let qRect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { continue }
            if qRect.width < 320 || qRect.height < 260 { continue }
            let area = qRect.width * qRect.height
            if area > bestArea {
                bestArea = area
                let cocoaY = primaryHeight - qRect.origin.y - qRect.height
                bestFrame = NSRect(x: qRect.origin.x, y: cocoaY, width: qRect.width, height: qRect.height)
            }
        }
        return bestFrame
    }

    private func syncWindowPositionAndVisibility() {
        if manualHidden {
            panel.orderOut(nil)
            return
        }

        let frontApp = NSWorkspace.shared.frontmostApplication
        let frontName = frontApp?.localizedName ?? ""
        let frontBid = frontApp?.bundleIdentifier ?? ""
        let isAntigravityFront = frontName == "Antigravity" || frontBid.lowercased().contains("antigravity")
        let isSelfFront = frontBid == Bundle.main.bundleIdentifier

        if let agFrame = findAntigravityWindowCocoaFrame() {
            lastDockedWindowFrame = agFrame
            if !panel.isDragging && !popover.isShown {
                var targetX = agFrame.origin.x + offsetX
                var targetY = agFrame.origin.y + offsetY
                let fitting = panel.contentView?.fittingSize ?? NSSize(width: 390, height: 28)
                let panelW = max(280, fitting.width)
                let panelH: CGFloat = 28

                if let screen = NSScreen.screens.first(where: { $0.frame.intersects(agFrame) }) ?? NSScreen.main {
                    let vf = screen.visibleFrame
                    targetX = min(max(targetX, vf.minX + 6), vf.maxX - panelW - 6)
                    targetY = min(max(targetY, vf.minY + 6), vf.maxY - panelH - 6)
                }
                panel.setFrame(NSRect(x: targetX, y: targetY, width: panelW, height: panelH), display: false)
            }
        }

        let shouldShow = !followAntigravity || isAntigravityFront || isSelfFront || popover.isShown
        if shouldShow && (lastDockedWindowFrame != nil || !followAntigravity) {
            if !panel.isVisible {
                panel.orderFrontRegardless()
            }
        } else {
            if panel.isVisible && !popover.isShown {
                panel.orderOut(nil)
            }
        }
    }

    // MARK: - Node Bridge Worker

    private func resolveNodeExecutable() -> String {
        let candidates = ["/opt/homebrew/bin/node", "/usr/local/bin/node", "/usr/bin/node"]
        for c in candidates where FileManager.default.isExecutableFile(atPath: c) {
            return c
        }
        return "/usr/bin/env"
    }

    private func startBridgeWorker() {
        let fm = FileManager.default
        let resBridge = Bundle.main.resourcePath.map { "\($0)/hud-bridge.mjs" } ?? ""
        let home = NSHomeDirectory()
        let fallbackBridge = "\(home)/work/antigravity-context-viewer/hud/hud-bridge.mjs"
        let bridgePath = fm.fileExists(atPath: resBridge) ? resBridge : fallbackBridge

        let pluginRoot = "\(home)/.gemini/config/plugins/context-viewer"
        let workRoot = "\(home)/work/antigravity-context-viewer"
        let dataRoot = fm.fileExists(atPath: "\(pluginRoot)/live-host.js") ? pluginRoot : workRoot

        let nodeBin = resolveNodeExecutable()
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: nodeBin)
        var args = [bridgePath, "--root", dataRoot]
        if nodeBin == "/usr/bin/env" { args.insert("node", at: 0) }
        proc.arguments = args

        let outPipe = Pipe()
        let inPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardInput = inPipe
        proc.standardError = FileHandle.nullDevice

        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty { return }
            DispatchQueue.main.async {
                self?.consumeBridgeOutput(chunk)
            }
        }

        proc.terminationHandler = { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                if self?.bridgeProc === proc {
                    self?.startBridgeWorker()
                }
            }
        }

        do {
            try proc.run()
            bridgeProc = proc
            bridgeStdin = inPipe
        } catch {
            ctxField.stringValue = "HUD 启动失败"
        }
    }

    private func stopBridgeWorker() {
        if let proc = bridgeProc {
            bridgeProc = nil
            proc.terminate()
        }
    }

    private func consumeBridgeOutput(_ chunk: Data) {
        stdoutBuffer.append(chunk)
        while let newlineIdx = stdoutBuffer.firstIndex(of: 0x0A) {
            let lineData = stdoutBuffer.subdata(in: 0..<newlineIdx)
            stdoutBuffer.removeSubrange(0...newlineIdx)
            guard !lineData.isEmpty,
                  let payload = try? JSONDecoder().decode(HudPayload.self, from: lineData) else { continue }
            latestPayload = payload
            applyPayloadToUI(payload)
        }
    }

    private func applyPayloadToUI(_ d: HudPayload) {
        guard d.ok else {
            dotView.layer?.backgroundColor = NSColor.systemGray.cgColor
            ctxField.stringValue = "Ctx --%"
            speedField.stringValue = "-- tok/s"
            return
        }

        dotView.layer?.backgroundColor = (d.running == true ? NSColor.systemBlue : NSColor.systemGreen).cgColor

        let pctVal = d.contextPct ?? 0
        ctxField.stringValue = "Ctx \(fmtPct(d.contextPct, decimals: 1))"
        if d.contextPct == nil {
            ctxField.textColor = .secondaryLabelColor
        } else if pctVal >= 85 {
            ctxField.textColor = .systemRed
        } else if pctVal >= 70 {
            ctxField.textColor = .systemOrange
        } else {
            ctxField.textColor = .labelColor
        }

        if let tps = d.tps {
            speedField.stringValue = String(format: "%.1f tok/s", tps)
            speedField.textColor = .systemGreen
        } else {
            speedField.stringValue = "-- tok/s"
            speedField.textColor = .secondaryLabelColor
        }

        let p5 = fmtPct(d.quota5hPct, decimals: 0)
        let p7 = fmtPct(d.quota7dPct, decimals: 0)
        quotaField.stringValue = "5H \(p5) · 7D \(p7)"
        sessField.stringValue = "Sess \(fmtTokens(d.session?.totalTokens))"

        if let btn = statusItem.button {
            btn.title = "AGY \(fmtPct(d.contextPct, decimals: 0))"
        }
        if popover.isShown {
            popoverVC.update(with: d)
        }
        syncWindowPositionAndVisibility()
    }
}

// MARK: - Entry Point

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = HudAppDelegate()
app.delegate = delegate
app.run()
