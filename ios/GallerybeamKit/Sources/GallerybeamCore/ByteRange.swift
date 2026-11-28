import Foundation

/// Parses an HTTP `Range` header for a resource of `size` bytes.
public enum ByteRange {
    public enum Result: Equatable {
        /// No usable Range header: send the whole resource with 200.
        case full
        /// Send these bytes with 206.
        case partial(Range<Int>)
        /// Send 416.
        case unsatisfiable
    }

    /// Supports `bytes=a-b`, `bytes=a-` and `bytes=-n`. For multi-range
    /// requests only the first range is honoured. Malformed headers are
    /// ignored (RFC 9110 says a server may ignore Range).
    public static func parse(_ header: String?, size: Int) -> Result {
        guard let header = header?.trimmingCharacters(in: .whitespaces), !header.isEmpty else { return .full }
        let lower = header.lowercased()
        guard lower.hasPrefix("bytes=") else { return .full }
        let spec = lower.dropFirst("bytes=".count)
        guard let first = spec.split(separator: ",").first?.trimmingCharacters(in: .whitespaces) else { return .full }
        let parts = first.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return .full }
        let startText = parts[0].trimmingCharacters(in: .whitespaces)
        let endText = parts[1].trimmingCharacters(in: .whitespaces)

        if startText.isEmpty {
            // Suffix: last n bytes.
            guard let n = Int(endText), n >= 0 else { return .full }
            if n == 0 || size == 0 { return .unsatisfiable }
            let len = min(n, size)
            return .partial((size - len)..<size)
        }
        guard let start = Int(startText), start >= 0 else { return .full }
        if start >= size { return .unsatisfiable }
        var end = size - 1
        if !endText.isEmpty {
            guard let e = Int(endText), e >= 0 else { return .full }
            if e < start { return .full }
            end = min(e, size - 1)
        }
        return .partial(start..<(end + 1))
    }
}
