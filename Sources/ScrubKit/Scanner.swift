#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import Foundation

/// One folder of disposable build output.
public struct Finding: Sendable, Equatable, Codable {
    public var path: String
    /// The project folder it belongs to.
    public var project: String
    public var ecosystem: String
    public var restore: String
    /// Allocated size on disk. Hard-linked files (pnpm, some caches) are counted once.
    public var bytes: Int64
    /// The newest modification time among the project's own files (build output and `.git` excluded).
    public var lastTouched: Date

    public init(path: String, project: String, ecosystem: String, restore: String, bytes: Int64, lastTouched: Date) {
        self.path = path
        self.project = project
        self.ecosystem = ecosystem
        self.restore = restore
        self.bytes = bytes
        self.lastTouched = lastTouched
    }
}

public struct Scanner {
    public var maxDepth: Int
    public var ecosystems: Set<String>?

    public init(maxDepth: Int = 12, ecosystems: Set<String>? = nil) {
        self.maxDepth = maxDepth
        self.ecosystems = ecosystems
    }

    /// Walks `roots`, returning every build-output folder found. It never descends into a match, so a
    /// node_modules inside a node_modules is counted once, as part of the outer one.
    public func scan(_ roots: [String]) -> [Finding] {
        var out: [Finding] = []
        for root in roots { walk(root, depth: 0, into: &out) }
        return out
    }

    private func walk(_ dir: String, depth: Int, into out: inout [Finding]) {
        guard depth <= maxDepth, let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return }
        let siblings = Set(names)
        var matchedNames: [(String, Rule)] = []
        var subdirs: [String] = []
        for name in names {
            let path = dir + "/" + name
            guard Self.isDirectory(path) else { continue }
            if let rule = Rules.match(folder: name, siblings: siblings, hasInside: { Self.exists(path + "/" + $0) }),
               ecosystems?.contains(rule.ecosystem) ?? true {
                matchedNames.append((name, rule))
            } else if !name.hasPrefix(".") && !Rules.neverDescend.contains(name) && !name.hasSuffix(".app") {
                // Hidden folders (~/.vscode, ~/.cursor, ~/.npm…) hold installed tools and caches whose
                // node_modules are *not* disposable, so they're never searched. Build output with a
                // dotted name (.build, .next) is still found above, because it's matched first.
                subdirs.append(path)
            }
        }
        if !matchedNames.isEmpty {
            let skip = Set(matchedNames.map(\.0))
            let touched = Self.lastTouched(dir, skipping: skip)
            for (name, rule) in matchedNames {
                let path = dir + "/" + name
                var seen = Set<FileID>()
                out.append(Finding(path: path, project: dir, ecosystem: rule.ecosystem, restore: rule.restore,
                                   bytes: Self.size(path, seen: &seen), lastTouched: touched))
            }
        }
        for sub in subdirs { walk(sub, depth: depth + 1, into: &out) }
    }

    // MARK: Filesystem helpers (POSIX, so they behave the same on macOS and Linux)

    struct FileID: Hashable { var dev: UInt64; var ino: UInt64 }

    /// Allocated bytes under `path` (hard links counted once).
    public static func diskUsage(_ path: String) -> Int64 {
        var seen = Set<FileID>()
        return size(path, seen: &seen)
    }

    /// `S_IFMT` and `mode_t` differ in width between Darwin and Glibc, so compare plain numbers.
    static func isDir(_ st: stat) -> Bool { (UInt32(st.st_mode) & 0o170000) == 0o040000 }

    static func isDirectory(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0 && isDir(st)
    }

    static func exists(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0
    }

    /// Allocated bytes under `path`, not following symlinks; files with several hard links count once.
    static func size(_ path: String, seen: inout Set<FileID>) -> Int64 {
        var st = stat()
        guard lstat(path, &st) == 0 else { return 0 }
        let allocated = Int64(st.st_blocks) * 512
        if !isDir(st) {
            if st.st_nlink > 1 {
                let id = FileID(dev: UInt64(truncatingIfNeeded: st.st_dev), ino: UInt64(truncatingIfNeeded: st.st_ino))
                if !seen.insert(id).inserted { return 0 }
            }
            return allocated
        }
        guard let d = opendir(path) else { return allocated }
        defer { closedir(d) }
        var total = allocated
        while let entry = readdir(d) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) }
            }
            if name == "." || name == ".." { continue }
            total += size(path + "/" + name, seen: &seen)
        }
        return total
    }

    /// Newest mtime of files up to three levels into the project, ignoring build output and VCS folders.
    /// Bounded, so a huge project can't stall the scan.
    static func lastTouched(_ project: String, skipping: Set<String>) -> Date {
        var newest: TimeInterval = 0
        var budget = 3000
        func visit(_ dir: String, depth: Int) {
            guard budget > 0, let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return }
            for name in names where budget > 0 {
                if depth == 0 && skipping.contains(name) { continue }
                if [".git", ".hg", ".svn", ".DS_Store", "node_modules", "__pycache__"].contains(name) { continue }
                budget -= 1
                let path = dir + "/" + name
                var st = stat()
                guard lstat(path, &st) == 0 else { continue }
                if Self.isDir(st) {
                    if depth < 2 { visit(path, depth: depth + 1) }
                } else {
                    newest = max(newest, Self.mtime(st))
                }
            }
        }
        visit(project, depth: 0)
        if newest == 0 {
            var st = stat()
            if lstat(project, &st) == 0 { newest = Self.mtime(st) }
        }
        return Date(timeIntervalSince1970: newest)
    }

    static func mtime(_ st: stat) -> TimeInterval {
        #if canImport(Darwin)
        return TimeInterval(st.st_mtimespec.tv_sec)
        #else
        return TimeInterval(st.st_mtim.tv_sec)
        #endif
    }
}

/// Picks what to report: old enough, sorted biggest first.
public enum Selection {
    public static func stale(_ findings: [Finding], olderThan age: TimeInterval, now: Date = Date()) -> [Finding] {
        findings.filter { now.timeIntervalSince($0.lastTouched) >= age }.sorted { $0.bytes > $1.bytes }
    }
}
