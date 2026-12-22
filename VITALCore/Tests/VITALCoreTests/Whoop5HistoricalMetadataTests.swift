import XCTest
@testable import VITALCore

final class Whoop5HistoricalMetadataTests: XCTestCase {
    private func makeFrame(type: UInt8, sequence: UInt8 = 1, command: UInt8, payload: [UInt8] = []) throws -> Whoop5Frame {
        var inner = [type, sequence, command] + payload
        while inner.count % 4 != 0 { inner.append(0) }
        let length = inner.count + 4
        var bytes: [UInt8] = [0xAA, 0x01, UInt8(length & 0xFF), UInt8((length >> 8) & 0xFF), 0x00, 0x01, 0x00, 0x00]
        let h = Whoop5FrameDecoder.crc16Modbus(Array(bytes[0..<6]))
        bytes[6] = UInt8(h & 0xFF); bytes[7] = UInt8(h >> 8)
        bytes.append(contentsOf: inner)
        let c = Whoop5FrameDecoder.crc32(inner)
        bytes.append(contentsOf: [UInt8(c & 0xFF), UInt8((c >> 8) & 0xFF), UInt8((c >> 16) & 0xFF), UInt8((c >> 24) & 0xFF)])
        return try Whoop5FrameDecoder.decode(bytes)
    }
    private func record(raw: [UInt8] = [0xAA, 0xBB]) -> Whoop5HistoricalRecord {
        Whoop5HistoricalRecord(layout: 0xFE, header: nil, payload: .opaque, rawFrame: raw)
    }
    private func envelope(
        raw: [UInt8] = [0xAA, 0xBB],
        receivedAt: Date = Date(timeIntervalSince1970: 1_700_000_000),
        serviceUUID: String = "FFF0",
        characteristicUUID: String = "FFF1"
    ) -> Whoop5HistoricalRecordEnvelope {
        Whoop5HistoricalRecordEnvelope(
            record: record(raw: raw), receivedAt: receivedAt,
            serviceUUID: serviceUUID, characteristicUUID: characteristicUUID
        )
    }
    func testMetadataClassificationRetainsRawPayload() throws {
        XCTAssertEqual(try Whoop5HistoricalMetadataParser.parse(makeFrame(type: 49, command: 1)).kind, .historyStart)
        let payload = Array(0..<18).map(UInt8.init)
        let end = try Whoop5HistoricalMetadataParser.parse(makeFrame(type: 49, command: 2, payload: payload))
        XCTAssertEqual(end.kind, .historyEnd)
        XCTAssertEqual(Array(end.rawPayload.prefix(18)), payload)
        XCTAssertEqual(end.endAcknowledgementToken, Data(Array(10..<18).map(UInt8.init)))
        XCTAssertEqual(try Whoop5HistoricalMetadataParser.parse(makeFrame(type: 49, command: 3)).kind, .historyComplete)
    }
    func testOpaquePolicyPreservesType49CommandWithoutAssigningBoundaryMeaning() throws {
        let frame = try makeFrame(type: 49, command: 2, payload: Array(0..<14).map(UInt8.init))
        let parsed = try Whoop5HistoricalMetadataParser.parse(frame, policy: .opaqueOnly)
        XCTAssertEqual(parsed.kind, .unknown(2))
        XCTAssertEqual(parsed.rawPayload, frame.payload)
        XCTAssertEqual(parsed.rawFrame, frame.rawBytes)
    }

    func testOpaquePolicyPreservesType47WithoutApplyingReferenceLayout() throws {
        let frame = try makeFrame(type: 47, sequence: 18, command: 1, payload: Array(repeating: 0, count: 100))
        let parsed = try Whoop5HistoricalRecordParser.parse(frame, policy: .opaqueOnly)
        XCTAssertEqual(parsed.layout, 18)
        XCTAssertNil(parsed.header)
        XCTAssertEqual(parsed.payload, .opaque)
        XCTAssertEqual(parsed.rawFrame, frame.rawBytes)
    }

    func testShortEndIsUnknown() throws {
        XCTAssertEqual(try Whoop5HistoricalMetadataParser.parse(makeFrame(type: 49, command: 2, payload: [1, 2, 3, 4])).kind, .unknown(2))
        XCTAssertEqual(
            try Whoop5HistoricalMetadataParser.parse(
                makeFrame(type: 49, command: 2, payload: Array(0..<14).map(UInt8.init))
            ).kind,
            .unknown(2)
        )
    }
    func testRejectsWrongTypeAndCorruptFrame() throws {
        let other = try makeFrame(type: 47, command: 1)
        XCTAssertThrowsError(try Whoop5HistoricalMetadataParser.parse(other))
        var bytes = other.rawBytes; bytes[bytes.count - 1] ^= 1
        let corrupt = Whoop5Frame(packetType: 49, sequence: 0, command: 2, payload: [], rawBytes: bytes)
        XCTAssertThrowsError(try Whoop5HistoricalMetadataParser.parse(corrupt))
    }
    func testAccumulatorSupportsMultipleChunksAndOnlyEndsEmit() {
        var a = Whoop5HistoricalSyncAccumulator()
        XCTAssertFalse(a.append(envelope()))
        a.begin(); XCTAssertTrue(a.append(envelope(raw: [1, 2, 3], receivedAt: Date(timeIntervalSince1970: 1_700_000_001), characteristicUUID: "FFF2"))); XCTAssertTrue(a.append(envelope(raw: [4, 5], receivedAt: Date(timeIntervalSince1970: 1_700_000_002), characteristicUUID: "FFF3")))
        let first = a.end(metadataFrame: [0xAA])
        XCTAssertEqual(first?.records.count, 2)
        XCTAssertEqual(first?.records[0].receivedAt, Date(timeIntervalSince1970: 1_700_000_001))
        XCTAssertEqual(first?.records[0].characteristicUUID, "FFF2")
        XCTAssertEqual(first?.records[1].characteristicUUID, "FFF3")
        XCTAssertEqual(first?.endMetadataFrame, Data([0xAA]))
        XCTAssertTrue(a.isActive); XCTAssertEqual(a.stagedRecordCount, 0)
        XCTAssertTrue(a.append(envelope(raw: [6])))
        XCTAssertEqual(a.end(metadataFrame: [0xBB])?.records.count, 1)
        a.complete(); XCTAssertFalse(a.isActive)
    }
    func testIncompleteAndOverflowChunksAreDiscarded() {
        var a = Whoop5HistoricalSyncAccumulator(maximumRecords: 1, maximumRawBytes: 4)
        a.begin(); XCTAssertTrue(a.append(envelope(raw: [1, 2, 3])))
        XCTAssertFalse(a.append(envelope(raw: [4, 5]))); XCTAssertFalse(a.isActive)
        XCTAssertNil(a.end(metadataFrame: [0xAA]))
        a.begin(); XCTAssertTrue(a.append(envelope())); a.complete()
        XCTAssertEqual(a.stagedRecordCount, 0)
    }
}
