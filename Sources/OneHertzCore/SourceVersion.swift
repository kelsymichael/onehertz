import CryptoKit
import Foundation

/// Content identity includes uncommitted edits, added files, and removed files.
public enum SourceVersion {
    public static func fingerprint(at root: URL) throws -> String {
        let manager = FileManager.default
        var names = ["Package.swift"]
        if manager.fileExists(atPath: root.appendingPathComponent("Package.resolved").path) {
            names.append("Package.resolved")
        }
        for directory in ["Sources", "script"] {
            guard let entries = manager.enumerator(atPath: root.appendingPathComponent(directory).path) else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            for case let name as String in entries {
                let relative = directory + "/" + name
                let values = try root.appendingPathComponent(relative).resourceValues(forKeys: [.isRegularFileKey])
                if values.isRegularFile == true { names.append(relative) }
            }
        }
        let manifest = try names.sorted().map { name in
            let bytes = try Data(contentsOf: root.appendingPathComponent(name))
            return hex(SHA256.hash(data: bytes)) + "  " + name + "\n"
        }.joined()
        return hex(SHA256.hash(data: Data(manifest.utf8)))
    }

    private static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}
