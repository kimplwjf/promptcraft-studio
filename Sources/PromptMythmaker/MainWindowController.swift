import AppKit
import PromptCore
import UniformTypeIdentifiers

final class MainWindowController: NSWindowController {
    init() {
        let content = MainView(frame: NSRect(x: 0, y: 0, width: 860, height: 620))
        let window = NSWindow(contentRect: content.frame, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "PromptCraft Studio"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.setFrameAutosaveName("PromptCraftStudioMainWindow")
        window.minSize = NSSize(width: 720, height: 520)
        window.contentView = content
        super.init(window: window)
        content.windowController = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func focusInput() {
        guard let mainView = window?.contentView as? MainView else { return }
        window?.makeFirstResponder(mainView.inputView)
    }
}

final class MainView: NSView, NSTextViewDelegate {
    weak var windowController: MainWindowController?
    private let engine = LocalRewriteEngine()
    private var codexProvider = CodexAgentProvider(configuration: .init(
        executableURL: URL(fileURLWithPath: AgentConfiguration.defaultCodexPath)
    ))
    private var standardProvider = ProcessAgentProvider(configuration: .init(
        executableURL: URL(fileURLWithPath: AgentConfiguration.defaultStandardPath)
    ))
    private var agentConfiguration = AgentConfiguration()
    private let agentConfigurationStore = AgentConfigurationStore()
    private let speechCapture = SpeechCapture()
    private var onlineMode = false
    private var historyStore: PromptHistoryStore?
    private var history: [PromptHistoryItem] = []
    private var currentInput = ""
    private var currentResult: RewriteResult?
    private var rewriteTask: Task<Void, Never>?
    private var rewriteToken = UUID()
    private weak var agentPathFieldDuringSettings: NSTextField?
    private var historySaveToken = UUID()
    private var agentConfigurationWarning: String?
    private var historyStoreWarning: String?
    private let historyDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter
    }()

    private let input = NSTextView()
    private let output = NSTextView()
    private let status = NSTextField(labelWithString: "本机模式 · 内容不会离开这台 Mac")
    private let titleLabel = NSTextField(labelWithString: "PromptCraft Studio")
    private let subtitle = NSTextField(labelWithString: "把大白话变成可执行、可验收的 AI 提示词")
    private let rewriteButton = NSButton(title: "改写提示词", target: nil, action: nil)
    private let modeButton = NSButton(title: "本地", target: nil, action: nil)
    private let promptModePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let speechButton = NSButton(title: "听写", target: nil, action: nil)
    private let configButton = NSButton(title: "复制配置", target: nil, action: nil)
    private let settingsButton = NSButton(title: "设置", target: nil, action: nil)
    private let clearButton = NSButton(title: "清空", target: nil, action: nil)
    private let copyButton = NSButton(title: "复制结果", target: nil, action: nil)
    private let restoreButton = NSButton(title: "找回原句", target: nil, action: nil)
    private let refsButton = NSButton(title: "查看方法", target: nil, action: nil)
    private let historyTable = NSTableView()
    private let historySearch = NSSearchField()
    private let historyWarningLabel = NSTextField(labelWithString: "")
    private let exportHistoryButton = NSButton(title: "导出", target: nil, action: nil)
    private let importHistoryButton = NSButton(title: "导入", target: nil, action: nil)
    private let deleteHistoryButton = NSButton(title: "删除所选", target: nil, action: nil)
    private let clearHistoryButton = NSButton(title: "清空历史", target: nil, action: nil)
    private let historyScroll = NSScrollView()
    private let referencesView = NSStackView()
    private let outputCard = NSBox()
    private let emptyOutput = NSTextField(labelWithString: "输入一段需求，点击改写")
    private let saveResultButton = NSButton(title: "保存", target: nil, action: nil)

    var inputView: NSTextView { input }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedRed: 0.055, green: 0.047, blue: 0.075, alpha: 1).cgColor
        do {
            historyStore = try PromptHistoryStore()
        } catch {
            historyStoreWarning = "历史记录无法读取，已保留原文件"
        }
        do {
            let savedConfiguration = try agentConfigurationStore.load()
            agentConfiguration = savedConfiguration
            applyAgentConfiguration(savedConfiguration)
        } catch AgentConfigurationStoreError.emptyFile {
            agentConfigurationWarning = "Agent 设置文件为空，已使用默认配置"
        } catch {
            agentConfigurationWarning = "Agent 设置无法读取，已使用默认配置"
        }
        speechCapture.onTranscript = { [weak self] transcript in
            guard let self else { return }
            self.input.string = transcript
            self.rewriteButton.isEnabled = !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        speechCapture.onStateChange = { [weak self] state in
            guard let self else { return }
            if case .failed = state {
                self.speechButton.isEnabled = true
                self.speechButton.title = "听写"
                self.status.stringValue = "语音输入不可用"
            }
        }
        buildView()
        if let agentConfigurationWarning {
            status.stringValue = agentConfigurationWarning
        } else if let historyStoreWarning {
            status.stringValue = historyStoreWarning
        }
        loadPersistedHistory()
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
        input.setAccessibilityLabel("原话输入")
        input.setAccessibilityHelp("输入想要改写的需求，保留数字、限制和最后一次明确纠正")
        editor.addArrangedSubview(input)
        let editorButtons = NSStackView()
        editorButtons.spacing = 8
        styleButton(clearButton, secondary: true)
        styleButton(modeButton, secondary: true)
        styleButton(speechButton, secondary: true)
        styleButton(configButton, secondary: true)
        styleButton(settingsButton, secondary: true)
        styleButton(rewriteButton, secondary: false)
        promptModePopup.addItems(withTitles: RewriteMode.allCases.map(\.displayName))
        promptModePopup.selectItem(at: RewriteMode.allCases.firstIndex(of: .automatic) ?? 0)
        promptModePopup.controlSize = .small
        promptModePopup.target = self
        promptModePopup.action = #selector(promptModeChanged(_:))
        rewriteButton.keyEquivalent = "\r"
        rewriteButton.keyEquivalentModifierMask = []
        clearButton.target = self; clearButton.action = #selector(clearInput)
        modeButton.target = self; modeButton.action = #selector(toggleMode)
        speechButton.target = self; speechButton.action = #selector(toggleSpeech)
        configButton.target = self; configButton.action = #selector(copyConfigurationPrompt)
        settingsButton.target = self; settingsButton.action = #selector(showAgentSettings)
        rewriteButton.target = self; rewriteButton.action = #selector(rewrite)
        editorButtons.addArrangedSubview(status)
        editorButtons.addArrangedSubview(NSView())
        editorButtons.addArrangedSubview(promptModePopup)
        editorButtons.addArrangedSubview(modeButton)
        editorButtons.addArrangedSubview(speechButton)
        editorButtons.addArrangedSubview(configButton)
        editorButtons.addArrangedSubview(settingsButton)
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
        styleButton(saveResultButton, secondary: true); styleButton(copyButton, secondary: true); styleButton(restoreButton, secondary: true); styleButton(refsButton, secondary: true)
        saveResultButton.target = self; saveResultButton.action = #selector(saveResult)
        saveResultButton.keyEquivalent = "s"
        saveResultButton.keyEquivalentModifierMask = [.command]
        copyButton.target = self; copyButton.action = #selector(copyResult)
        copyButton.keyEquivalent = "c"
        copyButton.keyEquivalentModifierMask = [.command, .shift]
        restoreButton.target = self; restoreButton.action = #selector(restoreInput)
        refsButton.target = self; refsButton.action = #selector(showReferences)
        outputHeader.addArrangedSubview(restoreButton); outputHeader.addArrangedSubview(saveResultButton); outputHeader.addArrangedSubview(copyButton); outputHeader.addArrangedSubview(refsButton)
        outputStack.addArrangedSubview(outputHeader)
        configureText(output, placeholder: "", fontSize: 16)
        output.isEditable = false
        outputStack.addArrangedSubview(output)
        output.setAccessibilityLabel("改写结果")
        output.setAccessibilityHelp("显示可执行、可验收的提示词结果")
        emptyOutput.textColor = NSColor.white.withAlphaComponent(0.35)
        emptyOutput.font = .systemFont(ofSize: 15)
        emptyOutput.setAccessibilityLabel("尚无改写结果")
        emptyOutput.setAccessibilityHelp("输入原话并点击改写提示词后，这里会显示结果")
        outputStack.addArrangedSubview(emptyOutput)
        root.addArrangedSubview(outputCard)

        let historyTitle = NSTextField(labelWithString: "最近改写")
        historyTitle.font = .systemFont(ofSize: 15, weight: .semibold); historyTitle.textColor = .white
        historySearch.placeholderString = "搜索历史"
        historySearch.setAccessibilityLabel("搜索历史")
        historySearch.setAccessibilityHelp("按原话或改写结果筛选历史记录")
        historySearch.sendsSearchStringImmediately = true
        historySearch.target = self; historySearch.action = #selector(filterHistory)
        styleButton(exportHistoryButton, secondary: true)
        styleButton(importHistoryButton, secondary: true)
        styleButton(clearHistoryButton, secondary: true)
        exportHistoryButton.target = self; exportHistoryButton.action = #selector(exportHistory)
        exportHistoryButton.keyEquivalent = "e"
        exportHistoryButton.keyEquivalentModifierMask = [.command, .shift]
        importHistoryButton.target = self; importHistoryButton.action = #selector(importHistory)
        deleteHistoryButton.target = self; deleteHistoryButton.action = #selector(deleteSelectedHistory)
        clearHistoryButton.target = self; clearHistoryButton.action = #selector(clearHistory)
        let historyHeader = NSStackView(views: [historyTitle, NSView(), historySearch, importHistoryButton, exportHistoryButton, deleteHistoryButton, clearHistoryButton])
        historyHeader.spacing = 8
        root.addArrangedSubview(historyHeader)
        historyWarningLabel.font = .systemFont(ofSize: 11)
        historyWarningLabel.textColor = NSColor.systemOrange.withAlphaComponent(0.9)
        historyWarningLabel.lineBreakMode = .byWordWrapping
        historyWarningLabel.setAccessibilityLabel("历史记录状态")
        historyWarningLabel.setAccessibilityHelp("历史存储不可用时显示原因，修复前不会保存新的历史记录")
        if let historyStoreWarning {
            historyWarningLabel.stringValue = historyStoreWarning
            historyWarningLabel.setAccessibilityValue(historyStoreWarning)
        } else {
            historyWarningLabel.isHidden = true
            historyWarningLabel.setAccessibilityValue(nil)
        }
        root.addArrangedSubview(historyWarningLabel)
        historyTable.headerView = nil
        historyTable.delegate = self
        historyTable.dataSource = self
        historyTable.setAccessibilityLabel("最近改写历史")
        historyTable.setAccessibilityHelp("选择一条历史记录查看原话")
        historyTable.rowHeight = 42
        historyTable.intercellSpacing = NSSize(width: 0, height: 4)
        historyTable.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("history")))
        historyScroll.documentView = historyTable
        historyScroll.hasVerticalScroller = true
        historyScroll.drawsBackground = false
        historyScroll.heightAnchor.constraint(equalToConstant: 94).isActive = true
        root.addArrangedSubview(historyScroll)

        outputCard.bindFrameConstraints()
        restoreButton.isEnabled = false; saveResultButton.isEnabled = false; copyButton.isEnabled = false; refsButton.isEnabled = false; deleteHistoryButton.isEnabled = false
        configureAccessibility()
        configureKeyboardNavigation()
        if agentConfigurationWarning == nil, !activeAgentIsAvailable {
            status.stringValue = "本机模式 · 未找到 \(activeAgentName)，可在设置中配置"
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        window.defaultButtonCell = rewriteButton.cell as? NSButtonCell
        window.initialFirstResponder = input
    }

    private func configureAccessibility() {
        status.setAccessibilityLabel("当前模式和操作状态")
        modeButton.setAccessibilityLabel("切换本地和联网模式")
        modeButton.setAccessibilityHelp("本地模式不会发送内容，联网模式使用配置的 Agent")
        promptModePopup.setAccessibilityLabel("提示词目标模式")
        promptModePopup.setAccessibilityHelp("自动识别或指定工程排查、需求规划、写作润色、资料研究")
        speechButton.setAccessibilityLabel("语音听写")
        configButton.setAccessibilityLabel("复制 Agent 配置提示词")
        settingsButton.setAccessibilityLabel("打开 Agent 设置")
        clearButton.setAccessibilityLabel("清空原话和结果")
        rewriteButton.setAccessibilityLabel("改写提示词")
        copyButton.setAccessibilityLabel("复制改写结果")
        saveResultButton.setAccessibilityLabel("保存改写结果")
        restoreButton.setAccessibilityLabel("找回原句")
        refsButton.setAccessibilityLabel("查看本次使用的方法")
        exportHistoryButton.setAccessibilityLabel("导出历史 JSON")
        importHistoryButton.setAccessibilityLabel("导入历史 JSON")
        clearHistoryButton.setAccessibilityLabel("清空历史记录")
        deleteHistoryButton.setAccessibilityLabel("删除选中的历史记录")
    }

    private func configureKeyboardNavigation() {
        let focusables: [NSView] = [
            input, promptModePopup, modeButton, speechButton, configButton, settingsButton, clearButton, rewriteButton,
            restoreButton, saveResultButton, copyButton, refsButton, historySearch,
            importHistoryButton, exportHistoryButton, deleteHistoryButton, clearHistoryButton, historyTable
        ]
        for (current, next) in zip(focusables, focusables.dropFirst()) {
            current.nextKeyView = next
        }
        historyTable.nextKeyView = input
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

    func setInputText(_ text: String, rewriteImmediately: Bool = false) {
        input.string = text
        currentInput = text.trimmingCharacters(in: .whitespacesAndNewlines)
        currentResult = nil
        refsButton.isEnabled = false
        rewriteButton.isEnabled = !currentInput.isEmpty
        if rewriteImmediately, !currentInput.isEmpty { rewrite() }
    }

    private var activeAgentIsAvailable: Bool {
        switch agentConfiguration.kind {
        case .codex: return codexProvider.isAvailable
        case .standard: return standardProvider.isAvailable
        }
    }

    private var activeAgentName: String {
        agentConfiguration.kind == .codex ? "Codex CLI" : "标准 Agent"
    }

    private var activeAgentProvider: any AgentProvider {
        switch agentConfiguration.kind {
        case .codex: return codexProvider
        case .standard: return standardProvider
        }
    }

    private var selectedRewriteMode: RewriteMode {
        let modes = RewriteMode.allCases
        let index = promptModePopup.indexOfSelectedItem
        guard modes.indices.contains(index) else { return .automatic }
        return modes[index]
    }

    private func selectRewriteMode(_ mode: RewriteMode) {
        if let index = RewriteMode.allCases.firstIndex(of: mode) {
            promptModePopup.selectItem(at: index)
        }
    }

    @objc private func promptModeChanged(_ sender: NSPopUpButton) {
        status.stringValue = "目标模式 · \(selectedRewriteMode.displayName)"
    }

    private func applyAgentConfiguration(_ configuration: AgentConfiguration) {
        codexProvider = CodexAgentProvider(configuration: CodexAgentConfiguration(
            executableURL: URL(fileURLWithPath: configuration.path),
            additionalGuidance: configuration.additionalGuidance
        ))
        standardProvider = ProcessAgentProvider(configuration: ProcessAgentProviderConfiguration(
            executableURL: URL(fileURLWithPath: configuration.path),
            arguments: configuration.arguments,
            structuredOutput: false,
            additionalGuidance: configuration.additionalGuidance
        ))
    }

    @objc private func toggleMode() {
        guard activeAgentIsAvailable else {
            let alert = NSAlert()
            alert.messageText = "未找到 Agent CLI"
            alert.informativeText = "请先在设置中配置可执行的 Agent CLI。当前仍使用本地改写。"
            alert.addButton(withTitle: "知道了")
            alert.runModal()
            return
        }
        onlineMode.toggle()
        modeButton.title = onlineMode ? "联网" : "本地"
        status.stringValue = onlineMode ? "联网模式 · \(activeAgentName) · 失败时回退本地" : "本机模式 · 内容不会离开这台 Mac"
    }

    @objc private func toggleSpeech() {
        if speechCapture.state == .recording {
            speechCapture.stop()
            speechButton.title = "听写"
            status.stringValue = "本机模式 · 内容不会离开这台 Mac"
            return
        }
        speechButton.isEnabled = false
        status.stringValue = "正在请求麦克风和语音权限…"
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.speechCapture.start()
                self.speechButton.isEnabled = true
                self.speechButton.title = "停止听写"
                self.status.stringValue = "正在听写 · 再点一次停止"
            } catch {
                self.speechButton.isEnabled = true
                self.speechButton.title = "听写"
                self.status.stringValue = "语音输入不可用"
                let alert = NSAlert()
                alert.messageText = "无法开始听写"
                alert.informativeText = "请检查系统设置中的麦克风和语音识别权限。"
                alert.addButton(withTitle: "知道了")
                alert.runModal()
            }
        }
    }

    @objc private func copyConfigurationPrompt() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(AgentConfigurationPrompt.text, forType: .string)
        status.stringValue = "已复制联网配置提示词"
    }

    @objc private func showAgentSettings() {
        let pathField = NSTextField(string: agentConfiguration.path)
        pathField.placeholderString = "Agent CLI 绝对路径"
        agentPathFieldDuringSettings = pathField
        let choosePathButton = NSButton(title: "选择…", target: self, action: #selector(chooseAgentPath))
        styleButton(choosePathButton, secondary: true)
        pathField.setAccessibilityLabel("Agent CLI 路径")
        choosePathButton.setAccessibilityLabel("选择 Agent CLI 文件")
        let pathRow = NSStackView(views: [pathField, choosePathButton])
        pathRow.spacing = 8
        let kindPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        kindPopup.addItems(withTitles: ["Codex CLI", "标准 stdin/stdout CLI"])
        kindPopup.selectItem(at: agentConfiguration.kind == .codex ? 0 : 1)
        kindPopup.target = self
        kindPopup.action = #selector(agentKindChanged(_:))
        kindPopup.setAccessibilityLabel("Agent 类型")
        kindPopup.setAccessibilityHelp("切换类型时会更新仍为默认值的 CLI 路径，自定义路径会保留")
        let argumentsField = NSTextField(string: agentConfiguration.arguments.joined(separator: " "))
        argumentsField.placeholderString = "固定参数（可选，用空格分隔）"
        let guidanceField = NSTextField(string: agentConfiguration.additionalGuidance)
        guidanceField.placeholderString = "附加指导（可选）"
        let stack = NSStackView(views: [
            NSTextField(labelWithString: "Agent 类型"), kindPopup,
            NSTextField(labelWithString: "Agent CLI 路径"), pathRow,
            NSTextField(labelWithString: "固定参数"), argumentsField,
            NSTextField(labelWithString: "附加指导"), guidanceField
        ])
        stack.orientation = .vertical
        stack.spacing = 8
        let alert = NSAlert()
        alert.messageText = "Agent 设置"
        alert.informativeText = "只保存当前用户的 CLI 路径和指导文本，不保存密钥。"
        alert.accessoryView = stack
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else {
            agentPathFieldDuringSettings = nil
            return
        }
        agentPathFieldDuringSettings = nil
        let kind: AgentKind = kindPopup.indexOfSelectedItem == 0 ? .codex : .standard
        let arguments: [String]
        do {
            arguments = try AgentArgumentParser.parse(argumentsField.stringValue)
        } catch AgentArgumentParserError.unterminatedQuote {
            status.stringValue = "固定参数引号未闭合"
            return
        } catch AgentArgumentParserError.danglingEscape {
            status.stringValue = "固定参数末尾缺少转义内容"
            return
        } catch {
            status.stringValue = "固定参数格式无效"
            return
        }
        let configuration = AgentConfiguration(kind: kind, path: AgentConfiguration.normalizedExecutablePath(pathField.stringValue), arguments: arguments, additionalGuidance: guidanceField.stringValue)
        guard !configuration.path.isEmpty else { status.stringValue = "Agent 路径不能为空"; return }
        guard FileManager.default.isExecutableFile(atPath: configuration.path) else {
            status.stringValue = "Agent 路径不可执行"
            return
        }
        do {
            try agentConfigurationStore.save(configuration)
            agentConfiguration = configuration
            applyAgentConfiguration(configuration)
            onlineMode = false
            modeButton.title = "本地"
            status.stringValue = "Agent 设置已保存 · \(activeAgentName)"
        } catch {
            status.stringValue = "Agent 设置保存失败"
        }
    }

    @objc private func chooseAgentPath() {
        guard let pathField = agentPathFieldDuringSettings else { return }
        let panel = NSOpenPanel()
        panel.title = "选择 Agent CLI"
        panel.message = "请选择一个可执行的 Agent 文件"
        panel.prompt = "选择"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard FileManager.default.isExecutableFile(atPath: url.path) else {
            status.stringValue = "所选文件不可执行"
            return
        }
        pathField.stringValue = url.path
    }

    @objc private func agentKindChanged(_ sender: NSPopUpButton) {
        guard let pathField = agentPathFieldDuringSettings else { return }
        let currentPath = pathField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let knownDefaults = Set([
            AgentConfiguration.defaultCodexPath,
            AgentConfiguration.defaultStandardPath,
            "/usr/local/bin/agent"
        ])
        guard currentPath.isEmpty || knownDefaults.contains(currentPath) else { return }
        pathField.stringValue = sender.indexOfSelectedItem == 0
            ? AgentConfiguration.defaultCodexPath
            : AgentConfiguration.defaultStandardPath
    }

    @objc private func rewrite() {
        if let rewriteTask {
            rewriteToken = UUID()
            rewriteTask.cancel()
            self.rewriteTask = nil
            rewriteButton.isEnabled = true
            rewriteButton.title = "改写提示词"
            status.stringValue = "已取消改写"
            return
        }
        let value = input.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        currentInput = value; rewriteButton.isEnabled = true; rewriteButton.title = "取消"; status.stringValue = onlineMode ? "正在连接 Agent…" : "正在整理…"
        let localEngine = engine
        let provider = activeAgentProvider
        let useOnline = onlineMode
        let selectedMode = selectedRewriteMode
        let context = AgentRequestContext(source: value, history: history, mode: selectedMode)
        let requestToken = UUID()
        rewriteToken = requestToken
        rewriteTask = Task { [weak self] in
            do {
                let result = useOnline
                    ? try await provider.rewrite(input: value, context: context)
                    : try await localEngine.rewrite(value, mode: selectedMode)
                if Task.isCancelled {
                    DispatchQueue.main.async { [weak self] in self?.finishCancelledRewrite(for: requestToken) }
                    return
                }
                DispatchQueue.main.async {
                    guard let self, self.rewriteToken == requestToken else { return }
                    self.rewriteTask = nil
                    self.rewriteButton.isEnabled = true
                    self.rewriteButton.title = "改写提示词"
                    self.status.stringValue = useOnline ? "联网模式 · \(self.activeAgentName) · 改写完成" : "本机模式 · 内容不会离开这台 Mac"
                    self.present(result, input: value, mode: selectedMode)
                }
            } catch {
                if Task.isCancelled || (error as? ProcessAgentProviderError) == .cancelled {
                    DispatchQueue.main.async { [weak self] in self?.finishCancelledRewrite(for: requestToken) }
                    return
                }
                let fallback = localEngine.rewriteSynchronously(value, mode: selectedMode)
                DispatchQueue.main.async {
                    guard let self, self.rewriteToken == requestToken else { return }
                    self.rewriteTask = nil
                    self.rewriteButton.isEnabled = true
                    self.rewriteButton.title = "改写提示词"
                    self.status.stringValue = "联网失败（\(self.agentFailureDescription(error))），已回退本地改写"
                    self.present(fallback, input: value, mode: selectedMode)
                }
            }
        }
    }

    private func agentFailureDescription(_ error: Error) -> String {
        guard let providerError = error as? ProcessAgentProviderError else { return "未知错误" }
        switch providerError {
        case .invalidInput:
            return "输入无效"
        case .missingExecutable:
            return "未找到可执行文件，请检查设置"
        case .timedOut:
            return "请求超时"
        case .cancelled:
            return "请求已取消"
        case let .failed(exitCode):
            return exitCode >= 0 ? "Agent 退出码 \(exitCode)" : "Agent 启动失败"
        case .invalidOutput:
            return "Agent 返回格式无效"
        }
    }

    private func finishCancelledRewrite(for requestToken: UUID) {
        guard rewriteToken == requestToken else { return }
        rewriteTask = nil
        rewriteButton.isEnabled = true
        rewriteButton.title = "改写提示词"
        status.stringValue = "已取消改写"
    }

    private func present(_ result: RewriteResult, input: String, mode: RewriteMode) {
        currentInput = input
        currentResult = result
        output.string = result.body
        emptyOutput.isHidden = true; saveResultButton.isEnabled = !result.body.isEmpty; copyButton.isEnabled = !result.body.isEmpty; restoreButton.isEnabled = true; refsButton.isEnabled = !result.references.isEmpty
        let item = PromptHistoryItem(input: input, result: result, mode: mode)
        history.insert(item, at: 0)
        if history.count > 20 { history.removeLast() }
        let saveToken = UUID()
        historySaveToken = saveToken
        if let historyStore {
            Task { @MainActor [weak self, historyStore] in
                do {
                    _ = try await historyStore.append(input: input, result: result, mode: mode)
                } catch {
                    guard let self, self.historySaveToken == saveToken else { return }
                    self.status.stringValue = "改写完成，但历史保存失败"
                }
            }
        } else {
            status.stringValue = "改写完成，历史未保存（请修复历史文件）"
        }
        historyTable.reloadData()
    }

    private func loadPersistedHistory() {
        guard let historyStore else { return }
        Task { [weak self, historyStore] in
            let items = await historyStore.all()
            DispatchQueue.main.async {
                guard let self, !items.isEmpty else { return }
                let merged = (self.history + items).reduce(into: [UUID: PromptHistoryItem]()) { result, item in
                    result[item.id] = item
                }
                self.history = merged.values.sorted { $0.createdAt > $1.createdAt }.prefix(20).map { $0 }
                self.historyTable.reloadData()
            }
        }
    }

    private var filteredHistory: [PromptHistoryItem] {
        let query = historySearch.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return history }
        return history.filter { item in
            item.input.localizedCaseInsensitiveContains(query) || item.result.body.localizedCaseInsensitiveContains(query)
        }
    }

    @objc private func filterHistory() {
        historyTable.reloadData()
        deleteHistoryButton.isEnabled = historyTable.selectedRow >= 0 && historyTable.selectedRow < filteredHistory.count
    }

    @objc private func exportHistory() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(history), let text = String(data: data, encoding: .utf8) else {
            status.stringValue = "历史导出失败"
            return
        }
        let panel = NSSavePanel()
        panel.title = "导出历史 JSON"
        panel.nameFieldStringValue = "promptcraft-history.json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            status.stringValue = "已导出历史 JSON"
        } catch {
            status.stringValue = "历史导出失败"
        }
    }

    @objc private func importHistory() {
        let panel = NSOpenPanel()
        panel.title = "导入历史 JSON"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let imported = try decoder.decode([PromptHistoryItem].self, from: Data(contentsOf: url))
            guard let historyStore else {
                status.stringValue = "历史导入失败"
                return
            }
            if !history.isEmpty {
                let alert = NSAlert()
                alert.messageText = "替换当前历史记录？"
                alert.informativeText = "导入会替换当前的历史记录。如果还要保留当前记录，请先取消并导出。"
                alert.addButton(withTitle: "继续导入")
                alert.addButton(withTitle: "取消")
                guard alert.runModal() == .alertFirstButtonReturn else { return }
            }
            historySaveToken = UUID()
            Task { @MainActor [weak self, historyStore] in
                do {
                    let saved = try await historyStore.replace(with: imported)
                    guard let self else { return }
                    self.history = saved
                    self.currentResult = nil
                    self.output.string = ""
                    self.emptyOutput.isHidden = false
                    self.restoreButton.isEnabled = false
                    self.saveResultButton.isEnabled = false
                    self.copyButton.isEnabled = false
                    self.refsButton.isEnabled = false
                    self.deleteHistoryButton.isEnabled = false
                    self.historyTable.reloadData()
                    self.status.stringValue = "已导入历史记录（最多保留 20 条）"
                } catch {
                    self?.status.stringValue = "历史导入失败"
                }
            }
        } catch {
            status.stringValue = "历史 JSON 无法读取"
        }
    }

    @objc private func clearHistory() {
        guard !history.isEmpty else {
            status.stringValue = "历史已经为空"
            return
        }
        let alert = NSAlert()
        alert.messageText = "清空全部历史记录？"
        alert.informativeText = "这会删除本机保存的历史记录，操作无法撤销。"
        alert.addButton(withTitle: "清空")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let historyStore else {
            status.stringValue = "历史清理失败"
            return
        }
        status.stringValue = "正在清空历史…"
        historySaveToken = UUID()
        Task { @MainActor [weak self, historyStore] in
            do {
                try await historyStore.removeAll()
                guard let self else { return }
                self.history.removeAll()
                self.currentResult = nil
                self.output.string = ""
                self.emptyOutput.isHidden = false
                self.restoreButton.isEnabled = false
                self.saveResultButton.isEnabled = false
                self.copyButton.isEnabled = false
                self.refsButton.isEnabled = false
                self.deleteHistoryButton.isEnabled = false
                self.historyTable.reloadData()
                self.status.stringValue = "历史已清空"
            } catch {
                self?.status.stringValue = "历史清理失败"
            }
        }
    }

    @objc private func deleteSelectedHistory() {
        let row = historyTable.selectedRow
        guard row >= 0, row < filteredHistory.count else {
            status.stringValue = "请先选择一条历史记录"
            return
        }
        let item = filteredHistory[row]
        let alert = NSAlert()
        alert.messageText = "删除这条历史记录？"
        alert.informativeText = item.input
        alert.addButton(withTitle: "删除")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let historyStore else {
            status.stringValue = "历史删除失败"
            return
        }
        historySaveToken = UUID()
        Task { @MainActor [weak self, historyStore] in
            do {
                try await historyStore.remove(id: item.id)
                guard let self else { return }
                self.history.removeAll { $0.id == item.id }
                self.historyTable.deselectAll(nil)
                self.deleteHistoryButton.isEnabled = false
                self.historyTable.reloadData()
                self.status.stringValue = "已删除历史记录"
            } catch {
                self?.status.stringValue = "历史删除失败"
            }
        }
    }

    @objc private func clearInput() { input.string = ""; output.string = ""; emptyOutput.isHidden = false; currentInput = ""; currentResult = nil; restoreButton.isEnabled = false; saveResultButton.isEnabled = false; copyButton.isEnabled = false; refsButton.isEnabled = false }
    @objc private func restoreInput() { input.string = currentInput; input.window?.makeFirstResponder(input) }
    @objc private func copyResult() { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(output.string, forType: .string); status.stringValue = "已复制结果" }
    @objc private func saveResult() {
        guard let result = currentResult, !result.body.isEmpty else { return }
        let panel = NSSavePanel()
        panel.title = "保存改写结果"
        panel.nameFieldStringValue = RewriteMarkdownExporter.filename(for: result)
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try RewriteMarkdownExporter.render(result).write(to: url, atomically: true, encoding: .utf8)
            status.stringValue = "已保存 Markdown"
        } catch {
            status.stringValue = "结果保存失败"
        }
    }
    @objc private func showReferences() {
        guard let result = currentResult, !result.references.isEmpty else { return }
        let alert = NSAlert(); alert.messageText = "本次使用的方法"
        alert.informativeText = result.references.map { "\($0.title) · \($0.principle)\n\($0.application)" }.joined(separator: "\n\n")
        alert.addButton(withTitle: "知道了"); alert.runModal()
    }

    func textDidChange(_ notification: Notification) {
        guard notification.object as? NSTextView === input else { return }
        let value = input.string.trimmingCharacters(in: .whitespacesAndNewlines)
        if value != currentInput {
            currentResult = nil
            output.string = ""
            emptyOutput.isHidden = false
            refsButton.isEnabled = false
            saveResultButton.isEnabled = false
            copyButton.isEnabled = false
            restoreButton.isEnabled = false
        }
        rewriteButton.isEnabled = !value.isEmpty
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard textView === input, commandSelector == #selector(NSResponder.insertNewline(_:)) else { return false }
        rewrite()
        return true
    }

    override func cancelOperation(_ sender: Any?) {
        if rewriteTask != nil {
            rewrite()
        } else if speechCapture.state == .recording {
            toggleSpeech()
        }
    }
}

extension MainView: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { filteredHistory.count }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = historyTable.selectedRow
        guard row >= 0, row < filteredHistory.count else { return }
        let item = filteredHistory[row]
        currentInput = item.input
        currentResult = item.result
        selectRewriteMode(item.mode)
        input.string = item.input
        output.string = item.result.body
        emptyOutput.isHidden = true
        rewriteButton.isEnabled = !item.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        restoreButton.isEnabled = true
        saveResultButton.isEnabled = !item.result.body.isEmpty
        copyButton.isEnabled = !item.result.body.isEmpty
        refsButton.isEnabled = !item.result.references.isEmpty
        deleteHistoryButton.isEnabled = true
        status.stringValue = "已载入历史记录"
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = filteredHistory[row]
        let cell = NSTableCellView()
        let primary = NSTextField(labelWithString: item.input)
        primary.textColor = NSColor.white.withAlphaComponent(0.82)
        primary.font = .systemFont(ofSize: 12, weight: .medium)
        primary.lineBreakMode = .byTruncatingTail
        let secondary = NSTextField(labelWithString: "\(item.result.title) · \(historyDateFormatter.string(from: item.createdAt))")
        secondary.textColor = NSColor.white.withAlphaComponent(0.42)
        secondary.font = .systemFont(ofSize: 10)
        secondary.lineBreakMode = .byTruncatingTail
        let stack = NSStackView(views: [primary, secondary])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
            stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        cell.textField = primary
        cell.toolTip = item.input
        cell.setAccessibilityLabel("\(item.input)，\(item.result.title)，\(historyDateFormatter.string(from: item.createdAt))")
        return cell
    }
}

private extension NSView {
    func bindFrameConstraints() {
        translatesAutoresizingMaskIntoConstraints = false
    }
}
