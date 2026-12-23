import SwiftUI
import UsageMeterKit

/// MCP servers and skills, which take up context in every session.
struct SetupSection: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        content.task { await model.refreshConfigAudit() }
    }

    @ViewBuilder
    private var content: some View {
        if let audit = model.configAudit {
            if audit.hasFindings {
                configAuditCard(audit)
            } else {
                EmptyCard(icon: "checkmark.shield", title: "No MCP servers or skills found",
                          text: "UsageMeter looks for MCP server names and skill counts in the Claude, Codex, and AGY settings on this Mac.")
            }
        } else {
            ProgressView("Checking your setup…").frame(maxWidth: .infinity, minHeight: 200).card()
        }
    }

    private func configAuditCard(_ audit: ConfigAuditReport) -> some View {
        let servers = audit.mcpServers
        let dupes = Set(audit.duplicateMCPNames)
        let skills = audit.skillDirectories
        let overheads = model.visibleProviders.map { ($0, audit.estimatedOverheadTokens(for: $0)) }.filter { $0.1 > 0 }

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("MCP servers and skills").font(.title3.bold())
                    Text("Their descriptions take up room in each session. These are rough upper limits; tools that load on demand use less.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    ForEach(overheads, id: \.0) { provider, tokens in
                        Text("\(provider.displayName): up to \(Formatting.tokens(tokens)) per session")
                            .font(.caption.weight(.medium)).monospacedDigit()
                    }
                }
            }

            if !servers.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("MCP Servers (\(servers.count))")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 8)], alignment: .leading, spacing: 6) {
                        ForEach(servers) { server in
                            let isDupe = dupes.contains(server.name.lowercased())
                            HStack(spacing: 6) {
                                Circle().fill(Theme.providerColor(server.source)).frame(width: 7, height: 7)
                                Text(server.name).font(.caption.weight(.medium)).lineLimit(1)
                                Spacer(minLength: 2)
                                if isDupe {
                                    Text("also elsewhere").font(.caption2).foregroundStyle(.secondary)
                                }
                                Text(server.source.displayName).font(.caption2).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(Color(nsColor: .windowBackgroundColor).opacity(0.55),
                                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                    }
                }
            }

            if !skills.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Installed Skills (\(skills.reduce(0) { $0 + $1.count }))")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 8)], alignment: .leading, spacing: 4) {
                        ForEach(skills) { dir in
                            Text("\(dir.label): \(dir.count)")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .card()
    }
}
