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

func ringColorForRemaining(_ pct: Double?) -> NSColor {
    guard let val = pct else { return .tertiaryLabelColor }
    if val <= 15 { return .systemRed }
    if val <= 35 { return .systemOrange }
    return NSColor(calibratedRed: 0.24, green: 0.65, blue: 0.30, alpha: 1.0)
}

// MARK: - Custom Drawing Controls

final class RingProgressView: NSView {
    var fraction: CGFloat = 0 { didSet { needsDisplay = true } }
    var ringColor: NSColor = .labelColor { didSet { needsDisplay = true } }
    var trackColor: NSColor = NSColor.labelColor.withAlphaComponent(0.14) { didSet { needsDisplay = true } }
    var lineWidth: CGFloat = 2.1 { didSet { needsDisplay = true } }

    override var intrinsicContentSize: NSSize { NSSize(width: 15, height: 15) }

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
        super.init(frame: NSRect(x: 0, y: 0, width: 7, height: 7))
    }

    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize { NSSize(width: 7, height: 7) }

    override func draw(_ dirtyRect: NSRect) {
        let inset = bounds.insetBy(dx: 0.75, dy: 0.75)
        let path = NSBezierPath(ovalIn: inset)
        if let fill = fillColor {
            fill.setFill()
            path.fill()
        }
        if let stroke = strokeColor {
            path.lineWidth = 1.15
            stroke.setStroke()
            path.stroke()
        }
    }
}

// MARK: - Draggable Floating Indicator Panel

final class FloatingIndicatorPanel: NSPanel {
    var onDragFinished: ((NSPoint) -> Void)?
    var onDoubleClick: (() -> Void)?
    private var dragStartScreen: NSPoint = .zero
    private var dragStartOrigin: NSPoint = .zero
    private var didDrag = false
    private(set) var isDragging = false

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    private func isInsideButton(_ view: NSView?) -> Bool {
        var cur = view
        while let v = cur {
            if v is NSButton { return true }
            if v === contentView { break }
            cur = v.superview
        }
        return false
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            if let hit = contentView?.hitTest(event.locationInWindow), isInsideButton(hit) {
                super.sendEvent(event)
                return
            }
            dragStartScreen = NSEvent.mouseLocation
            dragStartOrigin = frame.origin
            didDrag = false
            isDragging = true
        case .leftMouseDragged:
            if isDragging {
                let cur = NSEvent.mouseLocation
                let dx = cur.x - dragStartScreen.x
                let dy = cur.y - dragStartScreen.y
                if hypot(dx, dy) > 2 {
                    didDrag = true
                    setFrameOrigin(NSPoint(x: dragStartOrigin.x + dx, y: dragStartOrigin.y + dy))
                }
                return
            }
            super.sendEvent(event)
        case .leftMouseUp:
            if isDragging {
                isDragging = false
                if didDrag {
                    onDragFinished?(frame.origin)
                } else if event.clickCount == 2 {
                    onDoubleClick?()
                }
                didDrag = false
                return
            }
            super.sendEvent(event)
        default:
            super.sendEvent(event)
        }
    }
}

// MARK: - App Delegate

final class HudAppDelegate: NSObject, NSApplicationDelegate {
    private var panel: FloatingIndicatorPanel!
    private var fxView: NSVisualEffectView!
    private var statusItem: NSStatusItem!

    // Expanded Card View (Antigravity Indicator Style, always visible by default)
    private let cardContainer = NSView()
    private let ctxPctLabel = NSTextField(labelWithString: "--% used")
    private let speedInlineLabel = NSTextField(labelWithString: "-- tok/s")
    private let ctxRatioLabel = NSTextField(labelWithString: "-- / --")
    private let segBar = SegmentedContextBar()
    private let instrValLabel = NSTextField(labelWithString: "--")
    private let convValLabel = NSTextField(labelWithString: "--")
    private let freeValLabel = NSTextField(labelWithString: "--")
    private let usageStack = NSStackView()
    private let sessSummaryLabel = NSTextField(labelWithString: "Sess -- · Today --")
    private let followToggleBtn = NSButton(title: "跟随", target: nil, action: nil)

    // Compact Pill View (when collapsed via '-' or double-click, still shows Gemini + Claude/GPT)
    private let pillContainer = NSView()
    private let pillCtxRing = RingProgressView()
    private let pillCtxLabel = NSTextField(labelWithString: "--%")
    private let pillSpeedLabel = NSTextField(labelWithString: "-- tok/s")
    private let pillGemLabel = NSTextField(labelWithString: "Gem --/--")
    private let pill3pLabel = NSTextField(labelWithString: "Claude/GPT --/--")

    private var bridgeProc: Process?
    private var bridgeStdin: Pipe?
    private var stdoutBuffer = Data()
    private var latestPayload: HudPayload?

    private var followAntigravity = true
    private var isExpanded = true
    private var manualHidden = false
    private var lastDockedWindowFrame: NSRect?

    private let defaults = UserDefaults.standard
    private let kOffsetX = "hud_offset_x"
    private let kOffsetY = "hud_offset_y"
    private let kFollow = "hud_follow_antigravity"
    private let kExpanded = "hud_expanded_card"

    private var offsetX: CGFloat = 16
    private var offsetY: CGFloat = 12

    func applicationDidFinishLaunching(_ notification: Notification) {
        if defaults.object(forKey: kOffsetX) != nil {
            offsetX = CGFloat(defaults.double(forKey: kOffsetX))
            offsetY = CGFloat(defaults.double(forKey: kOffsetY))
        }
        if defaults.object(forKey: kFollow) != nil {
            followAntigravity = defaults.bool(forKey: kFollow)
        }
        if defaults.object(forKey: kExpanded) != nil {
            isExpanded = defaults.bool(forKey: kExpanded)
        }

        setupFloatingPanel()
        setupStatusBar()
        startBridgeWorker()

        Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            self?.syncWindowPositionAndVisibility()
        }
        syncWindowPositionAndVisibility()
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopBridgeWorker()
    }

    private func makeDivider() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.32).cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
        v.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return v
    }

    private func makeVertSep() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.4).cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
        v.widthAnchor.constraint(equalToConstant: 1).isActive = true
        v.heightAnchor.constraint(equalToConstant: 11).isActive = true
        return v
    }

    private func makeMiniButton(_ title: String, action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .rounded
        b.controlSize = .mini
        b.font = .systemFont(ofSize: 10.5)
        return b
    }

    private func makeLegendRow(dot: NSView, title: String, valueLabel: NSTextField) -> NSStackView {
        let t = NSTextField(labelWithString: title)
        t.font = .systemFont(ofSize: 11.5, weight: .regular)
        t.textColor = .labelColor

        valueLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        valueLabel.textColor = .labelColor
        valueLabel.alignment = .right
        valueLabel.setContentHuggingPriority(.required, for: .horizontal)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let row = NSStackView(views: [dot, t, spacer, valueLabel])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 7
        return row
    }

    private func buildQuotaLine(label: String, reset: String, pct: Double?) -> NSStackView {
        let leftStack = NSStackView()
        leftStack.orientation = .vertical
        leftStack.alignment = .leading
        leftStack.spacing = 0

        let mainLbl = NSTextField(labelWithString: label)
        mainLbl.font = .systemFont(ofSize: 12, weight: .regular)
        mainLbl.textColor = .secondaryLabelColor
        leftStack.addArrangedSubview(mainLbl)

        if !reset.isEmpty {
            let subLbl = NSTextField(labelWithString: "Resets in \(reset)")
            subLbl.font = .systemFont(ofSize: 10.5, weight: .regular)
            subLbl.textColor = .tertiaryLabelColor
            leftStack.addArrangedSubview(subLbl)
        }

        let pctLbl = NSTextField(labelWithString: pct != nil ? "\(Int(pct!.rounded()))% left" : "--% left")
        pctLbl.font = .monospacedDigitSystemFont(ofSize: 12, weight: (pct != nil && pct! <= 15) ? .semibold : .regular)
        if let v = pct, v <= 15 {
            pctLbl.textColor = .systemRed
        } else if let v = pct, v <= 35 {
            pctLbl.textColor = .systemOrange
        } else {
            pctLbl.textColor = .secondaryLabelColor
        }
        pctLbl.alignment = .right

        let ring = RingProgressView()
        ring.translatesAutoresizingMaskIntoConstraints = false
        ring.widthAnchor.constraint(equalToConstant: 14).isActive = true
        ring.heightAnchor.constraint(equalToConstant: 14).isActive = true
        ring.lineWidth = 2.0
        ring.fraction = CGFloat((pct ?? 0) / 100.0)
        ring.ringColor = ringColorForRemaining(pct)
        if let v = pct, v <= 0 {
            ring.trackColor = NSColor.systemRed.withAlphaComponent(0.35)
        }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let row = NSStackView(views: [leftStack, spacer, pctLbl, ring])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 7
        return row
    }

    private func setupFloatingPanel() {
        panel = FloatingIndicatorPanel(
            contentRect: NSRect(x: 200, y: 120, width: 318, height: 320),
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

        fxView = NSVisualEffectView(frame: panel.contentView!.bounds)
        fxView.autoresizingMask = [.width, .height]
        fxView.material = .popover
        fxView.blendingMode = .behindWindow
        fxView.state = .active
        fxView.wantsLayer = true
        fxView.layer?.cornerRadius = 14
        fxView.layer?.masksToBounds = true
        fxView.layer?.borderWidth = 0.75
        fxView.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        panel.contentView = fxView

        setupCardContainer()
        setupPillContainer()

        applyExpandCollapseMode(reposition: false)

        panel.onDoubleClick = { [weak self] in self?.toggleExpandCollapse() }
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

    private func setupCardContainer() {
        cardContainer.translatesAutoresizingMaskIntoConstraints = false

        let ctxTitle = NSTextField(labelWithString: "Context Window")
        ctxTitle.font = .systemFont(ofSize: 11.5, weight: .medium)
        ctxTitle.textColor = .secondaryLabelColor

        speedInlineLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        speedInlineLabel.textColor = NSColor(calibratedRed: 0.16, green: 0.65, blue: 0.34, alpha: 1.0)
        speedInlineLabel.alignment = .right

        let collapseBtn = makeMiniButton("−", action: #selector(toggleExpandCollapse))
        collapseBtn.toolTip = "收起为单行胶囊"

        let hdrSpacer = NSView()
        hdrSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let ctxHeaderRow = NSStackView(views: [ctxTitle, hdrSpacer, speedInlineLabel, collapseBtn])
        ctxHeaderRow.orientation = .horizontal
        ctxHeaderRow.alignment = .centerY
        ctxHeaderRow.spacing = 6

        ctxPctLabel.font = .systemFont(ofSize: 12.5, weight: .semibold)
        ctxRatioLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        ctxRatioLabel.textColor = .secondaryLabelColor
        ctxRatioLabel.alignment = .right

        let ctxMidSpacer = NSView()
        ctxMidSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let ctxMidRow = NSStackView(views: [ctxPctLabel, ctxMidSpacer, ctxRatioLabel])
        ctxMidRow.orientation = .horizontal
        ctxMidRow.alignment = .firstBaseline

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

        let usageHeader = NSTextField(labelWithString: "Usage")
        usageHeader.font = .systemFont(ofSize: 11.5, weight: .medium)
        usageHeader.textColor = .secondaryLabelColor

        usageStack.orientation = .vertical
        usageStack.alignment = .leading
        usageStack.spacing = 6

        sessSummaryLabel.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        sessSummaryLabel.textColor = .secondaryLabelColor
        sessSummaryLabel.lineBreakMode = .byTruncatingTail

        followToggleBtn.bezelStyle = .rounded
        followToggleBtn.controlSize = .mini
        followToggleBtn.font = .systemFont(ofSize: 10.5)
        followToggleBtn.target = self
        followToggleBtn.action = #selector(toggleFollowMode)
        followToggleBtn.title = followAntigravity ? "跟随" : "置顶"

        let refreshBtn = makeMiniButton("↻", action: #selector(forceRefresh))
        refreshBtn.toolTip = "立即刷新"

        let footSpacer = NSView()
        footSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let footerRow = NSStackView(views: [sessSummaryLabel, footSpacer, followToggleBtn, refreshBtn])
        footerRow.orientation = .horizontal
        footerRow.alignment = .centerY
        footerRow.spacing = 5

        let div1 = makeDivider()
        let div2 = makeDivider()

        let stack = NSStackView(views: [
            ctxHeaderRow,
            ctxMidRow,
            segBar,
            instrRow,
            convRow,
            freeRow,
            div1,
            usageHeader,
            usageStack,
            div2,
            footerRow
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 5
        stack.setCustomSpacing(4, after: ctxHeaderRow)
        stack.setCustomSpacing(8, after: freeRow)
        stack.setCustomSpacing(8, after: div1)
        stack.setCustomSpacing(5, after: usageHeader)
        stack.setCustomSpacing(8, after: usageStack)
        stack.setCustomSpacing(6, after: div2)
        stack.translatesAutoresizingMaskIntoConstraints = false
        cardContainer.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: cardContainer.topAnchor, constant: 11),
            stack.leadingAnchor.constraint(equalTo: cardContainer.leadingAnchor, constant: 13),
            stack.trailingAnchor.constraint(equalTo: cardContainer.trailingAnchor, constant: -13),
            stack.bottomAnchor.constraint(equalTo: cardContainer.bottomAnchor, constant: -10),
            ctxHeaderRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            ctxMidRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            segBar.widthAnchor.constraint(equalTo: stack.widthAnchor),
            instrRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            convRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            freeRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            div1.widthAnchor.constraint(equalTo: stack.widthAnchor),
            usageStack.widthAnchor.constraint(equalTo: stack.widthAnchor),
            div2.widthAnchor.constraint(equalTo: stack.widthAnchor),
            footerRow.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    private func setupPillContainer() {
        pillContainer.translatesAutoresizingMaskIntoConstraints = false

        pillCtxRing.translatesAutoresizingMaskIntoConstraints = false
        pillCtxRing.widthAnchor.constraint(equalToConstant: 14).isActive = true
        pillCtxRing.heightAnchor.constraint(equalToConstant: 14).isActive = true

        for lbl in [pillCtxLabel, pillSpeedLabel, pillGemLabel, pill3pLabel] {
            lbl.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            lbl.lineBreakMode = .byClipping
        }
        pillGemLabel.textColor = .secondaryLabelColor
        pill3pLabel.textColor = .secondaryLabelColor

        let expandBtn = makeMiniButton("+", action: #selector(toggleExpandCollapse))
        expandBtn.toolTip = "展开完整 Indicator 卡片"

        let ctxGrp = NSStackView(views: [pillCtxRing, pillCtxLabel])
        ctxGrp.orientation = .horizontal
        ctxGrp.alignment = .centerY
        ctxGrp.spacing = 4

        let row = NSStackView(views: [
            ctxGrp,
            makeVertSep(),
            pillSpeedLabel,
            makeVertSep(),
            pillGemLabel,
            makeVertSep(),
            pill3pLabel,
            expandBtn
        ])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        pillContainer.addSubview(row)

        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: pillContainer.leadingAnchor, constant: 9),
            row.trailingAnchor.constraint(equalTo: pillContainer.trailingAnchor, constant: -7),
            row.topAnchor.constraint(equalTo: pillContainer.topAnchor, constant: 4),
            row.bottomAnchor.constraint(equalTo: pillContainer.bottomAnchor, constant: -4)
        ])
    }

    private func applyExpandCollapseMode(reposition: Bool) {
        let active = isExpanded ? cardContainer : pillContainer
        let inactive = isExpanded ? pillContainer : cardContainer
        inactive.removeFromSuperview()
        if active.superview !== fxView {
            fxView.addSubview(active)
            NSLayoutConstraint.activate([
                active.topAnchor.constraint(equalTo: fxView.topAnchor),
                active.leadingAnchor.constraint(equalTo: fxView.leadingAnchor),
                active.trailingAnchor.constraint(equalTo: fxView.trailingAnchor),
                active.bottomAnchor.constraint(equalTo: fxView.bottomAnchor)
            ])
        }
        fxView.layer?.cornerRadius = isExpanded ? 14 : 13
        if reposition {
            syncWindowPositionAndVisibility()
        }
    }

    @objc private func toggleExpandCollapse() {
        isExpanded.toggle()
        defaults.set(isExpanded, forKey: kExpanded)
        applyExpandCollapseMode(reposition: true)
    }

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "AGY"
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)

        let menu = NSMenu()
        menu.addItem(withTitle: "展开 / 收起卡片", action: #selector(toggleExpandCollapse), keyEquivalent: "")
        menu.addItem(withTitle: "显示 / 隐藏悬浮窗", action: #selector(toggleManualHide), keyEquivalent: "")
        menu.addItem(withTitle: "切换跟随 Antigravity", action: #selector(toggleFollowMode), keyEquivalent: "")
        menu.addItem(withTitle: "重置到左下角", action: #selector(resetDockPosition), keyEquivalent: "")
        menu.addItem(withTitle: "立即刷新数据", action: #selector(forceRefresh), keyEquivalent: "")
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "退出 AGY-Context HUD", action: #selector(quitApp), keyEquivalent: "q")
        statusItem.menu = menu
    }

    @objc private func toggleManualHide() {
        manualHidden.toggle()
        syncWindowPositionAndVisibility()
    }

    @objc private func toggleFollowMode() {
        followAntigravity.toggle()
        defaults.set(followAntigravity, forKey: kFollow)
        followToggleBtn.title = followAntigravity ? "跟随" : "置顶"
        syncWindowPositionAndVisibility()
    }

    @objc private func resetDockPosition() {
        offsetX = 16
        offsetY = 12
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
            if !panel.isDragging {
                var targetX = agFrame.origin.x + offsetX
                var targetY = agFrame.origin.y + offsetY

                let panelW: CGFloat
                let panelH: CGFloat
                if isExpanded {
                    cardContainer.layoutSubtreeIfNeeded()
                    let fit = cardContainer.fittingSize
                    panelW = 312
                    panelH = max(250, fit.height)
                } else {
                    pillContainer.layoutSubtreeIfNeeded()
                    let fit = pillContainer.fittingSize
                    panelW = max(320, fit.width)
                    panelH = 28
                }

                if let screen = NSScreen.screens.first(where: { $0.frame.intersects(agFrame) }) ?? NSScreen.main {
                    let vf = screen.visibleFrame
                    targetX = min(max(targetX, vf.minX + 6), vf.maxX - panelW - 6)
                    targetY = min(max(targetY, vf.minY + 6), vf.maxY - panelH - 6)
                }
                panel.setFrame(NSRect(x: targetX, y: targetY, width: panelW, height: panelH), display: true)
            }
        }

        let shouldShow = !followAntigravity || isAntigravityFront || isSelfFront
        if shouldShow && (lastDockedWindowFrame != nil || !followAntigravity) {
            if !panel.isVisible {
                panel.orderFrontRegardless()
            }
        } else {
            if panel.isVisible {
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
            ctxPctLabel.stringValue = "HUD Err"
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
        guard d.ok else { return }

        let pct = d.contextPct ?? 0
        ctxPctLabel.stringValue = "\(Int(pct.rounded()))% used"
        ctxRatioLabel.stringValue = "\(fmtTokens(d.contextUsed)) of \(fmtCap(d.contextBudget))"
        if pct >= 85 {
            ctxPctLabel.textColor = .systemRed
            pillCtxRing.ringColor = .systemRed
            pillCtxLabel.textColor = .systemRed
        } else if pct >= 70 {
            ctxPctLabel.textColor = .systemOrange
            pillCtxRing.ringColor = .systemOrange
            pillCtxLabel.textColor = .systemOrange
        } else {
            ctxPctLabel.textColor = .labelColor
            pillCtxRing.ringColor = .labelColor
            pillCtxLabel.textColor = .labelColor
        }
        pillCtxRing.fraction = CGFloat(pct / 100.0)
        pillCtxLabel.stringValue = fmtPct(d.contextPct, decimals: 0)

        let budget = max(1.0, d.contextBudget ?? 0)
        let instr = d.contextBreakdown?.instructionsAndTools ?? 0
        let conv = d.contextBreakdown?.conversation ?? (d.contextUsed ?? 0)
        let free = d.contextBreakdown?.free ?? max(0, (d.contextBudget ?? 0) - (d.contextUsed ?? 0))

        segBar.instrRatio = CGFloat(instr / budget)
        segBar.convRatio = CGFloat(conv / budget)
        instrValLabel.stringValue = fmtTokens(instr)
        convValLabel.stringValue = fmtTokens(conv)
        freeValLabel.stringValue = fmtTokens(free)

        if let tps = d.tps {
            let tStr = String(format: "%.1f tok/s", tps)
            speedInlineLabel.stringValue = tStr
            speedInlineLabel.textColor = NSColor(calibratedRed: 0.16, green: 0.65, blue: 0.34, alpha: 1.0)
            pillSpeedLabel.stringValue = tStr
            pillSpeedLabel.textColor = NSColor(calibratedRed: 0.16, green: 0.65, blue: 0.34, alpha: 1.0)
        } else {
            speedInlineLabel.stringValue = "-- tok/s"
            speedInlineLabel.textColor = .secondaryLabelColor
            pillSpeedLabel.stringValue = "-- tok/s"
            pillSpeedLabel.textColor = .secondaryLabelColor
        }

        // Always render BOTH Gemini Models AND Claude/GPT models
        usageStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let pools = d.pools ?? []
        if pools.isEmpty {
            let empty = NSTextField(labelWithString: "Waiting for quota snapshot…")
            empty.font = .systemFont(ofSize: 11.5)
            empty.textColor = .secondaryLabelColor
            usageStack.addArrangedSubview(empty)
        } else {
            for pool in pools {
                let poolTitle = NSTextField(labelWithString: pool.title)
                poolTitle.font = .systemFont(ofSize: 12, weight: .semibold)
                poolTitle.textColor = .labelColor
                usageStack.addArrangedSubview(poolTitle)

                let r7 = buildQuotaLine(label: "Weekly limit", reset: pool.w7dReset, pct: pool.w7dPct)
                usageStack.addArrangedSubview(r7)
                r7.widthAnchor.constraint(equalTo: usageStack.widthAnchor).isActive = true

                let r5 = buildQuotaLine(label: "5h limit", reset: pool.w5hReset, pct: pool.w5hPct)
                usageStack.addArrangedSubview(r5)
                r5.widthAnchor.constraint(equalTo: usageStack.widthAnchor).isActive = true
            }
        }

        let gemPool = pools.first(where: { $0.title.lowercased().contains("gemini") })
        let thirdPool = pools.first(where: { $0.title.lowercased().contains("claude") || $0.title.lowercased().contains("gpt") })
        pillGemLabel.stringValue = "Gem \(fmtPct(gemPool?.w5hPct, decimals: 0))/\(fmtPct(gemPool?.w7dPct, decimals: 0))"
        pill3pLabel.stringValue = "Claude/GPT \(fmtPct(thirdPool?.w5hPct, decimals: 0))/\(fmtPct(thirdPool?.w7dPct, decimals: 0))"

        let sessTok = fmtTokens(d.session?.totalTokens)
        let todayTok = fmtTokens(d.todayTokens)
        let cost = fmtUsd(d.session?.costUSD)
        sessSummaryLabel.stringValue = "Sess \(sessTok) (\(cost)) · Today \(todayTok)"

        if let btn = statusItem.button {
            let g5 = fmtPct(gemPool?.w5hPct, decimals: 0)
            let p5 = fmtPct(thirdPool?.w5hPct, decimals: 0)
            btn.title = "G:\(g5) C:\(p5)"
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
