import XCTest
@testable import Wallpy

final class TimecodeTests: XCTestCase {
    func testParse() {
        XCTAssertEqual(Timecode.parse("90"), 90)
        XCTAssertEqual(Timecode.parse("1:30"), 90)
        XCTAssertEqual(Timecode.parse("1:02:30"), 3750)
        XCTAssertEqual(Timecode.parse("1:30.5"), 90.5)
        XCTAssertEqual(Timecode.parse("1:30,5"), 90.5)
        XCTAssertEqual(Timecode.parse("  2:05 "), 125)
    }

    func testParseRejectsNonsense() {
        XCTAssertNil(Timecode.parse(""))
        XCTAssertNil(Timecode.parse("abc"))
        XCTAssertNil(Timecode.parse("1:75"))
        XCTAssertNil(Timecode.parse("1:2:3:4"))
        XCTAssertNil(Timecode.parse("-5"))
        XCTAssertNil(Timecode.parse("1::30"))
    }

    func testFormat() {
        XCTAssertEqual(Timecode.format(0), "0:00")
        XCTAssertEqual(Timecode.format(90), "1:30")
        XCTAssertEqual(Timecode.format(3750), "1:02:30")
        XCTAssertEqual(Timecode.format(59.6), "1:00")
    }
}

final class LoopExporterTests: XCTestCase {
    private let source = URL(fileURLWithPath: "/tmp/in.mp4")
    private let output = URL(fileURLWithPath: "/tmp/out.mp4")

    private func info(width: Int = 3840, height: Int = 2160, fps: Double = 30, audio: Bool = true) -> SourceInfo {
        SourceInfo(duration: 60, fps: fps, width: width, height: height, hasAudio: audio, isPreviewable: true)
    }

    private func arguments(_ options: ExportOptions, _ info: SourceInfo? = nil) -> [String] {
        LoopExporter.arguments(source: source, info: info ?? self.info(), options: options, output: output)
    }

    private func value(after flag: String, in args: [String]) -> String? {
        args.firstIndex(of: flag).flatMap { args[safe: $0 + 1] }
    }

    func testDurations() {
        XCTAssertEqual(ExportOptions(start: 10, end: 20, crossfade: 0.5).outputDuration, 9.5)
        XCTAssertEqual(ExportOptions(start: 10, end: 20, crossfade: 0).outputDuration, 10)
        // Too short to blend: the crossfade is dropped rather than eating the clip.
        XCTAssertEqual(ExportOptions(start: 10, end: 11, crossfade: 0.5).effectiveCrossfade, 0)
        XCTAssertEqual(ExportOptions(start: 10, end: 11, crossfade: 0.5).outputDuration, 1)
        XCTAssertEqual(ExportOptions(start: 20, end: 10).length, 0)
    }

    /// The loop is A = [start+d, end] fading into B = [start, start+d].
    func testCrossfadeGraph() {
        let args = arguments(ExportOptions(start: 10, end: 20, crossfade: 0.5))
        XCTAssertEqual(args.filter { $0 == "-i" }.count, 2)
        XCTAssertEqual(Array(args[3...8]), ["-ss", "10.500", "-t", "9.500", "-i", source.path])
        XCTAssertEqual(Array(args[9...14]), ["-ss", "10.000", "-t", "0.500", "-i", source.path])
        let filter = value(after: "-filter_complex", in: args)!
        XCTAssertTrue(filter.contains("xfade=transition=fade:duration=0.500:offset=9.000[v]"))
        XCTAssertFalse(filter.contains("acrossfade"))
        XCTAssertTrue(args.contains("-an"))
        XCTAssertEqual(args.last, output.path)
    }

    func testNoCrossfadeUsesSingleInput() {
        let args = arguments(ExportOptions(start: 5, end: 15, crossfade: 0))
        XCTAssertEqual(args.filter { $0 == "-i" }.count, 1)
        XCTAssertEqual(Array(args[3...8]), ["-ss", "5.000", "-t", "10.000", "-i", source.path])
        XCTAssertFalse(value(after: "-filter_complex", in: args)!.contains("xfade"))
    }

    func testShortClipSkipsCrossfade() {
        let args = arguments(ExportOptions(start: 0, end: 1, crossfade: 0.5))
        XCTAssertEqual(args.filter { $0 == "-i" }.count, 1)
    }

    func testAudioIsKeptOnlyWhenTheSourceHasIt() {
        var options = ExportOptions(start: 0, end: 10, keepAudio: true, crossfade: 0.5)
        var args = arguments(options)
        XCTAssertTrue(value(after: "-filter_complex", in: args)!.contains("[0:a][1:a]acrossfade=d=0.500[au]"))
        XCTAssertTrue(args.contains("[au]"))
        XCTAssertFalse(args.contains("-an"))

        args = arguments(options, info(audio: false))
        XCTAssertTrue(args.contains("-an"))

        options.crossfade = 0
        args = arguments(options)
        XCTAssertTrue(value(after: "-filter_complex", in: args)!.contains("[0:a]asetpts=PTS-STARTPTS[au]"))
    }

    func testScaleAndFrameRate() {
        var options = ExportOptions(start: 0, end: 10, maxShortSide: 1080, crossfade: 0)
        var filter = value(after: "-filter_complex", in: arguments(options, info(fps: 59.94)))!
        XCTAssertTrue(filter.contains("fps=60.000"))
        XCTAssertTrue(filter.contains("min(ih,1080)"))
        XCTAssertTrue(filter.hasSuffix("format=yuv420p,settb=AVTB[v]"))

        options.maxShortSide = nil
        options.fps = 24
        filter = value(after: "-filter_complex", in: arguments(options))!
        XCTAssertTrue(filter.contains("fps=24.000"))
        XCTAssertFalse(filter.contains("scale="))
    }

    func testEncoder() {
        let args = arguments(ExportOptions(start: 0, end: 10))
        XCTAssertEqual(value(after: "-c:v", in: args), "hevc_videotoolbox")
        XCTAssertEqual(value(after: "-tag:v", in: args), "hvc1")
        #if arch(arm64)
        XCTAssertEqual(value(after: "-q:v", in: args), "68")
        XCTAssertEqual(ExportQuality.low.encoderArguments(shortSide: 1080), ["-q:v", "48"])
        #else
        // Constant quality does not exist on Intel: a bitrate that grows with the resolution.
        XCTAssertEqual(value(after: "-b:v", in: args), "30000k")
        XCTAssertEqual(ExportQuality.high.encoderArguments(shortSide: 1440),
                       ["-b:v", "16000k", "-maxrate", "24000k", "-bufsize", "32000k"])
        XCTAssertEqual(ExportQuality.low.encoderArguments(shortSide: 1080),
                       ["-b:v", "4500k", "-maxrate", "6750k", "-bufsize", "9000k"])
        XCTAssertFalse(args.contains("-q:v"))
        #endif
    }
}
