#if !APPSTORE
import Foundation
import WebKit

/// Versions up to 1.3 signed in to claude.ai in an embedded browser. That sign-in
/// is no longer used, so its session is erased once after updating.
@MainActor
enum LegacySessionCleanup {
    private static let doneKey = "migration.removedClaudeWebSession.v1"
    private static let storeIdentifier = UUID(uuidString: "F1A2B3C4-D5E6-4789-9012-3456789ABCDE")!

    static func runOnce(defaults: UserDefaults = .standard) async {
        guard !defaults.bool(forKey: doneKey) else { return }
        // WebKit's static data store calls crash until a data store has been created.
        _ = WKWebsiteDataStore.nonPersistent()
        if await WKWebsiteDataStore.allDataStoreIdentifiers.contains(storeIdentifier) {
            do { try await WKWebsiteDataStore.remove(forIdentifier: storeIdentifier) } catch { return }  // retry next launch
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("UsageMeter", isDirectory: true)
        for name in ["account_capture.json", "account_discovery.json", "account_endpoint.json"] {
            if let file = support?.appendingPathComponent(name) { try? FileManager.default.removeItem(at: file) }
        }
        defaults.removeObject(forKey: "accountLoginEmail")
        defaults.set(true, forKey: doneKey)
    }
}
#endif
