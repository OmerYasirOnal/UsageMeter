import SwiftUI
import AppKit
import UniformTypeIdentifiers
import UsageMeterKit

/// Apple-grade Share Studio for previewing, publishing, and exporting
/// privacy-safe UsageMeter stat cards.
@MainActor
struct ShareStudioView: View {
    let snapshot: EngineSnapshot

    @State private var selectedTheme: ShareCardTheme = .dailyPulse
    @State private var displayNameInput: String = ""
    @State private var isPublishing: Bool = false
    @State private var publishedURL: URL?
    @State private var copiedConfirmation: Bool = false
    @State private var exportConfirmation: Bool = false
    @State private var errorMessage: String?
    @State private var feedbackTask: Task<Void, Never>?

    private var resolvedDisplayName: String {
        let trimmed = displayNameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Anonymous" : trimmed
    }

    private var payload: ShareSnapshotPayload {
        ShareSnapshotBuilder.build(
            from: snapshot,
            theme: selectedTheme,
            displayName: resolvedDisplayName,
            now: Date()
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                themePickerSection
                identityBar
                previewStage
                actionBar
                statusArea
            }
            .padding(22)
            .frame(maxWidth: 880, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onChange(of: selectedTheme) { _, _ in
            resetTransientState()
        }
        .onChange(of: displayNameInput) { _, _ in
            resetTransientState()
        }
        .onDisappear {
            feedbackTask?.cancel()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Share Studio")
                    .font(.title2.weight(.semibold))
                Text("Pick a theme, preview your card live, and share a direct link or 2x Retina PNG.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
        }
    }

    // MARK: - Theme Picker Strip

    private var themePickerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Card Theme")
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4),
                spacing: 10
            ) {
                ForEach(ShareCardTheme.allCases) { theme in
                    themeButton(for: theme)
                }
            }
        }
    }

    private func themeButton(for theme: ShareCardTheme) -> some View {
        let isSelected = selectedTheme == theme
        let visual = ThemeVisuals.style(for: theme)

        return Button {
            selectedTheme = theme
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: visual.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isSelected ? Theme.accent : visual.accent)
                        .frame(width: 26, height: 26)
                        .background(
                            (isSelected ? Theme.accent : visual.accent).opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                    Spacer(minLength: 0)
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.accent)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(theme.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(theme.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
            .background(
                isSelected ? Theme.accentSoft : Color(nsColor: .quaternarySystemFill),
                in: RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous)
                    .strokeBorder(
                        isSelected ? Theme.accent : Color(nsColor: .separatorColor).opacity(0.6),
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Display Name & Privacy Bar

    private var identityBar: some View {
        HStack(spacing: 16) {
            HStack(spacing: 10) {
                Text("Display Name")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                TextField("Anonymous", text: $displayNameInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
                    .accessibilityLabel("Optional display name")
            }

            Spacer(minLength: 12)

            HStack(spacing: 6) {
                Image(systemName: "lock.shield.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.ok)
                Text("Stats only - never shares messages or project names")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Theme.ok.opacity(0.10),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(Theme.ok.opacity(0.28), lineWidth: 1)
            )
        }
        .card()
    }

    // MARK: - Live Card Preview Stage

    private var previewStage: some View {
        VStack(spacing: 12) {
            HStack {
                SectionLabel(text: "Live Preview")
                Spacer()
                Text("520 pt (1040 px @2x)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor).opacity(0.6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
                    )

                ShareCardView(payload: payload)
                    .shadow(color: .black.opacity(0.32), radius: 22, x: 0, y: 12)
                    .padding(.vertical, 28)
                    .padding(.horizontal, 24)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Action Bar

    private var actionBar: some View {
        HStack(spacing: 12) {
            Spacer(minLength: 0)

            Button {
                Task {
                    await publishAndCopyLink()
                }
            } label: {
                HStack(spacing: 8) {
                    if isPublishing {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: copiedConfirmation ? "checkmark" : "link.badge.plus")
                    }
                    Text(isPublishing ? "Publishing..." : (copiedConfirmation ? "Copied link!" : "Create & Copy Share Link"))
                        .fontWeight(.semibold)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
            }
            .buttonStyle(.borderedProminent)
            .tint(copiedConfirmation ? Theme.ok : Theme.accent)
            .controlSize(.large)
            .disabled(isPublishing)

            if let url = publishedURL {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Label("Open in Browser", systemImage: "safari")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }

            Button {
                exportPNG()
            } label: {
                Label(
                    exportConfirmation ? "Saved PNG!" : "Export PNG",
                    systemImage: exportConfirmation ? "checkmark.circle.fill" : "square.and.arrow.down"
                )
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(isPublishing)

            Spacer(minLength: 0)
        }
    }

    // MARK: - Status / Link / Error Area

    @ViewBuilder
    private var statusArea: some View {
        if let url = publishedURL {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Theme.ok)
                Text(url.absoluteString)
                    .font(.caption.monospaced())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Spacer(minLength: 8)
                Button {
                    copyToPasteboard(url.absoluteString)
                    scheduleCopiedConfirmation()
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                Theme.ok.opacity(0.10),
                in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                    .strokeBorder(Theme.ok.opacity(0.32), lineWidth: 1)
            )
        }

        if let errorMessage {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.warning)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Could not complete share action")
                        .font(.caption.weight(.semibold))
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button {
                    self.errorMessage = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                Theme.warningSoft,
                in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                    .strokeBorder(Theme.warning.opacity(0.35), lineWidth: 1)
            )
        }
    }

    // MARK: - Actions

    private func publishAndCopyLink() async {
        isPublishing = true
        errorMessage = nil
        copiedConfirmation = false

        let snapshotPayload = payload
        let client = FirestoreRESTShareClient(config: .default)

        do {
            let result = try await client.publish(snapshotPayload)
            publishedURL = result.url
            copyToPasteboard(result.url.absoluteString)
            scheduleCopiedConfirmation()
        } catch {
            errorMessage = friendlyErrorMessage(for: error)
        }

        isPublishing = false
    }

    private func exportPNG() {
        errorMessage = nil
        let card = ShareCardView(payload: payload)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 2.0

        guard let cgImage = renderer.cgImage else {
            errorMessage = "Unable to render the share card image."
            return
        }

        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
            errorMessage = "Unable to encode the share card as PNG."
            return
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.title = "Export Share Card PNG"
        panel.nameFieldStringValue = "usagemeter-\(selectedTheme.rawValue).png"

        guard panel.runModal() == .OK, let destinationURL = panel.url else {
            return
        }

        do {
            try pngData.write(to: destinationURL, options: .atomic)
            exportConfirmation = true
            feedbackTask?.cancel()
            feedbackTask = Task {
                try? await Task.sleep(for: .seconds(2.5))
                if !Task.isCancelled {
                    exportConfirmation = false
                }
            }
        } catch {
            errorMessage = "Failed to save PNG file: \(error.localizedDescription)"
        }
    }

    private func copyToPasteboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private func scheduleCopiedConfirmation() {
        copiedConfirmation = true
        feedbackTask?.cancel()
        feedbackTask = Task {
            try? await Task.sleep(for: .seconds(3.0))
            if !Task.isCancelled {
                copiedConfirmation = false
            }
        }
    }

    private func resetTransientState() {
        publishedURL = nil
        copiedConfirmation = false
        exportConfirmation = false
        errorMessage = nil
    }

    private func friendlyErrorMessage(for error: Error) -> String {
        if let publishError = error as? SharePublishError {
            switch publishError {
            case .network(let detail):
                return "Unable to reach the share service (\(detail)). Check your internet connection or export a 2x PNG locally."
            case .httpStatus(let code, _):
                return "Share backend returned HTTP \(code). The Firebase share endpoint may not be deployed yet, so you can export a 2x PNG locally."
            case .invalidConfig:
                return "Share configuration is invalid. You can still export a 2x PNG locally."
            }
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost:
                return "You appear to be offline. Connect to the internet to publish a link, or export a PNG locally."
            case .timedOut:
                return "The share service timed out. Try again in a moment, or export a PNG locally."
            default:
                break
            }
        }
        return "Share link service is unavailable right now (\(error.localizedDescription)). You can still export a 2x PNG locally."
    }
}

// MARK: - Theme Visual Tokens (Editorial Dark Surface for Deterministic ImageRenderer Output)

private struct ThemeVisualStyle {
    let icon: String
    let accent: Color
    let secondaryAccent: Color
    let borderColors: [Color]
    let glowColor: Color
}

private enum ThemeVisuals {
    static let claudeColor = Color(red: 0.78, green: 0.45, blue: 0.98)
    static let chatgptColor = Color(red: 0.20, green: 0.83, blue: 0.60)
    static let agyColor = Color(red: 0.38, green: 0.65, blue: 0.98)

    static let cardSurfaceTop = Color(red: 0.06, green: 0.07, blue: 0.11)
    static let cardSurfaceBottom = Color(red: 0.04, green: 0.05, blue: 0.08)
    static let panelFill = Color.white.opacity(0.05)
    static let panelStroke = Color.white.opacity(0.09)
    static let textPrimary = Color(red: 0.96, green: 0.97, blue: 0.99)
    static let textSecondary = Color(red: 0.66, green: 0.70, blue: 0.78)
    static let textMuted = Color(red: 0.47, green: 0.51, blue: 0.60)

    static func style(for theme: ShareCardTheme) -> ThemeVisualStyle {
        switch theme {
        case .dailyPulse:
            return ThemeVisualStyle(
                icon: "waveform.path.ecg",
                accent: claudeColor,
                secondaryAccent: chatgptColor,
                borderColors: [claudeColor.opacity(0.75), chatgptColor.opacity(0.55), agyColor.opacity(0.65)],
                glowColor: claudeColor.opacity(0.22)
            )
        case .weeklyFlex:
            return ThemeVisualStyle(
                icon: "chart.bar.xaxis",
                accent: Color(red: 0.91, green: 0.47, blue: 0.98),
                secondaryAccent: Color(red: 0.65, green: 0.55, blue: 0.98),
                borderColors: [Color(red: 0.91, green: 0.47, blue: 0.98).opacity(0.75), Color(red: 0.50, green: 0.36, blue: 0.95).opacity(0.55)],
                glowColor: Color(red: 0.76, green: 0.33, blue: 0.96).opacity(0.22)
            )
        case .modelClash:
            return ThemeVisualStyle(
                icon: "bolt.horizontal.circle",
                accent: agyColor,
                secondaryAccent: claudeColor,
                borderColors: [agyColor.opacity(0.75), claudeColor.opacity(0.60), chatgptColor.opacity(0.50)],
                glowColor: agyColor.opacity(0.22)
            )
        case .efficiencyScore:
            return ThemeVisualStyle(
                icon: "gauge.with.dots.needle.67percent",
                accent: chatgptColor,
                secondaryAccent: Color(red: 0.98, green: 0.75, blue: 0.14),
                borderColors: [chatgptColor.opacity(0.75), Color(red: 0.38, green: 0.65, blue: 0.98).opacity(0.50)],
                glowColor: chatgptColor.opacity(0.20)
            )
        }
    }

    static func providerColor(for key: String) -> Color {
        let lower = key.lowercased()
        if lower.contains("claude") { return claudeColor }
        if lower.contains("chatgpt") || lower.contains("openai") || lower.contains("codex") || lower.contains("gpt") {
            return chatgptColor
        }
        if lower.contains("agy") || lower.contains("antigravity") || lower.contains("gemini") {
            return agyColor
        }
        return Color(red: 0.65, green: 0.55, blue: 0.98)
    }

    static func scoreColor(for score: Int) -> Color {
        switch score {
        case 80...: return Color(red: 0.29, green: 0.87, blue: 0.50)
        case 55..<80: return Color(red: 0.98, green: 0.75, blue: 0.14)
        default: return Color(red: 0.97, green: 0.44, blue: 0.44)
        }
    }
}

// MARK: - Shareable Card (ImageRenderer-safe, fixed 520pt width, no ScrollView)

private struct ShareCardView: View {
    let payload: ShareSnapshotPayload

    private let cardWidth: CGFloat = 520
    private let horizontalPadding: CGFloat = 26
    private var innerWidth: CGFloat { cardWidth - (horizontalPadding * 2) }

    private var style: ThemeVisualStyle {
        ThemeVisuals.style(for: payload.theme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            cardHeader

            switch payload.theme {
            case .dailyPulse:
                dailyPulseBody
            case .weeklyFlex:
                weeklyFlexBody
            case .modelClash:
                modelClashBody
            case .efficiencyScore:
                efficiencyScoreBody
            }

            cardFooter
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, 24)
        .frame(width: cardWidth, alignment: .leading)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: style.borderColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.5
                )
        )
        .environment(\.colorScheme, .dark)
    }

    private var cardBackground: some View {
        ZStack {
            LinearGradient(
                colors: [ThemeVisuals.cardSurfaceTop, ThemeVisuals.cardSurfaceBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [style.glowColor, .clear],
                center: .topTrailing,
                startRadius: 10,
                endRadius: 300
            )
            RadialGradient(
                colors: [style.secondaryAccent.opacity(0.10), .clear],
                center: .bottomLeading,
                startRadius: 10,
                endRadius: 260
            )
        }
    }

    // MARK: - Card Header & Footer

    private var cardHeader: some View {
        HStack(alignment: .center, spacing: 10) {
            HStack(spacing: 7) {
                ZStack {
                    Circle()
                        .stroke(style.accent.opacity(0.30), lineWidth: 2.5)
                        .frame(width: 20, height: 20)
                    Circle()
                        .trim(from: 0, to: 0.72)
                        .stroke(style.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 20, height: 20)
                }

                Text("USAGEMETER")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(1.3)
                    .foregroundStyle(ThemeVisuals.textPrimary)
            }

            Text(payload.theme.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(style.accent)
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(style.accent.opacity(0.15), in: Capsule())

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 1) {
                Text(payload.displayName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ThemeVisuals.textPrimary)
                    .lineLimit(1)
                Text(payload.periodLabel)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(ThemeVisuals.textMuted)
            }
        }
    }

    private var cardFooter: some View {
        VStack(spacing: 10) {
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 1)

            HStack {
                HStack(spacing: 5) {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(ThemeVisuals.textMuted)
                    Text("Stats only")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(ThemeVisuals.textMuted)
                }

                Spacer()

                Text(formattedCreatedDate)
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(ThemeVisuals.textMuted)
            }
        }
    }

    private var formattedCreatedDate: String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let parsed = iso.date(from: payload.createdAt) ?? ISO8601DateFormatter().date(from: payload.createdAt)
        guard let date = parsed else {
            return String(payload.createdAt.prefix(10))
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, yyyy"
        return formatter.string(from: date)
    }

    // MARK: - 1. Daily Pulse

    private var dailyPulseBody: some View {
        let providerRows = resolvedProviderRows()

        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("TODAY'S PULSE")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(1.0)
                        .foregroundStyle(ThemeVisuals.textMuted)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(Formatting.tokens(payload.todayTokens))
                            .font(.system(size: 38, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(ThemeVisuals.textPrimary)
                        Text("tokens today")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(ThemeVisuals.textSecondary)
                    }
                }

                Spacer(minLength: 10)

                VStack(alignment: .trailing, spacing: 3) {
                    Text("CACHE HIT")
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(ThemeVisuals.textMuted)
                    Text("\(payload.cacheHitPercent)%")
                        .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(ThemeVisuals.chatgptColor)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(ThemeVisuals.panelFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(ThemeVisuals.panelStroke, lineWidth: 1)
                )
            }

            VStack(spacing: 11) {
                ForEach(providerRows, id: \.label) { row in
                    let pct = row.utilizationPercent ?? 0
                    let fraction = Double(max(0, min(100, pct))) / 100.0

                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(row.color)
                                    .frame(width: 8, height: 8)
                                Text(row.label)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(ThemeVisuals.textPrimary)
                            }
                            Spacer()
                            if let utilization = row.utilizationPercent {
                                Text("\(utilization)%")
                                    .font(.system(size: 12, weight: .bold).monospacedDigit())
                                    .foregroundStyle(ThemeVisuals.textPrimary)
                                Text("peak limit")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(ThemeVisuals.textMuted)
                            } else {
                                Text("Not connected")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(ThemeVisuals.textMuted)
                            }
                        }

                        FixedBar(
                            fraction: row.utilizationPercent == nil ? 0 : fraction,
                            width: innerWidth - 28,
                            height: 8,
                            color: row.color
                        )
                    }
                }
            }
            .padding(14)
            .background(ThemeVisuals.panelFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(ThemeVisuals.panelStroke, lineWidth: 1)
            )

            insightCallout(text: payload.insightHighlight, accent: style.accent)
        }
    }

    // MARK: - 2. Weekly Flex

    private var weeklyFlexBody: some View {
        let sparkline = normalizedSparkline(payload.dailySparkline, count: 14)
        let peak = max(1, sparkline.max() ?? 1)
        let providerRows = resolvedProviderRows()

        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("TOTAL VOLUME")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(1.0)
                        .foregroundStyle(ThemeVisuals.textMuted)
                    Text(Formatting.tokens(payload.totalTokens))
                        .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(ThemeVisuals.textPrimary)
                    Text("tokens across \(payload.periodLabel.lowercased())")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ThemeVisuals.textSecondary)
                }

                Spacer(minLength: 10)

                HStack(spacing: 8) {
                    miniStatTile(label: "ACTIVE DAYS", value: "\(payload.activeDays)", accent: style.accent)
                    miniStatTile(label: "SESSIONS", value: "\(payload.sessions)", accent: ThemeVisuals.agyColor)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("14-DAY ACTIVITY")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.9)
                        .foregroundStyle(ThemeVisuals.textMuted)
                    Spacer()
                    Text("Peak \(Formatting.tokens(sparkline.max() ?? 0))")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(ThemeVisuals.textSecondary)
                }

                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(Array(sparkline.enumerated()), id: \.offset) { _, value in
                        let ratio = Double(value) / Double(peak)
                        let barHeight = value > 0 ? max(8, CGFloat(ratio) * 74) : 4
                        let isPeak = value > 0 && value == (sparkline.max() ?? 0)

                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(
                                value > 0
                                    ? LinearGradient(
                                        colors: isPeak
                                            ? [Color(red: 0.96, green: 0.65, blue: 0.99), style.accent]
                                            : [style.accent.opacity(0.85), style.secondaryAccent.opacity(0.55)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                    : LinearGradient(
                                        colors: [Color.white.opacity(0.10), Color.white.opacity(0.08)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                            )
                            .frame(maxWidth: .infinity)
                            .frame(height: barHeight)
                            .accessibilityHidden(true)
                    }
                }
                .frame(height: 76, alignment: .bottom)
            }
            .padding(14)
            .background(ThemeVisuals.panelFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(ThemeVisuals.panelStroke, lineWidth: 1)
            )

            HStack(spacing: 8) {
                ForEach(providerRows, id: \.label) { row in
                    HStack(spacing: 6) {
                        Circle()
                            .fill(row.color)
                            .frame(width: 7, height: 7)
                        Text(row.label)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ThemeVisuals.textPrimary)
                        Text(row.utilizationPercent.map { "\($0)%" } ?? "idle")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(ThemeVisuals.textSecondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(ThemeVisuals.panelFill, in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(row.color.opacity(0.32), lineWidth: 1)
                    )
                }
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: - 3. Model Clash

    private var modelClashBody: some View {
        let models = Array(payload.topModels.prefix(4))
        let maxShare = max(1, models.map(\.sharePercent).max() ?? 100)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("MODEL LEADERBOARD")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(1.0)
                        .foregroundStyle(ThemeVisuals.textMuted)
                    Text(models.first?.name ?? "No Models Yet")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(ThemeVisuals.textPrimary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text("\(Formatting.tokens(payload.totalTokens)) total")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(ThemeVisuals.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(ThemeVisuals.panelFill, in: Capsule())
            }

            if models.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "cpu")
                        .foregroundStyle(ThemeVisuals.textMuted)
                    Text("No model breakdown recorded for this period yet.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ThemeVisuals.textSecondary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ThemeVisuals.panelFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                VStack(spacing: 11) {
                    ForEach(Array(models.enumerated()), id: \.element.id) { idx, model in
                        let barColor = ThemeVisuals.providerColor(for: model.provider)
                        let fraction = Double(model.sharePercent) / Double(maxShare)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 7) {
                                Text("#\(idx + 1)")
                                    .font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(idx == 0 ? barColor : ThemeVisuals.textMuted)
                                    .frame(width: 20, alignment: .leading)

                                Text(model.name)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(ThemeVisuals.textPrimary)
                                    .lineLimit(1)

                                Spacer(minLength: 6)

                                Text("\(model.sharePercent)%")
                                    .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                                    .foregroundStyle(barColor)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(barColor.opacity(0.16), in: Capsule())

                                Text("\(model.cacheHitPercent)% cache")
                                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                                    .foregroundStyle(ThemeVisuals.textSecondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(Color.white.opacity(0.07), in: Capsule())
                            }

                            HStack(spacing: 10) {
                                FixedBar(
                                    fraction: fraction,
                                    width: innerWidth - 96,
                                    height: 7,
                                    color: barColor
                                )
                                Text(Formatting.tokens(model.tokens))
                                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                                    .foregroundStyle(ThemeVisuals.textSecondary)
                                    .frame(width: 58, alignment: .trailing)
                            }
                        }
                    }
                }
                .padding(14)
                .background(ThemeVisuals.panelFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(ThemeVisuals.panelStroke, lineWidth: 1)
                )
            }
        }
    }

    // MARK: - 4. Efficiency Score

    private var efficiencyScoreBody: some View {
        let clampedScore = max(0, min(100, payload.efficiencyScore))
        let ringColor = ThemeVisuals.scoreColor(for: clampedScore)
        let progress = Double(clampedScore) / 100.0

        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 22) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.10), lineWidth: 12)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(
                            AngularGradient(
                                colors: [ringColor.opacity(0.55), ringColor, ringColor],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 12, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))

                    VStack(spacing: 1) {
                        Text("\(clampedScore)")
                            .font(.system(size: 36, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(ThemeVisuals.textPrimary)
                        Text("OUT OF 100")
                            .font(.system(size: 9, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(ThemeVisuals.textMuted)
                    }
                }
                .frame(width: 126, height: 126)

                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("CACHE HIT RATE")
                                .font(.system(size: 10, weight: .semibold))
                                .tracking(0.8)
                                .foregroundStyle(ThemeVisuals.textMuted)
                            Spacer()
                            Text("\(payload.cacheHitPercent)%")
                                .font(.system(size: 14, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(ThemeVisuals.chatgptColor)
                        }
                        FixedBar(
                            fraction: Double(max(0, min(100, payload.cacheHitPercent))) / 100.0,
                            width: innerWidth - 176,
                            height: 7,
                            color: ThemeVisuals.chatgptColor
                        )
                    }

                    HStack(spacing: 10) {
                        efficiencyMetricChip(
                            title: "VOLUME",
                            value: Formatting.tokens(payload.totalTokens)
                        )
                        efficiencyMetricChip(
                            title: "CADENCE",
                            value: "\(payload.activeDays)d / \(payload.sessions) sess"
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            .background(ThemeVisuals.panelFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(ThemeVisuals.panelStroke, lineWidth: 1)
            )

            insightCallout(text: payload.insightHighlight, accent: ringColor)
        }
    }

    // MARK: - Shared Card Subcomponents

    private func miniStatTile(label: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(ThemeVisuals.textMuted)
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(ThemeVisuals.textPrimary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(minWidth: 88, alignment: .leading)
        .background(ThemeVisuals.panelFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(accent.opacity(0.28), lineWidth: 1)
        )
    }

    private func efficiencyMetricChip(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.7)
                .foregroundStyle(ThemeVisuals.textMuted)
            Text(value)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(ThemeVisuals.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func insightCallout(text: String, accent: Color) -> some View {
        let displayText = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Consistent multi-model workflow tracked with UsageMeter."
            : text

        return HStack(alignment: .top, spacing: 9) {
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(accent)
                .padding(.top, 1)
            Text(displayText)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(ThemeVisuals.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(accent.opacity(0.28), lineWidth: 1)
        )
    }

    // MARK: - Provider & Sparkline Helpers

    private struct ProviderRow {
        let label: String
        let utilizationPercent: Int?
        let color: Color
    }

    private func resolvedProviderRows() -> [ProviderRow] {
        [
            ProviderRow(
                label: "Claude",
                utilizationPercent: providerUtilization(matching: ["claude"]),
                color: ThemeVisuals.claudeColor
            ),
            ProviderRow(
                label: "ChatGPT",
                utilizationPercent: providerUtilization(matching: ["chatgpt", "openai", "codex"]),
                color: ThemeVisuals.chatgptColor
            ),
            ProviderRow(
                label: "AGY",
                utilizationPercent: providerUtilization(matching: ["antigravity", "agy"]),
                color: ThemeVisuals.agyColor
            )
        ]
    }

    private func providerUtilization(matching keys: [String]) -> Int? {
        for (rawKey, value) in payload.providers {
            let lower = rawKey.lowercased()
            if keys.contains(where: { lower == $0 || lower.contains($0) }) {
                return max(0, min(100, value))
            }
        }
        return nil
    }

    private func normalizedSparkline(_ values: [Int], count: Int) -> [Int] {
        if values.count >= count {
            return Array(values.suffix(count))
        }
        return Array(repeating: 0, count: count - values.count) + values
    }
}

/// Fixed-width progress bar safe for `ImageRenderer` (avoids `GeometryReader`).
private struct FixedBar: View {
    let fraction: Double
    let width: CGFloat
    let height: CGFloat
    let color: Color

    var body: some View {
        let clamped = max(0, min(1, fraction))
        let fillWidth = clamped > 0 ? max(height, width * CGFloat(clamped)) : 0

        ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.white.opacity(0.10))
                .frame(width: width, height: height)
            if fillWidth > 0 {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [color, color.opacity(0.75)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: fillWidth, height: height)
            }
        }
        .frame(width: width, height: height, alignment: .leading)
    }
}
