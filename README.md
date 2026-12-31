# PromptCraft Studio

A clean-room native macOS starter for turning plain-language requests into clearer, executable AI prompts.

This first release is intentionally local and deterministic by default. It provides a Swift/AppKit interface, a testable rewrite core, method references, persistent history, copy/restore actions, speech capture, and an optional provider boundary for Codex or another agent backend.

## Requirements

- macOS 13 or later
- Swift 6 / Xcode 27 or a compatible Swift toolchain

## Build and run

```bash
./script/build_and_run.sh
```

The script runs the Swift test suite in a task-specific temporary scratch directory, builds a release executable, creates and ad-hoc signs `dist/PromptCraft Studio.app`, and prints its path. To retain a reusable SwiftPM cache, set `PROMPTCRAFT_SCRATCH_PATH` before running. To also open the app and verify the process starts:

```bash
./script/build_and_run.sh --verify
```

The default bundle version is `0.1.0` with build `1`. Override them with `PROMPTCRAFT_VERSION` and `PROMPTCRAFT_BUILD_NUMBER` when producing a release build.

For a distribution package, run `./script/package_release.sh`. It defaults to an ad-hoc signature and creates `dist/PromptCraft-Studio-macos.zip` with a matching SHA-256 file. A Developer ID identity can be supplied through `PROMPTCRAFT_SIGNING_IDENTITY`. Notarization requires a preconfigured `notarytool` keychain profile through `PROMPTCRAFT_NOTARY_PROFILE` and `PROMPTCRAFT_NOTARIZE=1`.

To re-run local artifact checks without rebuilding, use `./script/verify_release.sh`.

To install the verified App for the current user without administrator privileges, use `./script/install_local.sh`. It installs to `~/Applications` by default. Set `PROMPTCRAFT_INSTALL_DIR` to use another destination during testing.

The public GitHub Actions workflow also uploads the ZIP and checksum as a build artifact for each `main` build.

Pushing a semver tag such as `v0.2.0` also creates a GitHub Release with the ZIP and checksum attached. The release workflow keeps the tag version in the app bundle and uses the workflow run number as the build number.

## 使用流程

1. 直接输入原话，在“提示词目标模式”中选择自动识别、工程排查、需求规划、写作润色或资料研究，再点击“改写提示词”或按 Return。默认自动识别和本地模式不会发送内容。
2. 在结果卡片中复制、保存 Markdown、查看方法参考，或从历史记录恢复原句和结果。复制结果也可以使用 `Command-Shift-C`，不会占用文本编辑器的 `Command-C`。
3. 需要 Agent 时打开“设置”，选择 Codex CLI 或标准 stdin/stdout CLI，填写可执行路径和参数并保存。切换类型时仍是默认值的路径会自动更新，自定义路径会保留。参数支持单引号、双引号和反斜杠，不会通过 Shell 执行。
4. 点击“本地”切换到“联网”。联网失败会回退到本地改写，正在执行的请求可以点击“取消”。
5. 使用菜单栏的“从剪贴板改写”或全局 `Command-Shift-V` 快速处理剪贴板内容。全局快捷键需要应用保持运行，系统限制时仍可从菜单栏进入。

## Architecture

- `PromptCore` contains the platform-independent rewrite models, references, local rewrite engine, and provider boundary.
- `PromptMythmaker` contains the native AppKit window and user interactions.
- `Tests/PromptCoreTests` covers the rewrite categories and clarification behavior.

The default mode is offline. `AgentRewriteService` is the transport seam, and the app can optionally invoke Codex CLI or a standard stdin/stdout Agent through the native settings UI. Both paths have timeout, cancellation, and local fallback behavior.

## Scope and provenance

This project is a clean-room implementation inspired by the prompt-rewriting workflow shown in the referenced open-source project. It does not copy source files or assets from that project. The original project should be reviewed for its own license and attribution requirements before any code or assets are reused.

## Roadmap

- Developer ID signing and notarized distribution
- Broader accessibility and keyboard navigation coverage
- Additional agent providers behind the same transport boundary

## Upgrade status

- [x] Offline rewrite core with method references
- [x] Requirement planning prompts with scope, dependencies, risks, and acceptance criteria
- [x] Injectable Agent provider boundary
- [x] Codex and standard stdin/stdout Agent selection in the native settings UI
- [x] Automatic Codex path discovery for Homebrew and user-local locations
- [x] Standard CLI path discovery for Antigravity-compatible and generic adapters
- [x] Agent settings validate executable paths before saving
- [x] Native file picker for selecting an Agent executable
- [x] Actionable Agent failure feedback with local fallback
- [x] Quoted Agent argument parsing without shell execution
- [x] Race-safe cancellation that ignores stale Agent results
- [x] Race-safe history loading that merges current and persisted items
- [x] Single-history deletion with confirmation
- [x] Persisted single-history deletion regression coverage
- [x] Persistent history in Application Support
- [x] Generic stdin/stdout Agent transport with cancellation and timeout
- [x] Codex CLI provider with structured output validation and local fallback in the app
- [x] macOS Mandarin speech capture service
- [x] Speech capture button and permission guidance in the AppKit UI
- [x] Microphone and speech-recognition usage descriptions in the app bundle
- [x] Race-safe speech session callbacks after stopping or cancelling
- [x] Graceful speech recognizer-unavailable handling without force unwraps
- [x] Provider configuration prompt export
- [x] History search, confirmed clear, and JSON file export
- [x] Two-line history rows with result title and timestamp
- [x] Markdown export for the current rewrite result
- [x] Command-S result save and Command-Shift-E history export shortcuts
- [x] Active Agent name in mode status and accessible history row labels
- [x] Native About menu with bundle version and build number
- [x] Visible history persistence failure feedback without stale task overwrites
- [x] History JSON import with replacement confirmation and retention cap
- [x] Cancellable in-flight rewrite requests from the main action button
- [x] Menu-bar quick capture and global clipboard keyboard shortcut
- [x] Accessibility labels for editor, result, history, and action controls
- [x] Return-to-rewrite keyboard flow from the original input editor
- [x] Clear stale result actions when the original input changes
- [x] User-selectable prompt target modes with automatic detection by default
- [x] Tab navigation across the main workflow and Escape cancellation
- [x] Native window frame restoration between launches
- [x] Local ad-hoc signed app bundle with deep verification
- [ ] Developer ID signing, notarization, and Gatekeeper acceptance
