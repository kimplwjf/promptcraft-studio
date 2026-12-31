import Foundation

public enum AgentConfigurationPrompt {
    public static let text = """
    请帮我把 PromptCraft Studio 的联网改写接到我电脑上的 Agent CLI，优先使用我自己的登录状态，不要索取或保存密钥。

    请按当前系统只配置当前用户，并保留已有配置备份。macOS 配置文件为
    ~/Library/Application Support/PromptCraft Studio/agent.json

    使用 Codex 时写入 kind=codex 和 Codex CLI 的绝对路径。其他 Agent 使用 kind=standard，path 填 CLI 或本地适配程序的绝对路径，arguments 填固定参数数组。适配程序必须从标准输入读取完整提示词，从标准输出只返回改写正文或符合约定的 JSON，不调用工具、不联网读取额外文件、不保存历史。

    请先用模拟数据验证本地连接，不要发起真实联网翻译。完成后告诉我接入的 Agent、是否还需要登录，以及我应如何回到 PromptCraft Studio 切换到联网模式。
    """
}
