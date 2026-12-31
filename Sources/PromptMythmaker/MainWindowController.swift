import AppKit
import PromptCore

final class MainWindowController: NSWindowController {
    init() {
        let content = MainView(frame: NSRect(x: 0, y: 0, width: 860, height: 620))
        let window = NSWindow(contentRect: content.frame, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "PromptCraft Studio"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 720, height: 520)
        window.contentView = content
        super.init(window: window)
        content.windowController = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}

final class MainView: NSView, NSTextViewDelegate {
    weak var windowController: MainWindowController?
    private let engine = LocalRewriteEngine()
    private var history: [PromptHistoryItem] = []
    private var currentInput = ""

    private let input = NSTextView()
    private let output = NSTextView()
    private let status = NSTextField(labelWithString: "本机模式 · 内容不会离开这台 Mac")
    private let titleLabel = NSTextField(labelWithString: "PromptCraft Studio")
    private let subtitle = NSTextField(labelWithString: "把大白话变成可执行、可验收的 AI 提示词")
    private let rewriteButton = NSButton(title: "改写提示词", target: nil, action: nil)
    private let clearButton = NSButton(title: "清空", target: nil, action: nil)
    private let copyButton = NSButton(title: "复制结果", target: nil, action: nil)
    private let restoreButton = NSButton(title: "找回原句", target: nil, action: nil)
    private let refsButton = NSButton(title: "查看方法", target: nil, action: nil)
    private let historyTable = NSTableView()
    private let historyScroll = NSScrollView()
    private let referencesView = NSStackView()
    private let outputCard = NSBox()
    private let emptyOutput = NSTextField(labelWithString: "输入一段需求，点击改写")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedRed: 0.055, green: 0.047, blue: 0.075, alpha: 1).cgColor
        buildView()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func buildView() {
        let root = NSStackView()
        root.orientation = .vertical
        root.spacing = 18
        root.edgeInsets = NSEdgeInsets(top: 28, left: 30, bottom: 24, right: 30)
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor), root.trailingAnchor.constraint(equalTo: trailingAnchor),
            root.topAnchor.constraint(equalTo: topAnchor), root.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        titleLabel.font = .systemFont(ofSize: 26, weight: .bold)
        titleLabel.textColor = .white
        subtitle.font = .systemFont(ofSize: 13)
        subtitle.textColor = NSColor.white.withAlphaComponent(0.58)
        let header = NSStackView(views: [titleLabel, subtitle])
        header.orientation = .vertical
        header.spacing = 4
        root.addArrangedSubview(header)

        let editor = makeCard(title: "原话", subtitle: "先说你真正想做什么，保留数字、限制和最后一次改口")
        configureText(input, placeholder: "例如：这个页面有点卡，帮我找找原因", fontSize: 17)
        editor.addArrangedSubview(input)
        let editorButtons = NSStackView()
        editorButtons.spacing = 8
        styleButton(clearButton, secondary: true)
        styleButton(rewriteButton, secondary: false)
        rewriteButton.keyEquivalent = "\r"
        rewriteButton.keyEquivalentModifierMask = []
        clearButton.target = self; clearButton.action = #selector(clearInput)
        rewriteButton.target = self; rewriteButton.action = #selector(rewrite)
        editorButtons.addArrangedSubview(status)
        editorButtons.addArrangedSubview(NSView())
        editorButtons.addArrangedSubview(clearButton)
        editorButtons.addArrangedSubview(rewriteButton)
        editor.addArrangedSubview(editorButtons)
        root.addArrangedSubview(editor)

        outputCard.title = ""
        outputCard.boxType = .custom
        outputCard.fillColor = NSColor(calibratedWhite: 1, alpha: 0.045)
        outputCard.borderColor = NSColor.white.withAlphaComponent(0.08)
        outputCard.cornerRadius = 14
        outputCard.contentView = NSView()
        outputCard.translatesAutoresizingMaskIntoConstraints = false
        let outputStack = NSStackView()
        outputStack.orientation = .vertical
        outputStack.spacing = 12
        outputStack.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 16, right: 18)
        outputStack.translatesAutoresizingMaskIntoConstraints = false
        let outputContainer = outputCard.contentView!
        outputContainer.addSubview(outputStack)
        NSLayoutConstraint.activate([
            outputStack.leadingAnchor.constraint(equalTo: outputContainer.leadingAnchor), outputStack.trailingAnchor.constraint(equalTo: outputContainer.trailingAnchor),
            outputStack.topAnchor.constraint(equalTo: outputContainer.topAnchor), outputStack.bottomAnchor.constraint(equalTo: outputContainer.bottomAnchor),
            outputCard.heightAnchor.constraint(greaterThanOrEqualToConstant: 230)
        ])
        let outputHeader = NSStackView()
        let outputTitle = NSTextField(labelWithString: "结果")
        outputTitle.font = .systemFont(ofSize: 16, weight: .semibold); outputTitle.textColor = .white
        outputHeader.addArrangedSubview(outputTitle); outputHeader.addArrangedSubview(NSView())
        styleButton(copyButton, secondary: true); styleButton(restoreButton, secondary: true); styleButton(refsButton, secondary: true)
        copyButton.target = self; copyButton.action = #selector(copyResult)
        restoreButton.target = self; restoreButton.action = #selector(restoreInput)
        refsButton.target = self; refsButton.action = #selector(showReferences)
        outputHeader.addArrangedSubview(restoreButton); outputHeader.addArrangedSubview(copyButton); outputHeader.addArrangedSubview(refsButton)
        outputStack.addArrangedSubview(outputHeader)
        configureText(output, placeholder: "", fontSize: 16)
        output.isEditable = false
        outputStack.addArrangedSubview(output)
        emptyOutput.textColor = NSColor.white.withAlphaComponent(0.35)
        emptyOutput.font = .systemFont(ofSize: 15)
        outputStack.addArrangedSubview(emptyOutput)
        root.addArrangedSubview(outputCard)

        let historyHeader = NSTextField(labelWithString: "最近改写")
        historyHeader.font = .systemFont(ofSize: 15, weight: .semibold); historyHeader.textColor = .white
        root.addArrangedSubview(historyHeader)
        historyTable.headerView = nil
        historyTable.delegate = self
        historyTable.dataSource = self
        historyTable.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("history")))
        historyScroll.documentView = historyTable
        historyScroll.hasVerticalScroller = true
        historyScroll.drawsBackground = false
        historyScroll.heightAnchor.constraint(equalToConstant: 94).isActive = true
        root.addArrangedSubview(historyScroll)

        outputCard.bindFrameConstraints()
        restoreButton.isEnabled = false; copyButton.isEnabled = false; refsButton.isEnabled = false
    }

    private func makeCard(title: String, subtitle: String) -> NSStackView {
        let box = NSStackView(); box.orientation = .vertical; box.spacing = 10
        box.edgeInsets = NSEdgeInsets(top: 16, left: 18, bottom: 14, right: 18)
        box.wantsLayer = true; box.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.045).cgColor; box.layer?.cornerRadius = 14
        let heading = NSTextField(labelWithString: title); heading.font = .systemFont(ofSize: 16, weight: .semibold); heading.textColor = .white
        let hint = NSTextField(labelWithString: subtitle); hint.font = .systemFont(ofSize: 12); hint.textColor = NSColor.white.withAlphaComponent(0.48)
        box.addArrangedSubview(heading); box.addArrangedSubview(hint)
        return box
    }

    private func configureText(_ view: NSTextView, placeholder: String, fontSize: CGFloat) {
        view.font = .systemFont(ofSize: fontSize); view.textColor = .white; view.backgroundColor = .clear
        view.drawsBackground = false; view.isRichText = false; view.isEditable = true; view.isSelectable = true
        view.textContainerInset = NSSize(width: 0, height: 8); view.textContainer?.lineFragmentPadding = 0
        view.delegate = self; view.string = placeholder.isEmpty ? "" : ""
        view.heightAnchor.constraint(greaterThanOrEqualToConstant: 84).isActive = true
    }

    private func styleButton(_ button: NSButton, secondary: Bool) {
        button.bezelStyle = .rounded; button.controlSize = .regular; button.font = .systemFont(ofSize: 12, weight: .medium)
        if secondary { button.contentTintColor = NSColor.white.withAlphaComponent(0.75) }
    }

    @objc private func rewrite() {
        let value = input.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        currentInput = value; rewriteButton.isEnabled = false; status.stringValue = "正在整理…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = self?.engine.rewriteSynchronously(value)
            DispatchQueue.main.async {
                guard let self, let result else { return }
                self.rewriteButton.isEnabled = true; self.status.stringValue = "本机模式 · 内容不会离开这台 Mac"
                self.present(result, input: value)
            }
        }
    }

    private func present(_ result: RewriteResult, input: String) {
        output.string = result.body
        emptyOutput.isHidden = true; copyButton.isEnabled = !result.body.isEmpty; restoreButton.isEnabled = true; refsButton.isEnabled = !result.references.isEmpty
        history.insert(PromptHistoryItem(input: input, result: result), at: 0)
        if history.count > 20 { history.removeLast() }
        historyTable.reloadData()
    }

    @objc private func clearInput() { input.string = ""; output.string = ""; emptyOutput.isHidden = false; currentInput = ""; restoreButton.isEnabled = false; copyButton.isEnabled = false; refsButton.isEnabled = false }
    @objc private func restoreInput() { input.string = currentInput; input.window?.makeFirstResponder(input) }
    @objc private func copyResult() { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(output.string, forType: .string); status.stringValue = "已复制结果" }
    @objc private func showReferences() {
        guard let item = history.first else { return }
        let alert = NSAlert(); alert.messageText = "本次使用的方法"
        alert.informativeText = item.result.references.map { "\($0.title) · \($0.principle)\n\($0.application)" }.joined(separator: "\n\n")
        alert.addButton(withTitle: "知道了"); alert.runModal()
    }

    func textDidChange(_ notification: Notification) { if notification.object as? NSTextView === input { rewriteButton.isEnabled = !input.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
}

extension MainView: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { history.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTextField(labelWithString: history[row].input)
        cell.textColor = NSColor.white.withAlphaComponent(0.62); cell.font = .systemFont(ofSize: 12)
        return cell
    }
}

private extension NSView {
    func bindFrameConstraints() {
        translatesAutoresizingMaskIntoConstraints = false
    }
}
