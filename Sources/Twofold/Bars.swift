import AppKit

/// The find bar over the reading view: type to find, Return for the next match,
/// Shift-Return for the previous one, Escape to close.
final class FindBar: NSView, NSSearchFieldDelegate {
    let field = NSSearchField()
    private let caseButton = NSButton(title: "Aa", target: nil, action: nil)
    private let count = NSTextField(labelWithString: "")
    private let arrows = NSSegmentedControl()
    private let done = NSButton(title: "Done", target: nil, action: nil)
    var onSearch: ((String, Bool) -> Void)?
    var onStep: ((Int) -> Void)?
    var onClose: (() -> Void)?
    var caseSensitive: Bool { caseButton.state == .on }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        field.placeholderString = "Find in page"
        field.delegate = self
        field.sendsSearchStringImmediately = true
        field.controlSize = .regular
        caseButton.setButtonType(.pushOnPushOff)
        caseButton.bezelStyle = .accessoryBarAction
        caseButton.toolTip = "Match upper and lower case"
        caseButton.target = self
        caseButton.action = #selector(changed)
        count.textColor = .secondaryLabelColor
        count.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        arrows.segmentCount = 2
        arrows.trackingMode = .momentary
        arrows.setImage(NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Previous"), forSegment: 0)
        arrows.setImage(NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Next"), forSegment: 1)
        arrows.target = self
        arrows.action = #selector(arrowClicked)
        done.bezelStyle = .push
        done.controlSize = .small
        done.target = self
        done.action = #selector(close)

        let stack = NSStackView(views: [field, caseButton, count, arrows, done])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        let line = NSBox()
        line.boxType = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: line.topAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.bottomAnchor.constraint(equalTo: bottomAnchor),
            field.widthAnchor.constraint(greaterThanOrEqualToConstant: 180)
        ])
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateLayer() { layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }

    func show(count matches: Int, index: Int) {
        if field.stringValue.isEmpty { count.stringValue = "" }
        else if matches == 0 { count.stringValue = "Not found" }
        else { count.stringValue = "\(index + 1) of \(matches)" }
    }

    @objc private func changed() { onSearch?(field.stringValue, caseSensitive) }
    @objc private func arrowClicked() { onStep?(arrows.selectedSegment == 0 ? -1 : 1) }
    @objc func close() { onClose?() }

    func controlTextDidChange(_ obj: Notification) { changed() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            let back = NSApp.currentEvent?.modifierFlags.contains(.shift) == true
            onStep?(back ? -1 : 1)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            close()
            return true
        default:
            return false
        }
    }
}

/// The strip along the bottom: word count, reading time, where links go, zoom.
final class StatusBar: NSView {
    private let left = NSTextField(labelWithString: "")
    private let middle = NSTextField(labelWithString: "")
    private let right = NSTextField(labelWithString: "")
    private var messageTimer: Timer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        for label in [left, middle, right] {
            label.font = .systemFont(ofSize: 11)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingMiddle
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        middle.alignment = .center
        right.alignment = .right
        let line = NSBox()
        line.boxType = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 24),
            line.topAnchor.constraint(equalTo: topAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            left.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            left.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 1),
            right.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            right.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 1),
            middle.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 1),
            middle.leadingAnchor.constraint(greaterThanOrEqualTo: left.trailingAnchor, constant: 16),
            middle.trailingAnchor.constraint(lessThanOrEqualTo: right.leadingAnchor, constant: -16),
            middle.centerXAnchor.constraint(equalTo: centerXAnchor).withPriority(.defaultLow)
        ])
        left.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        middle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
    required init?(coder: NSCoder) { fatalError() }

    func setInfo(_ text: String) { left.stringValue = text }
    func setZoom(_ text: String) { right.stringValue = text }

    /// A link's address while the pointer is on it.
    func setHover(_ text: String) {
        messageTimer?.invalidate()
        middle.stringValue = text
    }

    /// A short note that fades after a few seconds ("Updated from disk").
    func flash(_ text: String) {
        messageTimer?.invalidate()
        middle.stringValue = text
        messageTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in self?.middle.stringValue = "" }
    }
}

/// A notice across the top of the window, with up to two buttons.
final class Banner: NSView {
    private let label = NSTextField(wrappingLabelWithString: "")
    private let first = NSButton(title: "", target: nil, action: nil)
    private let second = NSButton(title: "", target: nil, action: nil)
    private var actions: [() -> Void] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        label.font = .systemFont(ofSize: 12)
        for (i, b) in [first, second].enumerated() {
            b.bezelStyle = .push
            b.controlSize = .small
            b.tag = i
            b.target = self
            b.action = #selector(clicked(_:))
        }
        let stack = NSStackView(views: [label, first, second])
        stack.orientation = .horizontal
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.systemYellow.withAlphaComponent(0.16).cgColor
    }

    func show(_ message: String, _ buttons: [(String, () -> Void)]) {
        label.stringValue = message
        actions = buttons.map(\.1)
        first.title = buttons.first?.0 ?? ""
        first.isHidden = buttons.isEmpty
        second.title = buttons.count > 1 ? buttons[1].0 : ""
        second.isHidden = buttons.count < 2
        isHidden = false
    }

    @objc private func clicked(_ sender: NSButton) {
        isHidden = true
        if sender.tag < actions.count { actions[sender.tag]() }
    }
}

extension NSLayoutConstraint {
    func withPriority(_ p: NSLayoutConstraint.Priority) -> NSLayoutConstraint { priority = p; return self }
}
