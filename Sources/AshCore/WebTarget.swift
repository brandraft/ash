import Foundation

/// Recognizes text the user means as an address: `https://…`, `github.com/x`,
/// `example.dev`, `localhost:3000`, `192.168.1.1:8080`, `nas:5000`. Plain
/// words, file names (`main.py`, `README.md`) and anything with spaces are not.
public enum URLDetector {
    public static func url(for raw: String) -> URL? {
        let text = raw.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        let lower = text.lowercased()

        if let schemeEnd = lower.range(of: "://") {
            let scheme = lower[..<schemeEnd.lowerBound]
            guard ["http", "https"].contains(scheme), let url = URL(string: text), url.host() != nil
            else { return nil }
            return url
        }

        let hostPart = lower.prefix { $0 != "/" && $0 != "?" && $0 != "#" }
        let (host, port) = splitPort(hostPart)
        guard port.map({ !$0.isEmpty && $0.count <= 5 && isDigits($0) && Int($0)! <= 65535 }) ?? true else { return nil }

        // A machine on the network by its short name needs a port: `nas:5000`.
        let shortName = port != nil && !host.contains(".") && isLabel(host) && host.contains(where: \.isLetter)
        let local = host == "localhost" || isIPv4(host) || shortName
        guard local || isDomain(host) else { return nil }
        // Top-level domains that are also file extensions need more than a
        // bare name to count: `main.py` is a file, `www.example.md/x` is not.
        if let tld = host.split(separator: ".").last, fileExtensions.contains(tld),
           port == nil, lower.count == hostPart.count, !host.hasPrefix("www.") {
            return nil
        }
        // Hosts that live on a LAN or this machine rarely have TLS.
        return URL(string: (local ? "http://" : "https://") + text)
    }

    static func splitPort(_ s: Substring) -> (Substring, Substring?) {
        guard let colon = s.lastIndex(of: ":") else { return (s, nil) }
        return (s[..<colon], s[s.index(after: colon)...])
    }

    static func isIPv4(_ host: Substring) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { p in
            !p.isEmpty && p.count <= 3 && isDigits(p) && Int(p)! <= 255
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

    static func isDomain(_ host: Substring) -> Bool {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, let tld = labels.last, topLevelDomains.contains(tld) else { return false }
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
