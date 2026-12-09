import XCTest
@testable import Wallpy

final class UpdaterTests: XCTestCase {
    func testVersionComparison() {
        XCTAssertEqual(Updater.compare("1.10.0", "1.9.2"), .orderedDescending)
        XCTAssertEqual(Updater.compare("1.9.2", "1.10.0"), .orderedAscending)
        XCTAssertEqual(Updater.compare("2.0.0", "1.99.99"), .orderedDescending)
        XCTAssertEqual(Updater.compare("1.5.0", "1.5.0"), .orderedSame)
    }

    func testMissingComponentsCountAsZero() {
        XCTAssertEqual(Updater.compare("1.5", "1.5.0"), .orderedSame)
        XCTAssertEqual(Updater.compare("1.5.1", "1.5"), .orderedDescending)
        XCTAssertEqual(Updater.compare("2", "1.9"), .orderedDescending)
    }

    func testSuffixesAreIgnored() {
        XCTAssertEqual(Updater.compare("1.6.0-beta", "1.6.0"), .orderedSame)
        XCTAssertEqual(Updater.compare("1.6.1rc1", "1.6.0"), .orderedDescending)
    }
}
