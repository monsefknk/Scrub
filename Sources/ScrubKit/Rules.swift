/// A kind of disposable build output, recognised by its folder name *and* a marker file next to it, so
/// a folder that merely happens to be called `build` or `target` is never touched.
public struct Rule: Sendable, Equatable {
    public var ecosystem: String
    /// Folder name to look for.
    public var folder: String
    /// Any of these must exist in the parent folder (empty = the folder name alone is enough).
    public var markers: [String]
    /// A file that must exist *inside* the folder (for virtualenvs, which have no fixed name).
    public var inside: String?
    /// How to get it back, shown in the report.
    public var restore: String

    public init(_ ecosystem: String, _ folder: String, markers: [String] = [], inside: String? = nil, restore: String) {
        self.ecosystem = ecosystem
        self.folder = folder
        self.markers = markers
        self.inside = inside
        self.restore = restore
    }
}

public enum Rules {
    public static let all: [Rule] = [
        Rule("node", "node_modules", markers: ["package.json"], restore: "npm install"),
        Rule("node", ".next", markers: ["package.json"], restore: "next build"),
        Rule("node", ".nuxt", markers: ["package.json"], restore: "nuxt build"),
        Rule("node", ".svelte-kit", markers: ["package.json"], restore: "vite build"),
        Rule("node", ".parcel-cache", markers: ["package.json"], restore: "rebuilt automatically"),
        Rule("node", ".turbo", markers: ["package.json", "turbo.json"], restore: "rebuilt automatically"),
        Rule("rust", "target", markers: ["Cargo.toml"], restore: "cargo build"),
        Rule("java", "target", markers: ["pom.xml"], restore: "mvn package"),
        Rule("gradle", "build", markers: ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"], restore: "gradle build"),
        Rule("gradle", ".gradle", markers: ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"], restore: "gradle build"),
        Rule("swift", ".build", markers: ["Package.swift"], restore: "swift build"),
        Rule("cocoapods", "Pods", markers: ["Podfile"], restore: "pod install"),
        Rule("python", "__pycache__", restore: "rebuilt automatically"),
        Rule("python", ".pytest_cache", restore: "rebuilt automatically"),
        Rule("python", ".mypy_cache", restore: "rebuilt automatically"),
        Rule("python", ".ruff_cache", restore: "rebuilt automatically"),
        Rule("python", ".tox", markers: ["tox.ini", "pyproject.toml", "setup.py"], restore: "tox"),
        Rule("python", "*", inside: "pyvenv.cfg", restore: "python -m venv … && pip install -r …"),
        Rule("dart", ".dart_tool", markers: ["pubspec.yaml"], restore: "dart pub get"),
        Rule("zig", ".zig-cache", markers: ["build.zig"], restore: "zig build"),
        Rule("zig", "zig-cache", markers: ["build.zig"], restore: "zig build"),
        Rule("elixir", "_build", markers: ["mix.exs"], restore: "mix compile"),
        Rule("elixir", "deps", markers: ["mix.exs"], restore: "mix deps.get"),
        Rule("haskell", ".stack-work", markers: ["stack.yaml"], restore: "stack build"),
        Rule("elm", "elm-stuff", markers: ["elm.json"], restore: "elm make"),
        Rule("terraform", ".terraform", markers: [], inside: nil, restore: "terraform init"),
    ]

    /// Folders worth descending into while searching: not junk, not version control, not huge system trees.
    public static let neverDescend: Set<String> = [".git", ".hg", ".svn", "Library", ".Trash", ".cache", ".npm", ".cargo", ".rustup",
                                                   "Applications", "Pictures", "Music", "Movies", ".local", ".vscode", ".idea"]

    /// The rule a folder matches, given its name, its parent's entries and a way to test for a file inside it.
    public static func match(folder name: String, siblings: Set<String>, hasInside: (String) -> Bool) -> Rule? {
        for rule in all {
            if rule.folder != "*" && rule.folder != name { continue }
            if let inside = rule.inside, !hasInside(inside) { continue }
            if !rule.markers.isEmpty && !rule.markers.contains(where: siblings.contains) { continue }
            return rule
        }
        return nil
    }
}
