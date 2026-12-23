# Contributing to UsageMeter

Thanks for your interest! UsageMeter is a native macOS menu-bar app (Swift 6 +
SwiftUI, SwiftPM, no Xcode project file).

## Ground rules

1. **Privacy is a hard rule.** Never keep or show message content. The fields each
   reader may use are listed in [`CLAUDE.md`](CLAUDE.md).
2. **Keep the sources independent** and behind their protocols (`ClaudeCodeSource`,
   `AccountUsageClient`, `ProviderUsageClient`, `StatusClient`). The app must stay useful
   with any subset.
3. **Decode defensively** — no force-unwraps on decoded JSON; handle not-logged-in,
   endpoint-changed, offline, and malformed input as graceful states.

## Workflow

```bash
make test    # run the headless test suite (must stay green)
make run     # build + launch the app
make app     # assemble UsageMeter.app
```

- Put logic in `Sources/UsageMeterKit/` (the headless, testable engine) and keep
  `Sources/UsageMeter/` a thin SwiftUI shell.
- Add/adjust tests in `Tests/UsageMeterKitTests/` for any engine change. Tests use
  fixtures/mocks — no live network or real user data.
- Match the surrounding code style; the design system lives in `Theme.swift`.

## Credentials

Don't add code that reads or sends a provider's credentials. The one exception, the
opt-in live ChatGPT query, stays in `Sources/UsageMeter/Providers/LiveChatGPTLimits.swift`
and out of the App Store build.

## Reporting issues

Please include macOS version, how you installed the app, and steps to reproduce.
Never paste conversation content, log files, or tokens into issues.
