import Foundation

public extension Reference {
    static let benchmark = Reference(id: "benchmark", title: "实测性能", principle: "Explain the Number", application: "把性能目标落到相同条件下可比较的完整用户耗时。")
    static let repro = Reference(id: "repro", title: "先复现", principle: "Repro First", application: "先找到稳定触发问题的最短路径，再讨论修复。")
    static let rootCause = Reference(id: "rootCause", title: "共同根因", principle: "Fix Root Causes", application: "沿调用链追到第一次出现异常状态的位置。")
    static let prove = Reference(id: "prove", title: "实证验收", principle: "Prove It Works", application: "用真实操作路径和可观察产物证明结果成立。")
    static let raw = Reference(id: "raw", title: "原始材料", principle: "Return to Raw Material", application: "让事实和关键判断可以追溯到一手材料。")
    static let sharpen = Reference(id: "sharpen", title: "区分事实与推测", principle: "Sharpen", application: "把已确认事实、待验证判断和下一步核查分开。")
    static let reframe = Reference(id: "reframe", title: "把感觉说具体", principle: "Reframe", application: "把抽象感受改成能观察和验收的视觉或交互变化。")
    static let goalOutcome = Reference(id: "goalOutcome", title: "说清交付", principle: "Goal and Outcome", application: "补足具体交付物和完成标准，避免只留下模糊动作。")
}
