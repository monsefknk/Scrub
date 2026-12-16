#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import Foundation
import ScrubKit

let version = "0.1.0"
let usage = """
scrub \(version) — find and clear stale build output (node_modules, target, .build, DerivedData, venvs…)

USAGE: scrub [folder …] [options]

  Scans the given folders (default: your home folder) and lists build output in projects
  you haven't touched lately, biggest first. Nothing is removed unless you pass --clean.

OPTIONS:
  --older-than <age>   Only projects untouched for this long: 30d, 2w, 6m, 1y (default: 30d)
  --all                Ignore age: list every build folder found
  --only <list>        Limit to ecosystems, comma-separated: \(Set(Rules.all.map(\.ecosystem)).sorted().joined(separator: ","))\(isMac ? ",xcode" : "")
  --clean              Move the listed folders to the Trash (asks first)
  --delete             With --clean: delete permanently instead of using the Trash
  --yes                With --clean: don't ask for confirmation
  --json               Print the findings as JSON
  --depth <n>          How deep to search (default: 12)
  -h, --help           Show this help
  --version            Show the version
"""

var isMac: Bool {
    #if os(macOS)
    return true
    #else
    return false
    #endif
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("scrub: \(message)\n".utf8))
    exit(2)
}

// MARK: Arguments

var roots: [String] = []
var age: TimeInterval = 30 * 86_400
var clean = false, permanent = false, yes = false, json = false
var only: Set<String>?
var depth = 12
var args = CommandLine.arguments.dropFirst()
while let a = args.popFirst() {
    switch a {
    case "-h", "--help": print(usage); exit(0)
    case "--version": print(version); exit(0)
    case "--all": age = 0
    case "--older-than":
        guard let v = args.popFirst(), let t = Format.age(v) else { fail("--older-than needs an age like 30d, 2w, 6m") }
        age = t
    case "--only":
        guard let v = args.popFirst() else { fail("--only needs a list, e.g. node,rust") }
        only = Set(v.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
    case "--depth":
        guard let v = args.popFirst(), let n = Int(v), n > 0 else { fail("--depth needs a positive number") }
        depth = n
    case "--clean": clean = true
    case "--delete": permanent = true
    case "--yes", "-y": yes = true
    case "--json": json = true
    default:
        if a.hasPrefix("-") { fail("unknown option \(a) (see --help)") }
        roots.append(a)
    }
}
if permanent && !clean { fail("--delete only makes sense with --clean") }

let home = FileManager.default.homeDirectoryForCurrentUser.path
if roots.isEmpty { roots = [home] }
roots = roots.map { r in
    let expanded = (r as NSString).expandingTildeInPath
    let absolute = expanded.hasPrefix("/") ? expanded : FileManager.default.currentDirectoryPath + "/" + expanded
    return URL(fileURLWithPath: absolute).standardizedFileURL.path
}
for r in roots where !FileManager.default.fileExists(atPath: r) { fail("no such folder: \(r)") }

// MARK: Scan

let tty = isatty(STDOUT_FILENO) != 0 && !json
func style(_ s: String, _ code: String) -> String { tty ? "\u{1B}[\(code)m\(s)\u{1B}[0m" : s }
if tty { FileHandle.standardError.write(Data("Scanning \(roots.map { Format.path($0, home: home) }.joined(separator: ", "))…\r".utf8)) }

let started = Date()
var findings = Scanner(maxDepth: depth, ecosystems: only).scan(roots)

// Xcode keeps build products outside the project, in DerivedData. Include it when scanning the home folder.
#if os(macOS)
let derived = home + "/Library/Developer/Xcode/DerivedData"
if roots.contains(home) && (only == nil || only!.contains("xcode")),
   let entries = try? FileManager.default.contentsOfDirectory(atPath: derived) {
    for name in entries where name != "ModuleCache.noindex" && !name.hasPrefix(".") {
        let path = derived + "/" + name
        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        let modified = attrs?[.modificationDate] as? Date ?? Date()
        let project = name.split(separator: "-").dropLast().joined(separator: "-")
        findings.append(Finding(path: path, project: "Xcode: \(project.isEmpty ? name : project)", ecosystem: "xcode",
                                restore: "rebuilt by Xcode", bytes: Scanner.diskUsage(path), lastTouched: modified))
    }
}
#endif

let stale = Selection.stale(findings, olderThan: age)
let total = stale.reduce(Int64(0)) { $0 + $1.bytes }
let elapsed = Date().timeIntervalSince(started)
if tty { FileHandle.standardError.write(Data((String(repeating: " ", count: 60) + "\r").utf8)) }

// MARK: Report

if json {
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    enc.dateEncodingStrategy = .iso8601
    print(String(decoding: try! enc.encode(stale), as: UTF8.self))
    if !clean { exit(0) }
} else {
    let ageText = age == 0 ? "" : " untouched for \(Format.days(age))+"
    if stale.isEmpty {
        print("Nothing to scrub\(ageText.isEmpty ? "" : " in projects" + ageText). (\(findings.count) build folders checked in \(String(format: "%.1f", elapsed)) s)")
        exit(0)
    }
    let now = Date()
    for f in stale {
        let size = Format.bytes(f.bytes).leftPad(8)
        let kind = (f.ecosystem).padding(toLength: 9, withPad: " ", startingAt: 0)
        let idle = "idle " + Format.days(now.timeIntervalSince(f.lastTouched))
        let shown = f.ecosystem == "xcode" ? f.project : Format.path(f.path, home: home)
        print("\(style(size, "1"))  \(style(kind, "36"))  \(shown)  \(style(idle, "2"))")
    }
    print("")
    print(style("\(Format.bytes(total)) reclaimable", "1;32") + " in \(stale.count) folder\(stale.count == 1 ? "" : "s")\(ageText). "
          + style("(scanned in \(String(format: "%.1f", elapsed)) s)", "2"))
    if !clean {
        print("Run again with --clean to move them to the Trash. Every one can be rebuilt (npm install, cargo build, …).")
        exit(0)
    }
}

// MARK: Clean

if !yes {
    let verb = permanent ? "Permanently delete" : "Move"
    FileHandle.standardOutput.write(Data("\n\(verb) \(stale.count) folder\(stale.count == 1 ? "" : "s") (\(Format.bytes(total)))\(permanent ? "" : " to the Trash")? [y/N] ".utf8))
    guard let answer = readLine(), ["y", "yes"].contains(answer.lowercased()) else { print("Nothing changed."); exit(0) }
}
var freed: Int64 = 0
var failures = 0
for f in stale {
    do {
        if permanent { try Trash.delete(f.path) } else { try Trash.move(f.path) }
        freed += f.bytes
    } catch {
        failures += 1
        FileHandle.standardError.write(Data("scrub: \(error)\n".utf8))
    }
}
print("\(permanent ? "Deleted" : "Moved to the Trash"): \(Format.bytes(freed))\(failures > 0 ? " (\(failures) failed)" : "").")
exit(failures > 0 ? 1 : 0)

extension String {
    func leftPad(_ n: Int) -> String { count >= n ? self : String(repeating: " ", count: n - count) + self }
}
