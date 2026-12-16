#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import Foundation

public enum Trash {
    public struct Failure: Error, CustomStringConvertible {
        public var description: String
    }

    /// Moves `path` to the Trash: Finder's on macOS, the freedesktop.org trash (`~/.local/share/Trash`)
    /// on Linux, so it can be restored from the file manager. Returns where it went.
    @discardableResult
    public static func move(_ path: String) throws -> String {
        #if os(macOS)
        var result: NSURL?
        try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &result)
        return result?.path ?? path
        #else
        let home = ProcessInfo.processInfo.environment["XDG_DATA_HOME"]
            ?? (FileManager.default.homeDirectoryForCurrentUser.path + "/.local/share")
        let files = home + "/Trash/files", info = home + "/Trash/info"
        try FileManager.default.createDirectory(atPath: files, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: info, withIntermediateDirectories: true)
        let base = (path as NSString).lastPathComponent
        var name = base
        var n = 1
        while FileManager.default.fileExists(atPath: files + "/" + name) || FileManager.default.fileExists(atPath: info + "/" + name + ".trashinfo") {
            n += 1
            name = "\(base).\(n)"
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        let record = "[Trash Info]\nPath=\(encoded)\nDeletionDate=\(formatter.string(from: Date()))\n"
        try record.write(toFile: info + "/" + name + ".trashinfo", atomically: true, encoding: .utf8)
        if rename(path, files + "/" + name) != 0 {
            let code = errno
            try? FileManager.default.removeItem(atPath: info + "/" + name + ".trashinfo")
            throw Failure(description: code == EXDEV
                ? "\(path) is on another drive than the Trash; use --delete to remove it permanently"
                : "couldn't move \(path) to the Trash: \(String(cString: strerror(code)))")
        }
        return files + "/" + name
        #endif
    }

    public static func delete(_ path: String) throws {
        try FileManager.default.removeItem(atPath: path)
    }
}
