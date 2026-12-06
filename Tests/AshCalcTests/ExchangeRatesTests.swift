import AshCalc
import Foundation
import Testing

@Suite struct ExchangeRatesTests {
    private final class Feed: URLProtocol, @unchecked Sendable {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            let etag = "\"fixture\""
            let date = "Fri, 04 Dec 2026 14:00:00 GMT"
            let conditional = request.value(forHTTPHeaderField: "If-None-Match") == etag
                && request.value(forHTTPHeaderField: "If-Modified-Since") == date
            guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: conditional ? 304 : 200,
                httpVersion: "HTTP/1.1", headerFields: ["ETag": etag, "Last-Modified": date]) else { return }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            if !conditional { client?.urlProtocol(self, didLoad: Data(ExchangeRates.bundledFallbackXML.utf8)) }
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    @Test func conditionalRequestPreservesFeedOn304() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Feed.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let rates = ExchangeRates(cache: dir.appending(path: "rates.xml"))
        #expect(await rates.refresh(session: session) == ExchangeRates.bundledFallbackXML)
        let stamp = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: stamp], ofItemAtPath: rates.cache.path)
        #expect(await rates.refresh(session: session) == ExchangeRates.bundledFallbackXML)
        #expect(try rates.cache.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == stamp)
    }

    @Test func fridayFeedCoversTheWeekend() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let rates = ExchangeRates(cache: url)
        let dates = ISO8601DateFormatter()
        let friday = try #require(dates.date(from: "2026-12-04T15:00:00Z"))
        try Data("<Cube time='2026-12-04'/>".utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: friday], ofItemAtPath: url.path)
        #expect(!rates.isStale(now: friday.addingTimeInterval(86400)))
        #expect(!rates.isStale(now: friday.addingTimeInterval(2 * 86400)))
        #expect(rates.isStale(now: friday.addingTimeInterval(3 * 86400)))
    }
}
