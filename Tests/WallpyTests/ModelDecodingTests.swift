import XCTest
@testable import Wallpy

/// Data saved by older versions must keep loading.
final class ModelDecodingTests: XCTestCase {
    func testVideoWithoutKindIsAVideo() throws {
        let json = """
        {"id":"7F1C1B0A-6F0E-4B56-9A33-1D2C3B4A5E6F","name":"Sea","fileName":"sea.mp4",
         "addedAt":0,"width":3840,"height":2160,"duration":12.5}
        """
        let video = try JSONDecoder().decode(Video.self, from: Data(json.utf8))
        XCTAssertEqual(video.kind, .video)
        XCTAssertFalse(video.isImage)
        XCTAssertEqual(video.resolutionLabel, "3840×2160")
    }

    func testVideoRoundTrip() throws {
        let image = Video(id: UUID(), name: "Photo", fileName: "p.heic", addedAt: Date(timeIntervalSince1970: 100),
                          width: 100, height: 50, duration: 0, kind: .image)
        let decoded = try JSONDecoder().decode(Video.self, from: JSONEncoder().encode(image))
        XCTAssertEqual(decoded, image)
        XCTAssertTrue(decoded.isImage)
    }

    func testOverlayWithOnlyKindGetsDefaults() throws {
        let clock = try JSONDecoder().decode(OverlayWidget.self, from: Data(#"{"kind":"time"}"#.utf8))
        XCTAssertEqual(clock.size, 140)
        XCTAssertEqual(clock.weight, .thin)
        XCTAssertEqual(clock.position, .center)
        XCTAssertEqual(clock.clockFormat, .system)

        let date = try JSONDecoder().decode(OverlayWidget.self, from: Data(#"{"kind":"date"}"#.utf8))
        XCTAssertEqual(date.size, 32)
        XCTAssertEqual(date.weight, .regular)
    }

    func testOverlayRoundTrip() throws {
        var widget = OverlayWidget(kind: .time)
        widget.position = .bottomTrailing
        widget.color = 0xFF8800
        widget.showSeconds = true
        widget.clockFormat = .h12
        let decoded = try JSONDecoder().decode(OverlayWidget.self, from: JSONEncoder().encode(widget))
        XCTAssertEqual(decoded, widget)
    }
}
