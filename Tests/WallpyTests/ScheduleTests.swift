import XCTest
@testable import Wallpy

final class ScheduleTests: XCTestCase {
    private let defaults: (DayMoment) -> Int = { $0.defaultStart }

    func testDefaultMoments() {
        XCTAssertEqual(DayMoment.at(minutes: 0, start: defaults), .dawn)
        XCTAssertEqual(DayMoment.at(minutes: 6 * 60 + 59, start: defaults), .dawn)
        XCTAssertEqual(DayMoment.at(minutes: 7 * 60, start: defaults), .morning)
        XCTAssertEqual(DayMoment.at(minutes: 13 * 60 + 59, start: defaults), .morning)
        XCTAssertEqual(DayMoment.at(minutes: 14 * 60, start: defaults), .afternoon)
        XCTAssertEqual(DayMoment.at(minutes: 21 * 60, start: defaults), .night)
        XCTAssertEqual(DayMoment.at(minutes: 23 * 60 + 59, start: defaults), .night)
    }

    /// With no moment starting at midnight, the small hours belong to the last moment of the day.
    func testWrapsPastMidnight() {
        let starts: [DayMoment: Int] = [.dawn: 2 * 60, .morning: 8 * 60, .afternoon: 15 * 60, .night: 22 * 60]
        let start = { (moment: DayMoment) in starts[moment]! }
        XCTAssertEqual(DayMoment.at(minutes: 30, start: start), .night)
        XCTAssertEqual(DayMoment.at(minutes: 2 * 60, start: start), .dawn)
        XCTAssertEqual(DayMoment.at(minutes: 22 * 60, start: start), .night)
    }

    /// Starts need not follow the declaration order of the moments.
    func testReorderedStarts() {
        let starts: [DayMoment: Int] = [.dawn: 20 * 60, .morning: 6 * 60, .afternoon: 12 * 60, .night: 16 * 60]
        let start = { (moment: DayMoment) in starts[moment]! }
        XCTAssertEqual(DayMoment.ordered(start: start), [.morning, .afternoon, .night, .dawn])
        XCTAssertEqual(DayMoment.at(minutes: 21 * 60, start: start), .dawn)
        XCTAssertEqual(DayMoment.at(minutes: 5 * 60, start: start), .dawn)
        XCTAssertEqual(DayMoment.at(minutes: 17 * 60, start: start), .night)
    }

    func testRangeLabels() {
        XCTAssertEqual(DayMoment.rangeLabel(for: .morning, start: defaults), "07:00–14:00")
        XCTAssertEqual(DayMoment.rangeLabel(for: .night, start: defaults), "21:00–00:00")
        XCTAssertEqual(DayMoment.rangeLabel(for: .dawn, start: defaults), "00:00–07:00")
    }
}
