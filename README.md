# Kim Prompt Mythmaker for macOS

A clean-room native macOS starter for turning plain-language requests into clearer, executable AI prompts.

This first release is intentionally local and deterministic. It provides a Swift/AppKit interface, a testable rewrite core, method references, recent in-memory history, copy/restore actions, and a provider boundary for a future Codex or other agent backend.

## Requirements

- macOS 13 or later
- Swift 6 / Xcode 27 or a compatible Swift toolchain

## Build and run

```bash
./script/build_and_run.sh
```

The script runs the Swift test suite, builds a release executable, creates and ad-hoc signs `dist/Prompt Mythmaker.app`, and prints its path. To also open the app and verify the process starts:

```bash
./script/build_and_run.sh --verify
```

## Architecture

- `PromptCore` contains the platform-independent rewrite models, references, local rewrite engine, and provider boundary.
- `PromptMythmaker` contains the native AppKit window and user interactions.
- `Tests/PromptCoreTests` covers the rewrite categories and clarification behavior.

The current provider is offline by design. `AgentRewriteService` is the seam for a later CLI or API provider without coupling the UI to transport details.

## Scope and provenance

This project is a clean-room implementation inspired by the prompt-rewriting workflow shown in the referenced open-source project. It does not copy source files or assets from that project. The original project should be reviewed for its own license and attribution requirements before any code or assets are reused.

## Roadmap

- Persistent history and export
- Configurable Codex/agent provider with cancellation and timeout handling
- Keyboard shortcut and menu-bar quick capture
- Accessibility pass and signed distribution packaging
