import XCTest
@testable import VITALCore

final class StandardHeartRateParserTests: XCTestCase {
    func testFirmware504410WG50R45UsesBluetoothSIGTickUnit() {
        XCTAssertEqual(
            StandardHeartRateRRUnit.whoop5Profile(
                firmwareRevision: "50.44.1.0",
                hardwareRevision: "WG50_r45"
            ),
            .bluetoothSIG1024HzTicks
        )
    }

    func testFirmware504410RequiresMatchingHardwareRevision() {
        XCTAssertNil(
            StandardHeartRateRRUnit.whoop5Profile(
                firmwareRevision: "50.44.1.0",
                hardwareRevision: "WG50_r46"
            )
        )
    }

    func testObservedFirmware504110RetainsMillisecondUnit() {
        XCTAssertEqual(
            StandardHeartRateRRUnit.whoop5Profile(
                firmwareRevision: "50.41.1.0",
                hardwareRevision: "WG50_r45"
            ),
            .whoop5Milliseconds
        )
    }

    func testUnknownWhoop5ProfileDoesNotGuessRRUnit() {
        XCTAssertNil(
            StandardHeartRateRRUnit.whoop5Profile(
                firmwareRevision: "50.45.0.0",
                hardwareRevision: "WG50_r45"
            )
        )
        XCTAssertNil(
            StandardHeartRateRRUnit.whoop5Profile(
                firmwareRevision: nil,
                hardwareRevision: "WG50_r45"
            )
        )
    }

    func testBluetoothTickConversionUses1024Hz() throws {
        // Flags: RR present; HR 83 bpm; RR raw word 701 ticks.
        let result = try StandardHeartRateParser.parse(
            [0x10, 0x53, 0xBD, 0x02],
            rrIntervalUnit: .bluetoothSIG1024HzTicks
        )
        XCTAssertEqual(result.heartRateBPM, 83)
        XCTAssertEqual(result.rrRawWords, [701])
        XCTAssertEqual(result.rrIntervalsMilliseconds, [701.0 * 1_000.0 / 1_024.0])
    }

    func testLegacyWhoopMillisecondProfileDoesNotApplySIGScaling() throws {
        let result = try StandardHeartRateParser.parse(
            [0x10, 0x53, 0xBD, 0x02],
            rrIntervalUnit: .whoop5Milliseconds
        )
        XCTAssertEqual(result.rrRawWords, [701])
        XCTAssertEqual(result.rrIntervalsMilliseconds, [701.0])
    }
}
