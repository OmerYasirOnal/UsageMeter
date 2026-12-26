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
make dev     # the same as a separate "UsageMeter Dev" app, next to your installed one
make app     # assemble UsageMeter.app
make screenshots  # redraw the pictures after a visible change
```

- Day-to-day work goes to `develop`, where a push builds "UsageMeter Dev" to download.
  `main` is what is published; CI runs the tests and builds every variant there. How releases
  are made: [`docs/RELEASING.md`](docs/RELEASING.md).
- Put logic in `Sources/UsageMeterKit/` (the headless, testable engine) and keep
  `Sources/UsageMeter/` a thin SwiftUI shell.
- Add/adjust tests in `Tests/UsageMeterKitTests/` for any engine change. Tests use
  fixtures/mocks — no live network or real user data.
- Match the surrounding code style; the design system lives in `Theme.swift`.

## Credentials

Don't add code that reads or sends a provider's credentials. Ask the provider's own
command-line tool instead (`Sources/UsageMeter/Providers/`).

## Reporting issues

Please include macOS version, how you installed the app, and steps to reproduce.
Never paste conversation content, log files, or tokens into issues.
