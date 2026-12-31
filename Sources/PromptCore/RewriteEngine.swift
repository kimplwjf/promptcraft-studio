import Foundation

public struct LocalRewriteEngine: PromptRewriter {
    public init() {}

    public func rewrite(_ input: String) async throws -> RewriteResult {
        rewriteSynchronously(input, mode: .automatic)
    }

    public func rewrite(_ input: String, mode: RewriteMode) async throws -> RewriteResult {
        rewriteSynchronously(input, mode: mode)
    }

    public func rewriteSynchronously(_ input: String, mode: RewriteMode = .automatic) -> RewriteResult {
        let source = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else {
            return RewriteResult(title: "", body: "", disposition: .unchanged)
        }
        if isSmallTalk(source) || asksForOriginal(source) {
            return RewriteResult(title: "保留原句", body: source, disposition: .unchanged)
        }

        var references: [Reference] = []
        let body: String
        let title: String

        if mode == .planning {
            title = "拆清需求边界"
            body = planningPrompt(source)
            references = [.goalOutcome, .prove, .sharpen]
        } else if mode == .writing {
            title = "打磨表达"
            body = writingPrompt(source)
            references = [.raw]
        } else if mode == .research {
            title = "提炼可核实结论"
            body = researchPrompt(source)
            references = [.raw, .sharpen]
        } else if mode == .engineering && isBug(source) {
            title = "定位并修复根因"
            body = bugPrompt(source)
            references = [.repro, .rootCause, .prove]
        } else if mode == .engineering && isPerformance(source) {
            title = "明确性能目标"
            body = performancePrompt(source)
            references = [.benchmark]
        } else if mode == .engineering {
            title = "明确工程要求"
            body = engineeringPrompt(source)
            references = [.goalOutcome, .prove]
        } else if isPerformance(source) {
            title = "明确性能目标"
            body = performancePrompt(source)
            references = [.benchmark]
        } else if isBug(source) {
            title = "定位并修复根因"
            body = bugPrompt(source)
            references = [.repro, .rootCause, .prove]
        } else if isWriting(source) {
            title = "打磨表达"
            body = writingPrompt(source)
            references = [.raw]
        } else if isDesign(source) {
            title = "优化视觉层级"
            body = designPrompt(source)
            references = [.reframe]
        } else if isResearch(source) {
            title = "提炼可核实结论"
            body = researchPrompt(source)
            references = [.raw, .sharpen]
        } else if isPlanning(source) {
            title = "拆清需求边界"
            body = planningPrompt(source)
            references = [.goalOutcome, .prove, .sharpen]
        } else if isVague(source) {
            return RewriteResult(title: "需要补充", body: "你希望我具体处理什么，并以什么结果作为完成标准？", disposition: .clarification)
        } else {
            title = "明确执行要求"
            body = generalPrompt(source)
            references = [.goalOutcome]
        }

        return RewriteResult(title: title, body: body, disposition: .rewritten, references: references)
    }

    private func isSmallTalk(_ text: String) -> Bool {
        let normalized = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return ["你好", "您好", "嗨", "hello", "hi", "谢谢", "谢谢你", "收到", "好的", "ok", "早上好", "晚安"].contains(normalized)
    }

    private func asksForOriginal(_ text: String) -> Bool {
        text.range(of: #"^(?:请)?(?:不要改写|不改写|原样返回|照原样发回)"#, options: .regularExpression) != nil
    }

    private func isPerformance(_ text: String) -> Bool {
        text.range(of: #"卡|慢|耗时|延迟|性能|加速|提速|更快|速度|加载"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private func isBug(_ text: String) -> Bool {
        text.range(of: #"闪退|崩溃|报错|异常|打不开|卡死|无响应|bug|crash"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private func isWriting(_ text: String) -> Bool {
        text.range(of: #"文章|文案|推文|邮件|回复|润色|改写|标题|报告|教程|演讲稿|小红书"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private func isDesign(_ text: String) -> Bool {
        text.range(of: #"界面|页面|布局|按钮|配色|字体|视觉|UI|好看|高级|交互|排版"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private func isResearch(_ text: String) -> Bool {
        text.range(of: #"分析|调研|研究|核实|核对|比较|对比|复盘|证据|来源|总结"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private func isPlanning(_ text: String) -> Bool {
        text.range(of: #"需求|功能|项目|开发|实现|搭建|新增|做一个|增加一个|方案"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private func isVague(_ text: String) -> Bool {
        let normalized = text.replacingOccurrences(of: " ", with: "")
        return ["帮我弄一下", "帮我处理一下", "优化一下", "改一下", "看一下"].contains(normalized)
    }

    private func performancePrompt(_ source: String) -> String {
        let challenge = source.range(of: #"100s*倍|[0-9]+s*倍|毫秒|秒"#, options: .regularExpression) != nil
        let target = challenge ? "保留原始性能目标" : "先把用户实际等待的完整操作设为基准，并探索数量级优化，而不是只做局部微调"
        return "先复现并测量「\(source)」对应的完整用户操作，在相同输入和环境下至少交替测量 5 次，报告中位数和波动范围。\(target) 找出真正限制结果的瓶颈，确认输出正确后再改动，并用同一路径给出改动前后的实测对比。"
    }

    private func bugPrompt(_ source: String) -> String {
        let preserve = source.range(of: #"不要改|别改|只看日志|仅诊断|不要修"#, options: .regularExpression) != nil
        if preserve {
            return "先用最短可重复路径排查「\(source)」的触发条件，对照日志和调用链区分已确认事实与待验证判断。当前只输出排查结论和下一步验证方法，保持代码不变。"
        }
        return "先用最短可重复路径复现「\(source)」，沿调用链找到最早产生异常状态的共同根因，只修改根因相关部分。用原路径验证修复前会失败、修复后能通过，再检查相邻正常流程，并补充防止同类问题复发的回归测试。"
    }

    private func writingPrompt(_ source: String) -> String {
        "围绕「\(source)」重写一版可直接交付的内容。先明确读者、核心动作和最终结果，保留原始事实、数字、限制和指定素材。删掉重复铺垫与空泛形容词，用具体动作和可核实细节表达，交付正文即可。"
    }

    private func designPrompt(_ source: String) -> String {
        "重新梳理「\(source)」的视觉层级和操作顺序。先明确用户第一眼该看到什么、下一步该做什么，再从字号层级、留白、对比度、反馈和信息密度中选择最影响体验的改变。用实际尺寸检查阅读顺序和操作路径，不用抽象的‘高级一点’作为验收标准。"
    }

    private func researchPrompt(_ source: String) -> String {
        "从原始材料出发分析「\(source)」，保留时间、口径、指标和排除项。把事实与推测分开，每个关键判断都标出可核对的证据，证据不足的地方明确写成待验证，不补造数据或结论。"
    }

    private func planningPrompt(_ source: String) -> String {
        "围绕「\(source)」整理一份可执行的需求方案。先写清目标用户、要解决的问题和最终交付物，再划定本次范围与明确不做的内容。列出关键流程、数据或系统依赖、风险和待确认信息，最后给出可以通过真实操作验收的具体标准。保留原文中的事实、数字、限制和专有名词，不把推测写成已确认需求。"
    }

    private func generalPrompt(_ source: String) -> String {
        "执行「\(source)」。先说明要交付的具体结果和完成标准，保留原句中的对象、限制、顺序和专有名词。遇到会改变方案的缺失信息，只提出一个最关键的问题，其余信息沿用已有内容。"
    }

    private func engineeringPrompt(_ source: String) -> String {
        "围绕「\(source)」给出可执行的工程处理方案。先建立最短可重复路径和当前行为基线，再明确涉及的模块、输入输出、风险和完成标准。每次改动都用原路径验证结果，并保留必要的日志、测试和回滚边界。"
    }
}

public actor AgentRewriteService: PromptRewriter {
    private let provider: any AgentProvider

    public init(provider: any AgentProvider = OfflineAgentProvider()) {
        self.provider = provider
    }

    public init(local: LocalRewriteEngine = .init()) {
        self.provider = OfflineAgentProvider(engine: local)
    }

    public func rewrite(_ input: String) async throws -> RewriteResult {
        try await provider.rewrite(input: input, context: AgentRequestContext(source: input))
    }
}
