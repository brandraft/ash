import Foundation

public struct ExchangeRates: Sendable {
    public static let bundledFallbackXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <gesmes:Envelope xmlns:gesmes="http://www.gesmes.org/xml/2002-08-01" xmlns="http://www.ecb.int/vocabulary/2002-08-01/eurofxref">
    <gesmes:subject>Reference rates</gesmes:subject>
    <gesmes:Sender>
    <gesmes:name>European Central Bank</gesmes:name>
    </gesmes:Sender>
    <Cube>
    <Cube time='2026-12-04'>
    <Cube currency='USD' rate='1.0801'/>
    <Cube currency='JPY' rate='173.95'/>
    <Cube currency='CZK' rate='24.398'/>
    <Cube currency='DKK' rate='7.4731'/>
    <Cube currency='GBP' rate='0.83413'/>
    <Cube currency='HUF' rate='369.65'/>
    <Cube currency='PLN' rate='4.4490'/>
    <Cube currency='RON' rate='5.3496'/>
    <Cube currency='SEK' rate='11.2360'/>
    <Cube currency='CHF' rate='0.9223'/>
    <Cube currency='ISK' rate='137.00'/>
    <Cube currency='NOK' rate='10.7485'/>
    <Cube currency='TRY' rate='55.0820'/>
    <Cube currency='AUD' rate='1.6444'/>
    <Cube currency='BRL' rate='6.1604'/>
    <Cube currency='CAD' rate='1.5412'/>
    <Cube currency='CNY' rate='7.2049'/>
    <Cube currency='HKD' rate='8.4613'/>
    <Cube currency='IDR' rate='19880.54'/>
    <Cube currency='ILS' rate='3.5488'/>
    <Cube currency='INR' rate='100.4270'/>
    <Cube currency='KRW' rate='1425.57'/>
    <Cube currency='MXN' rate='21.3902'/>
    <Cube currency='MYR' rate='4.5235'/>
    <Cube currency='NZD' rate='2.0117'/>
    <Cube currency='PHP' rate='69.213'/>
    <Cube currency='SGD' rate='1.4002'/>
    <Cube currency='THB' rate='36.783'/>
    <Cube currency='ZAR' rate='18.8890'/>
    </Cube>
    </Cube>
    </gesmes:Envelope>
    """
    public let cache: URL
    public init(cache: URL) { self.cache = cache }
    public func cached() -> String? { try? String(contentsOf: cache, encoding: .utf8) }

    private struct Metadata: Codable {
        let etag: String?
        let modified: String?
        let checked: Date
    }
    private var metadataURL: URL { cache.appendingPathExtension("http") }
    private var metadata: Metadata? {
        guard let data = try? Data(contentsOf: metadataURL) else { return nil }
        return try? JSONDecoder().decode(Metadata.self, from: data)
    }

    public func isStale(now: Date = .now) -> Bool {
        guard let modified = try? cache.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return true }
        if now.timeIntervalSince(metadata?.checked ?? modified) <= 43200 { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .gmt
        let weekday = calendar.component(.weekday, from: now)
        if weekday == 7 || weekday == 1, let friday = calendar.date(byAdding: .day, value: weekday == 7 ? -1 : -2, to: now),
           let xml = cached() {
            let ymd = calendar.dateComponents([.year, .month, .day], from: friday)
            let date = String(format: "%04d-%02d-%02d", ymd.year ?? 0, ymd.month ?? 0, ymd.day ?? 0)
            if xml.contains("time='\(date)'") || xml.contains("time=\"\(date)\"") { return false }
        }
        return true
    }

    public func refresh(session: URLSession = .shared) async -> String? {
        guard let feed = URL(string: "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml") else { return nil }
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        let old = cached() == nil ? nil : metadata
        request.setValue(old?.etag, forHTTPHeaderField: "If-None-Match")
        request.setValue(old?.modified, forHTTPHeaderField: "If-Modified-Since")
        guard let (data, response) = try? await session.data(for: request), let http = response as? HTTPURLResponse else { return nil }
        let xml: String
        if http.statusCode == 304, let saved = cached() { xml = saved }
        else if http.statusCode == 200, let fresh = String(data: data, encoding: .utf8), Self.parse(fresh)["USD"] != nil {
            do {
                try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: cache, options: .atomic)
            } catch { return nil }
            xml = fresh
        } else { return nil }
        let headers = Metadata(etag: http.value(forHTTPHeaderField: "ETag") ?? (http.statusCode == 304 ? old?.etag : nil),
                               modified: http.value(forHTTPHeaderField: "Last-Modified") ?? (http.statusCode == 304 ? old?.modified : nil),
                               checked: .now)
        try? JSONEncoder().encode(headers).write(to: metadataURL, options: .atomic)
        return xml
    }

    static func parse(_ xml: String) -> [String: Decimal] {
        var rates: [String: Decimal] = [:]
        for match in xml.matches(of: /<Cube\s+currency=['"]([A-Z]{3})['"]\s+rate=['"]([0-9]+(?:\.[0-9]+)?)['"]\s*\/?>/) {
            if let rate = Decimal(string: String(match.2)), rate > 0 { rates[String(match.1)] = rate }
        }
        guard !rates.isEmpty else { return [:] }
        rates["EUR"] = 1
        rates["BGN"] = rates["BGN"] ?? 1.95583
        if let usd = rates["USD"] {
            let pegs: [String: Decimal] = ["AED":3.6725, "SAR":3.75, "QAR":3.64, "BHD":0.376, "OMR":0.3845, "JOD":0.709]
            for (code, peg) in pegs { rates[code] = usd * peg }
        }
        return rates
    }
}
