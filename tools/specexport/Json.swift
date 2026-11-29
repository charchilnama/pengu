import Foundation

// Minimal deterministic JSON writer: insertion-ordered objects, fixed float formatting (9 significant digits),
// arrays of scalars on one line, everything else indented. Non-finite numbers are counted and abort the export.

nonisolated(unsafe) var nonFiniteCount = 0

enum J {
    case null
    case bool(Bool)
    case int(Int)
    case num(Double)
    case str(String)
    case arr([J])
    case obj([(String, J)])

    static func n(_ v: CGFloat) -> J { .num(Double(v)) }
    static func nums(_ v: [Double]) -> J { .arr(v.map { .num($0) }) }
    static func strs(_ v: [String]) -> J { .arr(v.map { .str($0) }) }
    static func ints(_ v: [Int]) -> J { .arr(v.map { .int($0) }) }

    var isScalar: Bool {
        switch self { case .arr, .obj: return false; default: return true }
    }
}

enum JSONWriter {
    static func number(_ v: Double) -> String {
        guard v.isFinite else { nonFiniteCount += 1; return "null" }
        if v == 0 { return "0" }
        let s = String(format: "%.9g", v)
        return s == "-0" ? "0" : s
    }

    static func escape(_ s: String) -> String {
        var o = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": o += "\\\""
            case "\\": o += "\\\\"
            case "\n": o += "\\n"
            case "\r": o += "\\r"
            case "\t": o += "\\t"
            default:
                if u.value < 0x20 { o += String(format: "\\u%04x", u.value) } else { o.unicodeScalars.append(u) }
            }
        }
        return o + "\""
    }

    static func scalar(_ j: J) -> String {
        switch j {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .int(let i): return String(i)
        case .num(let d): return number(d)
        case .str(let s): return escape(s)
        default: return ""
        }
    }

    static func render(_ j: J, indent: Int = 0) -> String {
        let pad = String(repeating: "  ", count: indent + 1)
        let end = String(repeating: "  ", count: indent)
        switch j {
        case .arr(let a):
            if a.isEmpty { return "[]" }
            if a.allSatisfy({ $0.isScalar }) { return "[" + a.map(scalar).joined(separator: ",") + "]" }
            return "[\n" + a.map { pad + render($0, indent: indent + 1) }.joined(separator: ",\n") + "\n" + end + "]"
        case .obj(let o):
            if o.isEmpty { return "{}" }
            return "{\n" + o.map { pad + escape($0.0) + ": " + render($0.1, indent: indent + 1) }.joined(separator: ",\n") + "\n" + end + "}"
        default:
            return scalar(j)
        }
    }

    static func write(_ j: J, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((render(j) + "\n").utf8).write(to: url, options: .atomic)
    }
}
