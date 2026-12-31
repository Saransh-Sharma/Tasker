import AppKit

// AppKit lives in the macOS plug-in. Only property-list values cross the
// Catalyst boundary. The main app owns all task, focus and routing decisions.
@MainActor
@objc(LifeBoardMenuBarController)
final class LifeBoardMenuBarController: NSObject, NSPopoverDelegate {
    private weak var host: NSObject?
    private var item: NSStatusItem?
    private let popover = NSPopover()
    private let panel = TodayPanel()
    private var naturalClose: NSObjectProtocol?

    @objc(installWithHost:) func install(with host: NSObject) {
        guard item == nil else { return }
        self.host = host
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item = status
        status.autosaveName = "LifeBoard.Today"
        if let button = status.button {
            button.image = NSImage(systemSymbolName: "checkmark.rectangle.stack", accessibilityDescription: "LifeBoard")
            button.image?.isTemplate = true
            button.setAccessibilityLabel("LifeBoard")
            button.toolTip = "LifeBoard — Today"
            button.target = self
            button.action = #selector(toggle(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        panel.send = { [weak self] command in self?.route(command) }
        panel.options = { [weak self] sender in self?.openOptions(at: sender) }
        panel.close = { [weak self] in self?.popover.performClose(nil) }
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = panel
        naturalClose = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.popover.performClose(nil) }
        }
    }

    @objc func removeMenu() {
        if let naturalClose { NSWorkspace.shared.notificationCenter.removeObserver(naturalClose) }
        naturalClose = nil
        popover.close()
        if let item { NSStatusBar.system.removeStatusItem(item) }
        item = nil
        host = nil
    }

    @objc private func toggle(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            popover.performClose(nil)
            openOptions(at: sender)
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            showMenu()
        }
    }

    @objc func showMenu() {
        guard let button = item?.button else { return }
        route("refresh")
        readSnapshot()
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        panel.focusCapture()
    }

    @objc func refreshMenu() {
        if popover.isShown { readSnapshot() }
    }

    private func readSnapshot() {
        guard let snapshot = host?.perform(NSSelectorFromString("menuSnapshot"))?.takeUnretainedValue() as? NSDictionary else { return }
        panel.update(snapshot)
        popover.contentSize = panel.preferredContentSize
    }

    private func route(_ action: String) {
        if action != "refresh", !action.hasPrefix("add:") {
            popover.performClose(nil)
            if action != "hide" { NSApplication.shared.activate() }
        }
        _ = host?.perform(NSSelectorFromString("menuAction:"), with: action)
    }

    private func openOptions(at sender: NSView) {
        let menu = NSMenu()
        for (label, command) in [("Open LifeBoard", "home"), ("New task…", "capture"), ("", ""), ("Hide from menu bar", "hide")] {
            if command.isEmpty { menu.addItem(.separator()); continue }
            let entry = menu.addItem(withTitle: label, action: #selector(option(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = command
            if command == "hide" { entry.toolTip = "Restore in Settings → Look & feel" }
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.isFlipped ? sender.bounds.maxY : 0), in: sender)
    }

    @objc private func option(_ sender: NSMenuItem) {
        if let action = sender.representedObject as? String { route(action) }
    }
}

@MainActor
private final class TaskLine: NSStackView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard super.hitTest(point) != nil else { return nil }
        return arrangedSubviews.first
    }
}

@MainActor
private final class TodayPanel: NSViewController, NSTextFieldDelegate {
    var send: ((String) -> Void)?
    var options: ((NSView) -> Void)?
    var close: (() -> Void)?
    private let input = NSTextField()
    private let stack = NSStackView()
    private let list = NSStackView()
    private let receipt = NSTextField(labelWithString: "")
    private let day = NSTextField(labelWithString: "")
    private let section = NSTextField(labelWithString: "")
    private let focus = NSButton()
    private let add = NSButton()
    private let capture = NSStackView()
    private let divider = NSBox()
    private let nav = NSStackView()
    private let moreButton = NSButton()
    private var saving = false
    private var sent: String?
    private var previousReceipt = 0
    private var lastTasks = [[String: String]]()
    private var previousMessage: String?
    private var fade: Task<Void, Never>?
    private var locked = false
    private let width: CGFloat = 342
    private let accent = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.54, green: 0.86, blue: 0.76, alpha: 1)
            : NSColor(srgbRed: 0.07, green: 0.34, blue: 0.30, alpha: 1)
    }

    override func loadView() {
        let material = NSVisualEffectView()
        material.material = .popover
        material.state = .active
        view = material
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 15),
            stack.widthAnchor.constraint(equalToConstant: width - 32)
        ])
        let title = NSButton(title: "LifeBoard", target: self, action: #selector(open(_:)))
        title.identifier = .init("home")
        title.toolTip = "Open Home"
        title.isBordered = false
        title.font = .systemFont(ofSize: 18, weight: .semibold)
        day.font = .systemFont(ofSize: 12, weight: .medium)
        day.textColor = .secondaryLabelColor
        configure(moreButton, "", "ellipsis.circle", "Menu options", "options")
        let header = NSStackView(views: [title, NSView(), day, moreButton])
        header.alignment = .centerY
        append(header)

        capture.orientation = .horizontal
        capture.alignment = .centerY
        capture.spacing = 7
        input.placeholderString = "Add a task"
        input.setAccessibilityLabel("Add a task")
        input.identifier = .init("quick-entry")
        input.font = .systemFont(ofSize: 14)
        input.bezelStyle = .roundedBezel
        input.controlSize = .large
        input.lineBreakMode = .byTruncatingTail
        input.usesSingleLineMode = true
        input.cell?.isScrollable = true
        input.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        input.setContentHuggingPriority(.defaultLow, for: .horizontal)
        input.delegate = self
        input.target = self
        input.action = #selector(submit)
        configure(add, "", "arrow.up.circle.fill", "Save task", "add")
        add.image = add.image?.withSymbolConfiguration(.init(pointSize: 23, weight: .medium))
        add.isEnabled = false
        capture.addArrangedSubview(input)
        capture.addArrangedSubview(add)
        append(capture)
        receipt.font = .systemFont(ofSize: 12)
        receipt.maximumNumberOfLines = 2
        receipt.lineBreakMode = .byWordWrapping
        append(receipt)
        receipt.isHidden = true
        section.font = .systemFont(ofSize: 12, weight: .semibold)
        section.textColor = .secondaryLabelColor
        append(section)
        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 2
        append(list)
        configure(focus, "Focus", "scope", "Focus", "focus")
        focus.isBordered = true
        focus.bezelStyle = .rounded
        focus.controlSize = .large
        focus.font = .systemFont(ofSize: 13, weight: .semibold)
        focus.heightAnchor.constraint(equalToConstant: 34).isActive = true
        append(focus)
        divider.boxType = .separator
        append(divider)
        nav.distribution = .fillEqually
        nav.spacing = 6
        for (name, symbol) in [("Plan", "calendar"), ("Track", "chart.bar.fill"), ("Journal", "book.closed")] {
            let button = NSButton()
            configure(button, name, symbol, name, name.lowercased())
            nav.addArrangedSubview(button)
        }
        append(nav)
        view.setAccessibilityLabel("LifeBoard Today")
    }

    private func append(_ child: NSView) {
        stack.addArrangedSubview(child)
        child.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private func configure(_ button: NSButton, _ text: String, _ symbol: String, _ label: String, _ command: String) {
        button.title = text
        button.identifier = .init(command)
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.bezelStyle = .accessoryBarAction
        button.isBordered = false
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        button.imagePosition = text.isEmpty ? .imageOnly : .imageLeading
        button.imageScaling = .scaleProportionallyDown
        button.contentTintColor = accent
        button.target = self
        button.action = #selector(open(_:))
        button.font = .systemFont(ofSize: 13, weight: .medium)
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 26).isActive = true
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 26).isActive = true
    }

    private func sizeToFit() {
        let desired = NSSize(width: width, height: ceil(stack.fittingSize.height) + 29)
        if preferredContentSize != desired { preferredContentSize = desired }
    }

    func update(_ snapshot: NSDictionary) {
        _ = view
        day.stringValue = Date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        let count = snapshot["count"] as? Int ?? 0
        let loading = snapshot["loading"] as? Bool == true
        locked = snapshot["locked"] as? Bool == true
        saving = snapshot["saving"] as? Bool == true
        let stamp = snapshot["receipt"] as? Int ?? 0
        let success = snapshot["saved"] as? String ?? ""
        let error = snapshot["error"] as? String ?? ""
        if stamp != previousReceipt, sent != nil, !success.isEmpty {
            previousMessage = nil
            if sent == input.stringValue { input.stringValue = "" }
            sent = nil
        }
        previousReceipt = stamp
        if locked { input.stringValue = ""; sent = nil }
        capture.isHidden = locked
        divider.isHidden = locked
        nav.isHidden = locked
        input.isEnabled = !saving && !locked
        add.isEnabled = input.isEnabled && !trimmed.isEmpty
        let message = locked ? "" : saving ? "Saving…" : !error.isEmpty ? error : success
        receipt.textColor = error.isEmpty ? accent : .systemRed
        if previousMessage != message {
            receipt.stringValue = message
            receipt.isHidden = message.isEmpty
            previousMessage = message
            fade?.cancel()
            if !success.isEmpty && error.isEmpty && !saving {
                fade = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(3))
                    guard !Task.isCancelled, let self else { return }
                    self.receipt.isHidden = true
                    self.sizeToFit()
                }
            }
            if !message.isEmpty && !saving, let window = view.window {
                NSAccessibility.post(element: window, notification: .announcementRequested,
                                     userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
                focusCapture()
            }
        }
        let focusLabel = snapshot["focus"] as? String ?? ""
        focus.title = locked ? "Open LifeBoard" : focusLabel.isEmpty ? "Start focus" : focusLabel
        focus.setAccessibilityLabel(focus.title)
        focus.cell?.lineBreakMode = .byTruncatingTail
        focus.toolTip = focus.title
        section.stringValue = locked ? "Open LifeBoard to see your day." :
            loading && count == 0 ? "Loading today…" : count == 0 ? "Nothing left for today" : "Today · \(count) open"
        if !error.isEmpty && count == 0 && !locked { section.stringValue = "Today" }
        let tasks = locked ? [] : Array(((snapshot["tasks"] as? [[String: String]]) ?? []).prefix(5))
        list.isHidden = tasks.isEmpty
        if tasks != lastTasks {
            lastTasks = tasks
            list.arrangedSubviews.forEach { $0.removeFromSuperview() }
            for task in tasks {
                guard let id = task["id"], let name = task["title"] else { continue }
                let time = task["time"] ?? ""
                let row = NSButton()
                configure(row, name, "chevron.forward", time.isEmpty ? name : "\(name), \(time)", "task:" + id)
                row.imagePosition = .noImage
                row.image = nil
                row.contentTintColor = .labelColor
                row.font = .systemFont(ofSize: 13)
                row.alignment = .left
                row.cell?.lineBreakMode = .byTruncatingTail
                row.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                let detail = NSTextField(labelWithString: time)
                detail.textColor = .secondaryLabelColor
                detail.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
                detail.setContentHuggingPriority(.required, for: .horizontal)
                detail.setContentCompressionResistancePriority(.required, for: .horizontal)
                let chevron = NSImageView(image: NSImage(systemSymbolName: "chevron.forward", accessibilityDescription: nil) ?? NSImage())
                chevron.contentTintColor = .tertiaryLabelColor
                chevron.symbolConfiguration = .init(pointSize: 10, weight: .semibold)
                let line = TaskLine(views: [row, NSView(), detail, chevron])
                line.distribution = .fill
                line.spacing = 6
                line.alignment = .centerY
                row.setContentHuggingPriority(.defaultHigh, for: .horizontal)
                list.addArrangedSubview(line)
                line.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
            }
        }
        sizeToFit()
    }

    func focusCapture() {
        if input.isEnabled && !locked { view.window?.makeFirstResponder(input) }
    }

    private var trimmed: String { input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }

    func controlTextDidChange(_ obj: Notification) {
        add.isEnabled = !trimmed.isEmpty && !saving && !locked
        if !receipt.isHidden { receipt.isHidden = true; sizeToFit() }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(cancelOperation(_:)) else { return false }
        close?()
        return true
    }

    @objc private func submit() {
        guard !locked, !saving, !trimmed.isEmpty else { return }
        sent = input.stringValue
        send?("add:" + trimmed)
    }

    @objc private func open(_ sender: NSButton) {
        guard let action = sender.identifier?.rawValue else { return }
        switch action {
        case "add": submit()
        case "options": options?(sender)
        case "focus" where locked: send?("home")
        default: send?(action)
        }
    }
}
