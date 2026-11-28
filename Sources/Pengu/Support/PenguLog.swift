import Foundation

/// Appends a timestamped line to ~/Library/Logs/Pengu/pengu.log (directory 0700, file rotated at 1 MB).
enum PenguLog {
    static func write(_ message: String) {
        let fm = FileManager.default
        let dir = fm.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs/Pengu")
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = dir.appendingPathComponent("pengu.log")
        let stamp = ISO8601DateFormatter().string(from: Date())
        let clean = message.unicodeScalars.map { ($0.value < 0x20 || $0.value == 0x7F) ? "?" : String($0) }.joined()
        guard let data = "\(stamp) \(clean)\n".data(using: .utf8) else { return }
        if let attrs = try? fm.attributesOfItem(atPath: file.path), (attrs[.size] as? Int ?? 0) > 1_048_576 {
            try? fm.removeItem(at: file)
        }
        if let h = try? FileHandle(forWritingTo: file) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else {
            fm.createFile(atPath: file.path, contents: data, attributes: [.posixPermissions: 0o600])
        }
    }
}
