import UIKit
import XCTest
@testable import BestWishes

/// "New picture" on an existing word asks the server for a new picture and the board shows it,
/// even when this device had a caregiver photo or an older cached copy for that word.
@MainActor
final class RegeneratePictureTests: XCTestCase {
    private var session: URLSession!
    private var root: URL!

    override func setUpWithError() throws {
        ConditionalURLProtocol.reset()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ConditionalURLProtocol.self]
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 4
        session = URLSession(configuration: config)
        root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-regen-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() {
        session.invalidateAndCancel()
        ConditionalURLProtocol.reset()
        try? FileManager.default.removeItem(at: root)
    }

    private func solidPNG(_ color: UIColor) -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).pngData { ctx in
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
    }

    func testNewPictureReplacesTheOldOneOnDisk() async throws {
        let newPicture = solidPNG(.blue)
        ConditionalURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST", path == "/v1/cards/juice/image" {
                let body = #"{"word":"juice","slug":"juice","image_url":"/assets/juice/image.png","audio_url":"/assets/juice/audio.mp3"}"#
                return .init(status: 200, headers: ["Content-Type": "application/json"], body: Data(body.utf8))
            }
            if path == "/assets/juice/image.png" {
                return .init(status: 200, headers: ["ETag": "\"v2\""], body: newPicture)
            }
            if path == "/assets/juice/audio.mp3" {
                return .init(status: 200, headers: ["ETag": "\"a1\""], body: Data("mp3".utf8))
            }
            return .init(status: 404)
        }
        let cache = AssetCache(root: root)
        XCTAssertTrue(cache.saveLocalImage(UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { ctx in
            UIColor.red.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }, for: "juice"))
        XCTAssertTrue(cache.isLocalImage("juice"))

        let store = CardStore(api: APIClient(baseURL: URL(string: "https://hopes.test")!, session: session),
                              cache: cache, player: SpeechPlayer())
        let ok = await store.regeneratePicture(for: "juice")

        XCTAssertTrue(ok)
        XCTAssertTrue(ConditionalURLProtocol.requests.contains { $0.httpMethod == "POST" && $0.url?.path == "/v1/cards/juice/image" })
        XCTAssertFalse(cache.isLocalImage("juice"), "the server picture replaces the on-device photo")
        XCTAssertEqual(try Data(contentsOf: cache.imageURL(for: "juice")), newPicture)
        XCTAssertNil(store.errorMessage)
    }

    func testServerRefusalKeepsTheOldPicture() async throws {
        ConditionalURLProtocol.handler = { _ in .init(status: 429, body: Data(#"{"detail":"Wait a moment"}"#.utf8)) }
        let cache = AssetCache(root: root)
        XCTAssertTrue(cache.saveLocalImage(UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { ctx in
            UIColor.red.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }, for: "juice"))
        let before = try Data(contentsOf: cache.imageURL(for: "juice"))

        let store = CardStore(api: APIClient(baseURL: URL(string: "https://hopes.test")!, session: session),
                              cache: cache, player: SpeechPlayer())
        let ok = await store.regeneratePicture(for: "juice")

        XCTAssertFalse(ok)
        XCTAssertNotNil(store.errorMessage)
        XCTAssertTrue(cache.isLocalImage("juice"))
        XCTAssertEqual(try Data(contentsOf: cache.imageURL(for: "juice")), before)
    }


    func testRestorePicturePutsAPreviousOneBack() async throws {
        let historic = solidPNG(.green)
        ConditionalURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST", path == "/v1/cards/juice/image" {
                let body = #"{"word":"juice","slug":"juice","image_url":"/assets/juice/image.png","audio_url":"/assets/juice/audio.mp3"}"#
                return .init(status: 200, headers: ["Content-Type": "application/json"], body: Data(body.utf8))
            }
            if path == "/assets/juice/image.png" {
                return .init(status: 200, headers: ["ETag": "\"v-hist\""], body: historic)
            }
            if path == "/assets/juice/audio.mp3" {
                return .init(status: 200, headers: ["ETag": "\"a1\""], body: Data("mp3".utf8))
            }
            return .init(status: 404)
        }
        let cache = AssetCache(root: root)
        XCTAssertTrue(cache.saveLocalImage(UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { ctx in
            UIColor.red.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }, for: "juice"))

        let store = CardStore(api: APIClient(baseURL: URL(string: "https://hopes.test")!, session: session),
                              cache: cache, player: SpeechPlayer())
        let ok = await store.restorePicture(for: "juice", revision: 1)

        XCTAssertTrue(ok)
        let posted = try XCTUnwrap(ConditionalURLProtocol.requests.first {
            $0.httpMethod == "POST" && $0.url?.path == "/v1/cards/juice/image"
        })
        let body = Self.requestBody(posted)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["restore"] as? Int, 1)
        XCTAssertNil(json["hint"])
        XCTAssertFalse(cache.isLocalImage("juice"), "the restored server picture replaces the on-device copy")
        XCTAssertEqual(try Data(contentsOf: cache.imageURL(for: "juice")), historic)
        XCTAssertNil(store.errorMessage)
    }

    func testPicturesResponseListsHistoryThenCurrent() throws {
        let data = Data(#"{"slug":"juice","pictures":[{"revision":1,"url":"/assets/juice/history/001.png","current":false},{"revision":2,"url":"/assets/juice/image.png","current":true}],"count":2}"#.utf8)
        let decoded = try JSONDecoder().decode(PicturesResponse.self, from: data)
        XCTAssertEqual(decoded.pictures.map(\.revision), [1, 2])
        XCTAssertEqual(decoded.pictures.map(\.current), [false, true])
        XCTAssertEqual(decoded.pictures[0].url, "/assets/juice/history/001.png")
    }

    private static func requestBody(_ request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: 1024)
        defer { buf.deallocate() }
        while stream.hasBytesAvailable {
            let n = stream.read(buf, maxLength: 1024)
            if n > 0 { data.append(buf, count: n) } else { break }
        }
        return data
    }
}
