@testable import Diapason
import Foundation
import os
import Testing

/// Paging tests. They are in the JellyfinClient suite, so they run in sequence with the other stub users.
extension JellyfinClientTests {
    /// One request for a page: the StartIndex and the Limit, nil when the request has none.
    private struct PageRequest: Equatable {
        let start: Int?
        let limit: Int?
    }

    /// Serves a library of `count` songs in pages, and records each request.
    private func serveSongs(_ count: Int, withTotal: Bool = true) -> OSAllocatedUnfairLock<[PageRequest]> {
        let requests = OSAllocatedUnfairLock(initialState: [PageRequest]())
        StubURLProtocol.handler = { request in
            let items = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
            let start = items.first { $0.name == "StartIndex" }?.value.flatMap(Int.init)
            let limit = items.first { $0.name == "Limit" }?.value.flatMap(Int.init)
            requests.withLock { $0.append(PageRequest(start: start, limit: limit)) }
            let page = (0 ..< count).dropFirst(start ?? 0).prefix(limit ?? count)
            let songs = page.map { #"{"Id":"t\#($0)","Name":"Song \#($0)"}"# }.joined(separator: ",")
            let total = withTotal ? #","TotalRecordCount":\#(count)"# : ""

            return (200, Data(#"{"Items":[\#(songs)]\#(total)}"#.utf8))
        }

        return requests
    }

    @Test("a long list loads as a first page of 200, then pages of 500, in the order of the server")
    func longListLoadsInPages() async throws {
        let requests = serveSongs(1300)
        let tracks = try await client.tracks(in: .allSongs)
        #expect(tracks.map(\.id) == (0 ..< 1300).map { "t\($0)" })
        let sorted = requests.withLock { $0 }.sorted { ($0.start ?? 0) < ($1.start ?? 0) }
        #expect(sorted == [
            PageRequest(start: 0, limit: 200),
            PageRequest(start: 200, limit: 500),
            PageRequest(start: 700, limit: 500),
            PageRequest(start: 1200, limit: 500)
        ])
    }

    @Test("the first page of a long list comes before the full list")
    func firstPageComesFirst() async throws {
        _ = serveSongs(450)
        let first = OSAllocatedUnfairLock(initialState: [String]())
        let tracks = try await client.tracks(in: .allSongs) { page in
            first.withLock { $0 = page.map(\.id) }
        }
        #expect(first.withLock { $0 } == (0 ..< 200).map { "t\($0)" })
        #expect(tracks.count == 450)
    }

    @Test("a list that fits in the first page needs one request and no first-page call")
    func shortListIsOneRequest() async throws {
        let requests = serveSongs(200)
        let called = OSAllocatedUnfairLock(initialState: false)
        let tracks = try await client.tracks(in: .allSongs) { _ in called.withLock { $0 = true } }
        #expect(tracks.count == 200)
        #expect(requests.withLock { $0 } == [PageRequest(start: 0, limit: 200)])
        #expect(!called.withLock { $0 })
    }

    @Test("without a total from the server, a long list loads in one request without a limit")
    func longListWithoutTotal() async throws {
        let requests = serveSongs(300, withTotal: false)
        let tracks = try await client.tracks(in: .allSongs)
        #expect(tracks.count == 300)
        #expect(requests.withLock { $0 } == [PageRequest(start: 0, limit: 200), PageRequest(start: nil, limit: nil)])
    }
}
