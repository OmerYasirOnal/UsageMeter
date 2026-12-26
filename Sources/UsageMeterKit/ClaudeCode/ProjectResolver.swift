import Foundation

/// Turns the folder names in the providers' logs into projects. Worktrees and
/// subfolders count toward the repository they belong to, and throwaway folders
/// share one entry.
///
/// Claude Code's folder names replace every character outside A-Z and 0-9 with
/// `-`, so the original path is recovered by walking the real folders from the
/// home directory. Only folder names are read, and never inside folders macOS
/// protects with a permission dialog.
public final class ProjectResolver: @unchecked Sendable {
    private static let protected: Set<String> = ["Library", "Documents", "Desktop", "Downloads", "Movies", "Music", "Pictures"]

    private let home: URL
    private let fileManager: FileManager
    private let lock = NSLock()
    private var cache: [String: ProjectRef] = [:]
    private var listings: [String: [String]] = [:]
    private var listedAt = Date.distantPast

    private let clock: () -> Date

    public init(home: URL, fileManager: FileManager = .default, clock: @escaping () -> Date = { Date() }) {
        self.clock = clock
        self.home = home.standardizedFileURL
        self.fileManager = fileManager
    }

    public func project(forPath path: String) -> ProjectRef {
        lock.withLock { cached("path:" + path) { resolve(path: path) } }
    }

    public func project(forSlug slug: String) -> ProjectRef {
        lock.withLock { cached("slug:" + slug) { resolve(slug: slug) } }
    }

    private func cached(_ key: String, _ make: () -> ProjectRef) -> ProjectRef {
        if let known = cache[key] { return known }
        // An unknown folder may be newer than what was listed before.
        let now = clock()
        if now.timeIntervalSince(listedAt) > 30 { listings = [:]; listedAt = now }
        let project = make()
        cache[key] = project
        return project
    }

    // MARK: - Paths

    private func resolve(path: String) -> ProjectRef {
        var path = path
        if let worktree = path.range(of: "/.claude/worktrees/") { path = String(path[..<worktree.lowerBound]) }
        if path.isEmpty { return ProjectRef(id: "unknown", name: "Unknown folder") }
        if Self.isTemporary(path: path) { return .temporary }
        let root = home.path
        guard path == root || path.hasPrefix(root + "/") else {
            return ProjectRef(id: path, name: (path as NSString).lastPathComponent)
        }
        let relative = path.dropFirst(root.count).split(separator: "/").map(String.init)
        guard let top = relative.first else { return .home }
        // The outermost repository on the way down, else the folder itself.
        if !Self.protected.contains(top) {
            for depth in 1...relative.count {
                let candidate = root + "/" + relative.prefix(depth).joined(separator: "/")
                if fileManager.fileExists(atPath: candidate + "/.git") { return Self.ref(candidate) }
            }
        }
        return Self.ref(root + "/" + relative.joined(separator: "/"))
    }

    private static func ref(_ path: String) -> ProjectRef {
        ProjectRef(id: path, name: (path as NSString).lastPathComponent.precomposedStringWithCanonicalMapping)
    }

    private static func isTemporary(path: String) -> Bool {
        ["/tmp", "/private/tmp", "/var/folders", "/private/var/folders"].contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    // MARK: - Slugs

    private func resolve(slug: String) -> ProjectRef {
        var slug = slug
        if let worktree = slug.range(of: "--claude-worktrees-") { slug = String(slug[..<worktree.lowerBound]) }
        let temporary = ["-tmp", "-private-tmp", "-var-folders", "-private-var-folders"]
        if temporary.contains(where: { slug == $0 || slug.hasPrefix($0 + "-") }) || slug.contains("-Claude-scratch-workspaces-") {
            return .temporary
        }
        let homeSlug = Self.slug(home.path)
        if slug == homeSlug { return .home }
        guard slug.hasPrefix(homeSlug + "-") else { return ProjectRef(id: slug, name: ProjectName.display(forSlug: slug)) }
        let rest = String(slug.dropFirst(homeSlug.count + 1))
        if let path = walk(home.path, rest, depth: 0) { return resolve(path: path) }
        // The folder is gone, or can't be listed: name it from what is left.
        let name = rest.hasPrefix("Projects-") ? String(rest.dropFirst("Projects-".count)) : rest
        return ProjectRef(id: slug, name: name)
    }

    /// The deepest real folder whose encoded path matches. When the end no longer
    /// exists, its closest repository still names the project.
    private func walk(_ directory: String, _ rest: String, depth: Int) -> String? {
        guard depth < 12 else { return nil }
        var partial: String?
        // Longest names first: "a-b" wins over "a" containing "b".
        for name in children(of: directory).sorted(by: { $0.count > $1.count }) {
            let encoded = Self.slug(name)
            let path = directory + "/" + name
            if rest == encoded { return path }
            guard rest.hasPrefix(encoded + "-") else { continue }
            if depth == 0, Self.protected.contains(name) { continue }
            if let found = walk(path, String(rest.dropFirst(encoded.count + 1)), depth: depth + 1) { return found }
            if partial == nil, fileManager.fileExists(atPath: path + "/.git") { partial = path }
        }
        return partial
    }

    private func children(of directory: String) -> [String] {
        if let known = listings[directory] { return known }
        let names = ((try? fileManager.contentsOfDirectory(atPath: directory)) ?? []).filter { name in
            var isDirectory: ObjCBool = false
            return fileManager.fileExists(atPath: directory + "/" + name, isDirectory: &isDirectory) && isDirectory.boolValue
        }
        listings[directory] = names
        return names
    }

    static func slug(_ text: String) -> String {
        String(text.precomposedStringWithCanonicalMapping.utf16.map { unit -> Character in
            let scalar = Unicode.Scalar(unit)
            guard let scalar, scalar.isASCII, CharacterSet.alphanumerics.contains(scalar) else { return "-" }
            return Character(scalar)
        })
    }
}
