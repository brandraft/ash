import Foundation

/// Recognizes text the user means as an address: `https://…`, `github.com/x`,
/// `example.dev`, `localhost:3000`, `192.168.1.1:8080`, `nas:5000`. Plain
/// words, file names (`main.py`, `README.md`) and anything with spaces are not.
public enum URLDetector {
    public static func url(for raw: String) -> URL? {
        let text = raw.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        let scheme = text.range(of: "://")
        let address = scheme.map { text[$0.upperBound...] } ?? text[...]
        let authority = address.prefix { !"/?#".contains($0) }
        let hostPort = authority.split(separator: "@", omittingEmptySubsequences: false).last ?? authority
        let host: Substring
        let tail: Substring
        let ipv6 = hostPort.first == "["
        if ipv6 {
            guard let end = hostPort.firstIndex(of: "]") else { return nil }
            host = hostPort[hostPort.index(after: hostPort.startIndex)..<end]
            var parsed = in6_addr()
            guard inet_pton(AF_INET6, String(host), &parsed) == 1 else { return nil }
            tail = hostPort[hostPort.index(after: end)...]
        } else {
            host = hostPort.prefix { $0 != ":" }
            tail = hostPort[host.endIndex...]
        }
        guard !host.isEmpty else { return nil }
        if !tail.isEmpty {
            let port = tail.dropFirst()
            guard tail.first == ":", port.count <= 5, isDigits(port), UInt16(port) != nil else { return nil }
        }
        if let scheme {
            guard ["https", "http"].contains(text[..<scheme.lowerBound].lowercased()) else { return nil }
            return URLComponents(string: text)?.url
        }
        guard authority == hostPort else { return nil }
        let lowerHost = host.lowercased()
        let localDomain = [".local", ".localhost", ".internal", ".test"].contains(where: lowerHost.hasSuffix)
            && host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy(isLabel)
        let local = ipv6 || lowerHost == "localhost" || localDomain || isIPv4(host)
            || (!tail.isEmpty && isLabel(host) && host.contains(where: \.isLetter))
        guard let url = URLComponents(string: (local ? "http://" : "https://") + text)?.url else { return nil }
        if local { return url }
        guard let encoded = url.host()?.lowercased(), isDomain(encoded[...]) else { return nil }
        if let tld = encoded.split(separator: ".").last, fileExtensions.contains(tld),
           tail.isEmpty, authority.count == text.count, !encoded.hasPrefix("www.") { return nil }
        return url
    }

    static func isIPv4(_ host: Substring) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { p in
            !p.isEmpty && p.count <= 3 && isDigits(p) && UInt8(p) != nil
        }
    }

    /// ASCII 0-9 only. `Character.isNumber` is also true for `½` and `٣`,
    /// which `Int` cannot parse.
    static func isDigits(_ s: Substring) -> Bool {
        s.utf8.allSatisfy { (48...57).contains($0) }
    }

    /// Real country and brand domains (docs.rs, brew.sh, notion.so) stay
    /// addresses; only suffixes far more common as files are held back.
    static let fileExtensions: Set<Substring> = ["py", "md", "zip", "mov"]

    static func hasTLD(_ label: Substring) -> Bool {
        domainLabels.withUTF8Buffer { bytes in
            var lo = 0, hi = bytes.count
            while lo < hi {
                var start = lo + (hi - lo) / 2
                while start > lo && bytes[start - 1] != 10 { start -= 1 }
                var end = start
                while end < bytes.count && bytes[end] != 10 { end += 1 }
                let entry = bytes[start..<end]
                if entry.elementsEqual(label.utf8) { return true }
                if entry.lexicographicallyPrecedes(label.utf8) { lo = end + 1 }
                else { hi = start }
            }
            return false
        }
    }

    static func isDomain(_ host: Substring) -> Bool {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, let tld = labels.last, hasTLD(tld) else { return false }
        return labels.allSatisfy(isLabel)
    }

    static func isLabel(_ label: Substring) -> Bool {
        !label.isEmpty && label.count <= 63 && label.first != "-" && label.last != "-"
            && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
    }
}

/// A web search engine as a URL template with `%s` where the query goes.
public struct SearchEngine: Sendable, Equatable {
    public let name: String
    public let template: String

    public static let google = SearchEngine(name: "Google", template: "https://www.google.com/search?q=%s")

    public init(name: String, template: String) {
        self.name = name
        self.template = template
    }

    public func url(for query: String) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: template.replacingOccurrences(of: "%s", with: encoded))
    }
}
