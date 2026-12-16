import Cocoa
import CoreGraphics

// MARK: - Models

struct ContextBreakdown: Decodable {
    let instructionsAndTools: Double
    let conversation: Double
    let free: Double
}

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
    let contextBreakdown: ContextBreakdown?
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

func fmtCap(_ raw: Double?) -> String {
    guard let v = raw, v.isFinite, v > 0 else { return "--" }
    if v >= 1e6 {
        let m = v / 1e6
        return m.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(m))M" : String(format: "%.1fM", m)
    }
    if v >= 1e3 {
        let k = v / 1e3
        return k.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(k))K" : String(format: "%.1fK", k)
    }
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

// MARK: - Custom Drawing Controls (Antigravity Indicator Style)

final class RingProgressView: NSView {
    var fraction: CGFloat = 0 { didSet { needsDisplay = true } }
    var ringColor: NSColor = .labelColor { didSet { needsDisplay = true } }
    var trackColor: NSColor = NSColor.labelColor.withAlphaComponent(0.14) { didSet { needsDisplay = true } }
    var lineWidth: CGFloat = 2.2 { didSet { needsDisplay = true } }

    override var intrinsicContentSize: NSSize { NSSize(width: 16, height: 16) }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let side = min(bounds.width, bounds.height) - lineWidth
        guard side > 2 else { return }
        let center = NSPoint(x: bounds.midX, y: bounds.midY)
        let radius = side / 2

        let track = NSBezierPath()
        track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
        track.lineWidth = lineWidth
        trackColor.setStroke()
        track.stroke()

        let clamped = max(0, min(1, fraction))
        if clamped > 0.005 {
            let startDeg: CGFloat = 90
            let endDeg: CGFloat = 90 - 360 * clamped
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: radius, startAngle: startDeg, endAngle: endDeg, clockwise: true)
            arc.lineWidth = lineWidth
            arc.lineCapStyle = .round
            ringColor.setStroke()
            arc.stroke()
        }
    }
}

final class SegmentedContextBar: NSView {
    var instrRatio: CGFloat = 0 { didSet { needsDisplay = true } }
    var convRatio: CGFloat = 0 { didSet { needsDisplay = true } }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 6) }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let r = bounds
        guard r.width > 4, r.height > 2 else { return }
        let radius = r.height / 2

        NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).addClip()

        NSColor.labelColor.withAlphaComponent(0.10).setFill()
        r.fill()

        let w1 = max(0, min(r.width, r.width * instrRatio))
        let w2 = max(0, min(r.width - w1, r.width * convRatio))

        if w1 > 0 {
            NSColor.labelColor.withAlphaComponent(0.72).setFill()
            NSRect(x: r.minX, y: r.minY, width: w1, height: r.height).fill()
        }
        if w2 > 0 {
            NSColor.labelColor.withAlphaComponent(0.36).setFill()
            NSRect(x: r.minX + w1, y: r.minY, width: w2, height: r.height).fill()
        }
    }
}

final class LegendDotView: NSView {
    var fillColor: NSColor? { didSet { needsDisplay = true } }
    var strokeColor: NSColor? { didSet { needsDisplay = true } }

    init(fill: NSColor?, stroke: NSColor? = nil) {
        self.fillColor = fill
        self.strokeColor = stroke
        super.init(frame: NSRect(x: 0, y: 0, width: 8, height: 8))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: 8, height: 8) }

    override func draw(_ dirtyRect: NSRect) {
        let inset = bounds.insetBy(dx: 0.75, dy: 0.75)
        let path = NSBezierPath(ovalIn: inset)
        if let fill = fillColor {
            fill.setFill()
            path.fill()
        }
        if let stroke = strokeColor {
            path.lineWidth = 1.2
            stroke.setStroke()
            path.stroke()
        }
    }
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

// MARK: - Popover Content View (Antigravity Indicator Style)

final class HudPopoverViewController: NSViewController {
    private let ctxPctLabel = NSTextField(labelWithString: "--% used")
    private let ctxRatioLabel = NSTextField(labelWithString: "-- of -- tokens")
    private let segBar = SegmentedContextBar()
    private let instrValLabel = NSTextField(labelWithString: "--")
    private let convValLabel = NSTextField(labelWithString: "--")
    private let freeValLabel = NSTextField(labelWithString: "--")

    private let usageStack = NSStackView()

    private let speedValLabel = NSTextField(labelWithString: "--")
    private let sessKeyLabel = NSTextField(labelWithString: "This session")
    private let sessValLabel = NSTextField(labelWithString: "--")
    private let projKeyLabel = NSTextField(labelWithString: "Project")
    private let projValLabel = NSTextField(labelWithString: "--")
    private let todayValLabel = NSTextField(labelWithString: "--")

    private let followBtn = NSButton(title: "Follow", target: nil, action: nil)

    var onToggleFollow: (() -> Void)?
    var onResetDock: (() -> Void)?
    var onRefresh: (() -> Void)?
    var onQuit: (() -> Void)?
    var followEnabled: Bool = true {
        didSet {
            followBtn.title = followEnabled ? "Follow: On" : "Always Show"
        }
    }

    private func makeSectionHeader(_ text: String) -> NSTextField {
        let lbl = NSTextField(labelWithString: text)
        lbl.font = .systemFont(ofSize: 12, weight: .medium)
        lbl.textColor = .secondaryLabelColor
        return lbl
    }

    private func makeLegendRow(dot: NSView, title: String, valueLabel: NSTextField) -> NSStackView {
        let t = NSTextField(labelWithString: title)
        t.font = .systemFont(ofSize: 12.5, weight: .regular)
        t.textColor = .labelColor

        valueLabel.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .regular)
        valueLabel.textColor = .labelColor
        valueLabel.alignment = .right
        valueLabel.setContentHuggingPriority(.required, for: .horizontal)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let row = NSStackView(views: [dot, t, spacer, valueLabel])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private func makeMetricRow(keyLabel: NSTextField, valLabel: NSTextField, valColor: NSColor = .labelColor) -> NSStackView {
        keyLabel.font = .systemFont(ofSize: 12, weight: .regular)
        keyLabel.textColor = .secondaryLabelColor
        keyLabel.lineBreakMode = .byTruncatingTail

        valLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        valLabel.textColor = valColor
        valLabel.alignment = .right
        valLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let row = NSStackView(views: [keyLabel, spacer, valLabel])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private func makeDivider() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
        v.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return v
    }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 344, height: 470))

        // 1. Context Window section (matches Antigravity Indicator)
        let ctxHeader = makeSectionHeader("Context Window")

        ctxPctLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        ctxRatioLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        ctxRatioLabel.textColor = .secondaryLabelColor
        ctxRatioLabel.alignment = .right

        let ctxSpacer = NSView()
        ctxSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let ctxTopRow = NSStackView(views: [ctxPctLabel, ctxSpacer, ctxRatioLabel])
        ctxTopRow.orientation = .horizontal
        ctxTopRow.alignment = .firstBaseline

        segBar.translatesAutoresizingMaskIntoConstraints = false
        segBar.heightAnchor.constraint(equalToConstant: 6).isActive = true

        let instrRow = makeLegendRow(
            dot: LegendDotView(fill: NSColor.labelColor.withAlphaComponent(0.72)),
            title: "Instructions and tools",
            valueLabel: instrValLabel
        )
        let convRow = makeLegendRow(
            dot: LegendDotView(fill: NSColor.labelColor.withAlphaComponent(0.36)),
            title: "Conversation",
            valueLabel: convValLabel
        )
        let freeRow = makeLegendRow(
            dot: LegendDotView(fill: nil, stroke: NSColor.secondaryLabelColor.withAlphaComponent(0.7)),
            title: "Free",
            valueLabel: freeValLabel
        )

        // 2. Usage section (matches Antigravity Indicator)
        let usageHeader = makeSectionHeader("Usage")
        usageStack.orientation = .vertical
        usageStack.alignment = .leading
        usageStack.spacing = 9

        // 3. Speed & Tokens section
        let speedHeader = makeSectionHeader("Speed & Tokens")
        let speedRow = makeMetricRow(keyLabel: NSTextField(labelWithString: "Speed"), valLabel: speedValLabel, valColor: .systemGreen)
        let sessRow = makeMetricRow(keyLabel: sessKeyLabel, valLabel: sessValLabel)
        let projRow = makeMetricRow(keyLabel: projKeyLabel, valLabel: projValLabel)
        let todayRow = makeMetricRow(keyLabel: NSTextField(labelWithString: "Today · Cache"), valLabel: todayValLabel)

        // 4. Compact action bar
        followBtn.bezelStyle = .rounded
        followBtn.controlSize = .mini
        followBtn.target = self
        followBtn.action = #selector(handleToggleFollow)

        let dockBtn = NSButton(title: "Bottom-Left", target: self, action: #selector(handleResetDock))
        dockBtn.bezelStyle = .rounded
        dockBtn.controlSize = .mini

        let refreshBtn = NSButton(title: "Refresh", target: self, action: #selector(handleRefresh))
        refreshBtn.bezelStyle = .rounded
        refreshBtn.controlSize = .mini

        let quitBtn = NSButton(title: "Quit", target: self, action: #selector(handleQuit))
        quitBtn.bezelStyle = .rounded
        quitBtn.controlSize = .mini

        let btnRow = NSStackView(views: [followBtn, dockBtn, refreshBtn, quitBtn])
        btnRow.orientation = .horizontal
        btnRow.spacing = 6

        let div1 = makeDivider()
        let div2 = makeDivider()
        let div3 = makeDivider()

        let stack = NSStackView(views: [
            ctxHeader,
            ctxTopRow,
            segBar,
            instrRow,
            convRow,
            freeRow,
            div1,
            usageHeader,
            usageStack,
            div2,
            speedHeader,
            speedRow,
            sessRow,
            projRow,
            todayRow,
            div3,
            btnRow
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7
        stack.setCustomSpacing(4, after: ctxHeader)
        stack.setCustomSpacing(10, after: freeRow)
        stack.setCustomSpacing(10, after: div1)
        stack.setCustomSpacing(6, after: usageHeader)
        stack.setCustomSpacing(10, after: usageStack)
        stack.setCustomSpacing(10, after: div2)
        stack.setCustomSpacing(5, after: speedHeader)
        stack.setCustomSpacing(10, after: todayRow)
        stack.setCustomSpacing(8, after: div3)
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
            ctxTopRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            segBar.widthAnchor.constraint(equalTo: stack.widthAnchor),
            instrRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            convRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            freeRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            div1.widthAnchor.constraint(equalTo: stack.widthAnchor),
            usageStack.widthAnchor.constraint(equalTo: stack.widthAnchor),
            div2.widthAnchor.constraint(equalTo: stack.widthAnchor),
            speedRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            sessRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            projRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            todayRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            div3.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])

        self.view = root
    }

    private func buildQuotaLine(label: String, reset: String, pct: Double?) -> NSStackView {
        let leftStack = NSStackView()
        leftStack.orientation = .vertical
        leftStack.alignment = .leading
        leftStack.spacing = 1

        let mainLbl = NSTextField(labelWithString: label)
        mainLbl.font = .systemFont(ofSize: 12.5, weight: .regular)
        mainLbl.textColor = .secondaryLabelColor
        leftStack.addArrangedSubview(mainLbl)

        if !reset.isEmpty {
            let subLbl = NSTextField(labelWithString: "Resets in \(reset)")
            subLbl.font = .systemFont(ofSize: 11.5, weight: .regular)
            subLbl.textColor = .tertiaryLabelColor
            leftStack.addArrangedSubview(subLbl)
        }

        let pctLbl = NSTextField(labelWithString: pct != nil ? "\(Int(pct!.rounded()))% left" : "--% left")
        pctLbl.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .regular)
        pctLbl.textColor = .secondaryLabelColor
        pctLbl.alignment = .right

        let ring = RingProgressView()
        ring.translatesAutoresizingMaskIntoConstraints = false
        ring.widthAnchor.constraint(equalToConstant: 15).isActive = true
        ring.heightAnchor.constraint(equalToConstant: 15).isActive = true
        ring.lineWidth = 2.0
        let val = pct ?? 0
        ring.fraction = CGFloat(val / 100.0)
        if pct == nil {
            ring.ringColor = .tertiaryLabelColor
        } else if val <= 15 {
            ring.ringColor = .systemRed
        } else if val <= 35 {
            ring.ringColor = .systemOrange
        } else {
            ring.ringColor = NSColor(calibratedRed: 0.24, green: 0.65, blue: 0.30, alpha: 1.0)
        }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let row = NSStackView(views: [leftStack, spacer, pctLbl, ring])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    func update(with data: HudPayload?) {
        guard let d = data, d.ok else {
            ctxPctLabel.stringValue = "--% used"
            ctxRatioLabel.stringValue = data?.error ?? "Connecting…"
            return
        }

        let pct = d.contextPct ?? 0
        ctxPctLabel.stringValue = "\(Int(pct.rounded()))% used"
        ctxRatioLabel.stringValue = "\(fmtTokens(d.contextUsed)) of \(fmtCap(d.contextBudget)) tokens"

        let budget = max(1.0, d.contextBudget ?? 0)
        let instr = d.contextBreakdown?.instructionsAndTools ?? 0
        let conv = d.contextBreakdown?.conversation ?? (d.contextUsed ?? 0)
        let free = d.contextBreakdown?.free ?? max(0, (d.contextBudget ?? 0) - (d.contextUsed ?? 0))

        segBar.instrRatio = CGFloat(instr / budget)
        segBar.convRatio = CGFloat(conv / budget)
        instrValLabel.stringValue = fmtTokens(instr)
        convValLabel.stringValue = fmtTokens(conv)
        freeValLabel.stringValue = fmtTokens(free)

        usageStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if let pools = d.pools, !pools.isEmpty {
            for pool in pools.prefix(2) {
                let poolTitle = NSTextField(labelWithString: pool.title)
                poolTitle.font = .systemFont(ofSize: 13, weight: .semibold)
                poolTitle.textColor = .labelColor
                usageStack.addArrangedSubview(poolTitle)

                let r7 = buildQuotaLine(label: "Weekly limit", reset: pool.w7dReset, pct: pool.w7dPct)
                usageStack.addArrangedSubview(r7)
                r7.widthAnchor.constraint(equalTo: usageStack.widthAnchor).isActive = true

                let r5 = buildQuotaLine(label: "5h limit", reset: pool.w5hReset, pct: pool.w5hPct)
                usageStack.addArrangedSubview(r5)
                r5.widthAnchor.constraint(equalTo: usageStack.widthAnchor).isActive = true
            }
        } else {
            let empty = NSTextField(labelWithString: "Waiting for quota snapshot…")
            empty.font = .systemFont(ofSize: 12)
            empty.textColor = .secondaryLabelColor
            usageStack.addArrangedSubview(empty)
        }

        let tpsStr = d.tps != nil ? String(format: "%.1f tok/s", d.tps!) : "-- tok/s"
        let ttftStr = d.ttftSec != nil ? String(format: "%.1fs", d.ttftSec!) : "--"
        speedValLabel.stringValue = "\(tpsStr) · TTFT \(ttftStr)"
        speedValLabel.textColor = d.tps != nil ? NSColor(calibratedRed: 0.16, green: 0.65, blue: 0.34, alpha: 1.0) : .secondaryLabelColor

        if let s = d.session {
            let titleShort = (d.title ?? "Session").prefix(18)
            sessKeyLabel.stringValue = "Session (\(titleShort))"
            sessValLabel.stringValue = "\(fmtTokens(s.totalTokens)) · \(fmtUsd(s.costUSD))"
        }
        if let p = d.projectTotal {
            projKeyLabel.stringValue = "Project (\(p.name))"
            projValLabel.stringValue = "\(fmtTokens(p.totalTokens)) · \(fmtUsd(p.costUSD))"
        }
        todayValLabel.stringValue = "\(fmtTokens(d.todayTokens)) · \(fmtPct(d.cacheHitPct, decimals: 0))"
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

    private let ctxRing = RingProgressView()
    private let ctxField = NSTextField(labelWithString: "--%")
    private let speedField = NSTextField(labelWithString: "-- tok/s")
    private let quotaRing = RingProgressView()
    private let quotaField = NSTextField(labelWithString: "5H --%")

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
            contentRect: NSRect(x: 200, y: 120, width: 256, height: 28),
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
        fx.material = .popover
        fx.blendingMode = .behindWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 14
        fx.layer?.masksToBounds = true
        fx.layer?.borderWidth = 0.75
        fx.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        panel.contentView = fx

        ctxRing.translatesAutoresizingMaskIntoConstraints = false
        ctxRing.lineWidth = 2.2
        ctxRing.ringColor = .labelColor

        quotaRing.translatesAutoresizingMaskIntoConstraints = false
        quotaRing.lineWidth = 2.0
        quotaRing.ringColor = NSColor(calibratedRed: 0.24, green: 0.65, blue: 0.30, alpha: 1.0)

        for f in [ctxField, speedField, quotaField] {
            f.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
            f.textColor = .labelColor
            f.lineBreakMode = .byClipping
        }
        quotaField.textColor = .secondaryLabelColor

        let sep1 = makeSep()
        let sep2 = makeSep()

        let ctxGroup = NSStackView(views: [ctxRing, ctxField])
        ctxGroup.orientation = .horizontal
        ctxGroup.alignment = .centerY
        ctxGroup.spacing = 5

        let quotaGroup = NSStackView(views: [quotaRing, quotaField])
        quotaGroup.orientation = .horizontal
        quotaGroup.alignment = .centerY
        quotaGroup.spacing = 5

        let stack = NSStackView(views: [ctxGroup, sep1, speedField, sep2, quotaGroup])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        fx.addSubview(stack)

        NSLayoutConstraint.activate([
            ctxRing.widthAnchor.constraint(equalToConstant: 15),
            ctxRing.heightAnchor.constraint(equalToConstant: 15),
            quotaRing.widthAnchor.constraint(equalToConstant: 14),
            quotaRing.heightAnchor.constraint(equalToConstant: 14),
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
        v.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.4).cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
        v.widthAnchor.constraint(equalToConstant: 1).isActive = true
        v.heightAnchor.constraint(equalToConstant: 12).isActive = true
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
                let fitting = panel.contentView?.fittingSize ?? NSSize(width: 256, height: 28)
                let panelW = max(210, fitting.width)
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
            ctxField.stringValue = "Err"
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
            ctxRing.fraction = 0
            ctxField.stringValue = "--%"
            speedField.stringValue = "-- tok/s"
            return
        }

        let pctVal = d.contextPct ?? 0
        ctxRing.fraction = CGFloat(pctVal / 100.0)
        if pctVal >= 85 {
            ctxRing.ringColor = .systemRed
            ctxField.textColor = .systemRed
        } else if pctVal >= 70 {
            ctxRing.ringColor = .systemOrange
            ctxField.textColor = .systemOrange
        } else {
            ctxRing.ringColor = .labelColor
            ctxField.textColor = .labelColor
        }
        ctxField.stringValue = fmtPct(d.contextPct, decimals: 1)

        if let tps = d.tps {
            speedField.stringValue = String(format: "%.1f tok/s", tps)
            speedField.textColor = NSColor(calibratedRed: 0.16, green: 0.65, blue: 0.34, alpha: 1.0)
        } else {
            speedField.stringValue = "-- tok/s"
            speedField.textColor = .secondaryLabelColor
        }

        let q5 = d.quota5hPct
        quotaRing.fraction = CGFloat((q5 ?? 0) / 100.0)
        if q5 == nil {
            quotaRing.ringColor = .tertiaryLabelColor
        } else if (q5 ?? 0) <= 15 {
            quotaRing.ringColor = .systemRed
        } else if (q5 ?? 0) <= 35 {
            quotaRing.ringColor = .systemOrange
        } else {
            quotaRing.ringColor = NSColor(calibratedRed: 0.24, green: 0.65, blue: 0.30, alpha: 1.0)
        }
        quotaField.stringValue = "5H \(fmtPct(q5, decimals: 0))"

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
