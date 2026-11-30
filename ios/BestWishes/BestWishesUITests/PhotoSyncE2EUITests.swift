import XCTest

/// End to end: a photo taken on a parent's phone shows up on the child's iPad through sync.
/// Opt-in, so CI skips it. Run the two tests on two simulators, phone first:
///   TEST_RUNNER_HV_E2E_TOKEN=<write token> TEST_RUNNER_HV_E2E_SYNC_URL=<server>
///   TEST_RUNNER_HV_E2E_NS=<namespace> xcodebuild test ... -only-testing:.../testParentPhoneTakesAPhoto
/// Uses the drawn test camera (-MockCamera) and a test namespace: no real photos, no real boards.
final class PhotoSyncE2EUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private struct Config { let token: String; let url: URL; let namespace: String }

    private func config() throws -> Config {
        let env = ProcessInfo.processInfo.environment
        guard let token = env["HV_E2E_TOKEN"], !token.isEmpty,
              let raw = env["HV_E2E_SYNC_URL"], let url = URL(string: raw),
              let namespace = env["HV_E2E_NS"], !namespace.isEmpty else {
            throw XCTSkip("photo sync end-to-end runs only with HV_E2E_TOKEN, HV_E2E_SYNC_URL and HV_E2E_NS")
        }
        return Config(token: token, url: url, namespace: namespace)
    }

    private func launch(_ c: Config, extra: [String]) -> XCUIApplication {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-SyncToken", c.token, "-SyncNamespace", c.namespace,
                               "-SyncBaseURL", c.url.absoluteString, "-SyncPollSeconds", "2", "-SyncIdleSeconds", "1"] + extra
        app.launch()
        return app
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The picture hash for `car` in this namespace's synced document, if any.
    private func serverPictureHash(_ c: Config) -> String? {
        func get(_ path: String) -> [String: Any]? {
            var request = URLRequest(url: c.url.appending(path: path))
            request.setValue("Bearer \(c.token)", forHTTPHeaderField: "Authorization")
            var result: [String: Any]?
            let done = expectation(description: path)
            URLSession.shared.dataTask(with: request) { data, _, _ in
                result = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                done.fulfill()
            }.resume()
            wait(for: [done], timeout: 15)
            return result
        }
        guard let doc = get("v1/sync/profiles/\(c.namespace)-child1")?["doc"] as? [String: Any],
              let images = doc["images"] as? [String: String] else { return nil }
        return images["car"]
    }

    func testParentPhoneTakesAPhoto() throws {
        let c = try config()
        let app = launch(c, extra: ["-EditMode", "-MockCamera"])
        let car = app.descendants(matching: .any)["card-car"]
        XCTAssertTrue(car.waitForExistence(timeout: 20), "no car button")
        car.tap()
        let take = app.buttons["editorTakePhoto"]
        XCTAssertTrue(take.waitForExistence(timeout: 10))
        take.tap()
        let shutter = app.buttons["cameraShutter"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 10))
        shutter.tap()
        XCTAssertTrue(app.descendants(matching: .any)["editorPhotoCrop"].waitForExistence(timeout: 10))
        app.buttons["editorSave"].tap()
        XCTAssertTrue(car.waitForExistence(timeout: 10))
        keep(app, "e2e-phone-saved")
        var hash: String?
        for _ in 0..<20 where hash == nil {
            Thread.sleep(forTimeInterval: 1.5)
            hash = serverPictureHash(c)
        }
        XCTAssertNotNil(hash, "the photo reached the server")
    }

    func testChildIPadShowsThePhoto() throws {
        let c = try config()
        XCTAssertNotNil(serverPictureHash(c), "run the phone test first")
        var app = launch(c, extra: ["-KidMode"])
        var shown = false
        for attempt in 0..<12 where !shown {
            if attempt == 6 { // A staged update also applies at the next launch.
                app.terminate()
                app = launch(c, extra: ["-KidMode"])
            }
            let car = app.descendants(matching: .any)["card-car"]
            if car.waitForExistence(timeout: 10) {
                shown = Self.skyFraction(car.screenshot().image) > 0.01
            }
            if !shown { Thread.sleep(forTimeInterval: 2) }
        }
        keep(app, "e2e-ipad-board")
        XCTAssertTrue(shown, "the car button shows the photo taken on the phone (the test picture's blue sky)")
    }

    /// Share of pixels close to the test picture's sky blue (the real car picture has none).
    static func skyFraction(_ image: UIImage) -> Double {
        guard let cg = image.cgImage else { return 0 }
        let w = 60, h = 60
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var hits = 0
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let r = Int(bytes[i]), g = Int(bytes[i + 1]), b = Int(bytes[i + 2])
            if abs(r - 158) < 30, abs(g - 209) < 30, abs(b - 242) < 30 { hits += 1 }
        }
        return Double(hits) / Double(w * h)
    }
}
