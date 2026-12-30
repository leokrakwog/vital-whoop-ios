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
    private func makeHistoricalRecordFrame(
        layout: UInt8,
        totalLength: Int,
        mutate: (inout [UInt8]) -> Void = { _ in }
    ) throws -> Whoop5Frame {
        let payloadLength = totalLength - 15
        var frame = try makeFrame(
            type: 47,
            sequence: layout,
            command: 1,
            payload: Array(repeating: 0, count: payloadLength)
        )
        var bytes = frame.rawBytes
        mutate(&bytes)
        let crcStart = bytes.count - 4
        let crc = Whoop5FrameDecoder.crc32(Array(bytes[8..<crcStart]))
        bytes[crcStart] = UInt8(crc & 0xFF)
        bytes[crcStart + 1] = UInt8((crc >> 8) & 0xFF)
        bytes[crcStart + 2] = UInt8((crc >> 16) & 0xFF)
        bytes[crcStart + 3] = UInt8((crc >> 24) & 0xFF)
        frame = try Whoop5FrameDecoder.decode(bytes)
        return frame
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
    func testGetDataRangeRequestUsesReadOnlyCommand34() throws {
        let frame = try Whoop5FrameDecoder.decode(Whoop5CommandCodec.dataRangeRequestFrame(sequence: 7))
        XCTAssertEqual(frame.packetType, Whoop5CommandCodec.commandPacketType)
        XCTAssertEqual(frame.command, Whoop5CommandCodec.getDataRangeCommand)
    }

    func testGetDataRangeParserDecodesEmptyBacklog() throws {
        var body = [UInt8](repeating: 0, count: 25)
        func put(_ v: UInt32, _ i: Int) { body[i] = UInt8(v & 0xFF); body[i+1] = UInt8((v >> 8) & 0xFF); body[i+2] = UInt8((v >> 16) & 0xFF); body[i+3] = UInt8((v >> 24) & 0xFF) }
        put(12_688, 9); put(12_688, 13); put(131_072, 21)
        let frame = try makeFrame(type: 36, sequence: 4, command: 34, payload: [0xA2, 0x01] + body)
        let range = try XCTUnwrap(Whoop5DataRangeParser.parse(frame))
        XCTAssertEqual(range.writePointer, 12_688); XCTAssertEqual(range.readPointer, 12_688)
        XCTAssertEqual(range.ringCapacity, 131_072); XCTAssertEqual(range.pagesBehind, 0)
    }

    func testGetDataRangeParserHandlesRingWraparound() throws {
        var body = [UInt8](repeating: 0, count: 25)
        func put(_ v: UInt32, _ i: Int) { body[i] = UInt8(v & 0xFF); body[i+1] = UInt8((v >> 8) & 0xFF); body[i+2] = UInt8((v >> 16) & 0xFF); body[i+3] = UInt8((v >> 24) & 0xFF) }
        put(2, 9); put(131_070, 13); put(131_072, 21)
        let frame = try makeFrame(type: 36, sequence: 4, command: 34, payload: [0xA2, 0x01] + body)
        let range = try XCTUnwrap(Whoop5DataRangeParser.parse(frame))
        XCTAssertEqual(range.pagesBehind, 4)
    }

    func testGetDataRangeParserIgnoresPendingAndRejectsBadPointers() throws {
        var body = [UInt8](repeating: 0, count: 25)
        func put(_ v: UInt32, _ i: Int) { body[i] = UInt8(v & 0xFF); body[i+1] = UInt8((v >> 8) & 0xFF); body[i+2] = UInt8((v >> 16) & 0xFF); body[i+3] = UInt8((v >> 24) & 0xFF) }
        put(12_688, 9); put(12_688, 13); put(131_072, 21)
        let pending = try makeFrame(type: 36, sequence: 4, command: 34, payload: [0xA2, 0x02] + body)
        XCTAssertNil(Whoop5DataRangeParser.parse(pending))
        put(131_072, 9)
        let invalid = try makeFrame(type: 36, sequence: 4, command: 34, payload: [0xA2, 0x01] + body)
        XCTAssertNil(Whoop5DataRangeParser.parse(invalid))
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

    func testFirmware504410PolicyDecodesObservedR18AndLeavesR26Opaque() throws {
        let r18 = try makeHistoricalRecordFrame(layout: 18, totalLength: 124) { bytes in
            bytes[10] = 0x80
            bytes[11] = 0x78; bytes[12] = 0x56; bytes[13] = 0x34; bytes[14] = 0x12
            bytes[15] = 0xEF; bytes[16] = 0xCD; bytes[17] = 0xAB; bytes[18] = 0x67
            bytes[22] = 87
            bytes[23] = 2
            bytes[24] = 0x00; bytes[25] = 0x04
            bytes[26] = 0x00; bytes[27] = 0x02
            bytes[36] = 0x0F
            bytes[41] = 0x00; bytes[42] = 0x00; bytes[43] = 0x00; bytes[44] = 0x3E // 0.125 g dynamic accel
            bytes[45] = 0x00; bytes[46] = 0x00; bytes[47] = 0x80; bytes[48] = 0x3F // 1.0 g gravity X
            bytes[49] = 0x00; bytes[50] = 0x00; bytes[51] = 0x00; bytes[52] = 0x00
            bytes[53] = 0x00; bytes[54] = 0x00; bytes[55] = 0x00; bytes[56] = 0x00
            bytes[57] = 0x34; bytes[58] = 0x09
            bytes[59] = 0x7C; bytes[60] = 0x00
            bytes[61] = 0xAD; bytes[62] = 0x0D
            bytes[63] = 0x01
            bytes[69] = 0x33; bytes[70] = 0x01 // 30.7 C
            bytes[71] = 0x41; bytes[72] = 0x01 // 32.1 C
            bytes[73] = 0x34; bytes[74] = 0x0D // 33.8 C
            bytes[81] = 0x2A
            bytes[82] = 95 // raw experimental/status byte; not converted to SpO2
        }
        let decoded = try Whoop5HistoricalRecordParser.parse(r18, policy: .firmware504410R18)
        XCTAssertEqual(decoded.layout, 18)
        XCTAssertEqual(decoded.header?.marker, 0x80)
        XCTAssertEqual(decoded.header?.recordIndex, 0x12345678)
        XCTAssertEqual(decoded.header?.timestampSeconds, 0x67ABCDEF)
        guard case .r18(let summary) = decoded.payload else {
            return XCTFail("Expected R18 summary")
        }
        XCTAssertEqual(summary.heartRateBPM, 87)
        XCTAssertEqual(summary.rrRawWords, [1_024, 512])
        XCTAssertEqual(summary.rrIntervalsMilliseconds, [1_024, 512])
        XCTAssertEqual(summary.qualityFlagsRaw, 0x0F)
        XCTAssertEqual(summary.bandState?.rawByte, 0x2A)
        XCTAssertEqual(summary.bandSleepStateRaw, 2)
        XCTAssertEqual(summary.onWristValidityRaw, 2)
        XCTAssertEqual(summary.wakeQualityRaw, 2)
        XCTAssertEqual(summary.bandState?.reservedBitsRaw, 0)
        XCTAssertEqual(summary.dynamicAccelerationG, 0.125)
        XCTAssertEqual(summary.gravityMagnitudeG, 1.0)
        XCTAssertEqual(summary.stepCounterRaw, 2_356)
        XCTAssertEqual(summary.cadenceRaw, 124)
        XCTAssertEqual(summary.hardwareStepCounterRaw, 3_501)
        XCTAssertEqual(summary.activityClassRaw, 1)
        XCTAssertEqual(summary.auxiliaryTemperature1Celsius, 30.7)
        XCTAssertEqual(summary.auxiliaryTemperature2Celsius, 32.1)
        XCTAssertEqual(summary.skinTemperatureCelsius, 33.8)
        XCTAssertEqual(summary.spo2StatusRaw, 95)

        let r26 = try makeHistoricalRecordFrame(layout: 26, totalLength: 88) { bytes in
            bytes[10] = 0x80
        }
        let opaque = try Whoop5HistoricalRecordParser.parse(r26, policy: .firmware504410R18)
        XCTAssertEqual(opaque.layout, 26)
        XCTAssertNil(opaque.header)
        XCTAssertEqual(opaque.payload, .opaque)
        XCTAssertEqual(opaque.rawFrame, r26.rawBytes)
    }

    func testFirmware504410PolicyLeavesR18WithWrongMarkerOpaque() throws {
        let frame = try makeHistoricalRecordFrame(layout: 18, totalLength: 124) { bytes in
            bytes[10] = 0x81
            bytes[23] = 0
        }
        let parsed = try Whoop5HistoricalRecordParser.parse(frame, policy: .firmware504410R18)
        XCTAssertNil(parsed.header)
        XCTAssertEqual(parsed.payload, .opaque)
    }

    func testOpaquePolicyPreservesType47WithoutApplyingReferenceLayout() throws {
        let frame = try makeHistoricalRecordFrame(layout: 18, totalLength: 124) { bytes in
            bytes[22] = 63
            bytes[23] = 2
            bytes[24] = 0x00
            bytes[25] = 0x04
            bytes[26] = 0x00
            bytes[27] = 0x03
        }
        let parsed = try Whoop5HistoricalRecordParser.parse(frame, policy: .opaqueOnly)
        XCTAssertEqual(parsed.layout, 18)
        XCTAssertNil(parsed.header)
        XCTAssertEqual(parsed.payload, .opaque)
        XCTAssertEqual(parsed.rawFrame, frame.rawBytes)
    }

    func testWhoop5BandStateAnalyzerCountsCoarseStatesAndCoverage() {
        func sample(_ timestamp: UInt32, _ state: UInt8, _ index: UInt32) -> StoredWhoopHistoricalRecord {
            let header = Whoop5HistoricalRecordHeader(layout: 18, marker: 0x80,
                                                      recordIndex: index, timestampSeconds: timestamp)
            let summary = Whoop5R18Summary(
                heartRateBPM: 70, rrRawWords: [], rrIntervalsMilliseconds: [],
                qualityFlagsRaw: 0, bandState: Whoop5R18BandState(rawByte: state)
            )
            let record = Whoop5HistoricalRecord(layout: 18, header: header,
                                                payload: .r18(summary), rawFrame: [0xAA, 0x01])
            return StoredWhoopHistoricalRecord(
                deviceID: "test-device", receivedAt: Date(timeIntervalSince1970: TimeInterval(timestamp)),
                serviceUUID: "fd4b0001-cce1-4033-93ce-002d5875f58a",
                characteristicUUID: "fd4b0003-cce1-4033-93ce-002d5875f58a",
                record: record, decoderVersion: 4
            )
        }
        let records = [
            sample(1_700_000_000, 0x01, 1),
            sample(1_700_000_001, 0x12, 2),
            sample(1_700_000_002, 0x2A, 3),
            sample(1_700_000_003, 0x33, 4)
        ]
        let result = Whoop5BandStateAnalyzer.analyze(records: records)
        XCTAssertEqual(result?.recordCount, 4)
        XCTAssertEqual(result?.wakeCount, 1)
        XCTAssertEqual(result?.stillCount, 1)
        XCTAssertEqual(result?.asleepCount, 1)
        XCTAssertEqual(result?.upCount, 1)
        XCTAssertEqual(result?.nonzeroOnWristValidityCount, 4)
        XCTAssertEqual(result?.firstSampleAt, Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(result?.lastSampleAt, Date(timeIntervalSince1970: 1_700_000_003))
        XCTAssertTrue(result?.hasAsleepSamples == true)
    }

    func testWhoop5BandStateAnalyzerReturnsNilWithoutDecodedR18() {
        XCTAssertNil(Whoop5BandStateAnalyzer.analyze(records: []))
    }

    func testWhoop5R18SensorAnalyzerSummarizesValidatedFieldsAndLeavesByte82Raw() {
        func sample(_ timestamp: UInt32, _ skin: UInt16, _ index: UInt32) -> StoredWhoopHistoricalRecord {
            let summary = Whoop5R18Summary(
                heartRateBPM: 70, rrRawWords: [], rrIntervalsMilliseconds: [],
                qualityFlagsRaw: 0,
                dynamicAccelerationGRaw: 0.2,
                gravityXGRaw: 1.0, gravityYGRaw: 0.0, gravityZGRaw: 0.0,
                stepCounterRaw: 2_356, cadenceRaw: 124, hardwareStepCounterRaw: index == 2 ? 3_502 : 3_501,
                auxiliaryTemperature1Raw: 307, auxiliaryTemperature2Raw: 321,
                skinTemperatureRaw: skin, spo2StatusRaw: 95
            )
            let header = Whoop5HistoricalRecordHeader(
                layout: 18, marker: 0x80, recordIndex: index, timestampSeconds: timestamp
            )
            let record = Whoop5HistoricalRecord(
                layout: 18, header: header, payload: .r18(summary), rawFrame: [0xAA, 0x01]
            )
            return StoredWhoopHistoricalRecord(
                deviceID: "test-device", receivedAt: Date(timeIntervalSince1970: TimeInterval(timestamp)),
                serviceUUID: "fd4b0001-cce1-4033-93ce-002d5875f58a",
                characteristicUUID: "fd4b0003-cce1-4033-93ce-002d5875f58a",
                record: record, decoderVersion: 5
            )
        }
        let result = Whoop5R18SensorAnalyzer.analyze(records: [
            sample(1_700_000_000, 3_380, 1),
            sample(1_700_000_001, 3_400, 2)
        ])
        XCTAssertEqual(result?.recordCount, 2)
        XCTAssertEqual(result?.skinTemperatureCount, 2)
        XCTAssertEqual(result?.medianSkinTemperatureCelsius, 33.9)
        XCTAssertEqual(result?.medianAuxiliaryTemperature1Celsius, 30.7)
        XCTAssertEqual(result?.medianAuxiliaryTemperature2Celsius, 32.1)
        XCTAssertEqual(result?.medianDynamicAccelerationG ?? .nan, 0.2, accuracy: 1e-6)
        XCTAssertEqual(result?.medianGravityMagnitudeG, 1.0)
        XCTAssertEqual(result?.latestHardwareStepCounterRaw, 3_502)
        XCTAssertEqual(result?.nonzeroByte82Count, 2)
    }

    func testWhoop5R18SensorAnalyzerRejectsImplausibleTemperatureForDisplay() {
        let summary = Whoop5R18Summary(
            heartRateBPM: 70, rrRawWords: [], rrIntervalsMilliseconds: [],
            qualityFlagsRaw: 0, auxiliaryTemperature1Raw: -2,
            skinTemperatureRaw: 65_000, spo2StatusRaw: 0
        )
        XCTAssertNil(summary.skinTemperatureCelsius)
        XCTAssertNil(summary.auxiliaryTemperature1Celsius)
    }

    func testHistoricalECGR16PreservesSigned18BitSamplesAndRawFlags() throws {
        let frame = try makeHistoricalRecordFrame(layout: 16, totalLength: 1_584) { bytes in
            bytes[21] = 7
            bytes[22] = 9
            bytes[32] = 2
            bytes[34] = 0xC0
            bytes[35] = 0x00
            bytes[36] = 0x01
            bytes[37] = 0x03
            bytes[38] = 0xFF
            bytes[39] = 0xFE
            bytes[1_534] = 1
            bytes[1_535] = 0x34
            bytes[1_536] = 0x12
            bytes[1_557] = 0x78
            bytes[1_558] = 0x56
        }
        let parsed = try Whoop5HistoricalRecordParser.parse(frame)
        guard case .ecg(let ecg) = parsed.payload else { return XCTFail("Expected R16 ECG payload") }
        XCTAssertTrue(ecg.isRaw18Bit)
        XCTAssertEqual(ecg.qualityRaw, 7)
        XCTAssertEqual(ecg.stateBitsRaw, 9)
        XCTAssertEqual(ecg.samplesRaw, [1, -2])
        XCTAssertEqual(ecg.sampleFlagBit6, [1, 0])
        XCTAssertEqual(ecg.sampleFlagBit7, [1, 0])
        XCTAssertEqual(ecg.leadCountRaw, 1)
        XCTAssertEqual(ecg.leadIRaw, [0x1234])
        XCTAssertEqual(ecg.leadQRaw, [0x5678])
    }

    func testHistoricalECGR17PreservesSigned16BitSamples() throws {
        let frame = try makeHistoricalRecordFrame(layout: 17, totalLength: 240) { bytes in
            bytes[32] = 2
            bytes[34] = 0xFE
            bytes[35] = 0xFF
            bytes[36] = 0xE8
            bytes[37] = 0x03
        }
        let parsed = try Whoop5HistoricalRecordParser.parse(frame)
        guard case .ecg(let ecg) = parsed.payload else { return XCTFail("Expected R17 ECG payload") }
        XCTAssertFalse(ecg.isRaw18Bit)
        XCTAssertEqual(ecg.samplesRaw, [-2, 1_000])
        XCTAssertTrue(ecg.sampleFlagBit6.isEmpty)
        XCTAssertTrue(ecg.sampleFlagBit7.isEmpty)
    }

    func testHistoricalR22V9PreservesDeltaDecodedChannelBits() throws {
        let frame = try makeHistoricalRecordFrame(layout: 22, totalLength: 188) { bytes in
            bytes[21] = 9
            bytes[22] = 3
            bytes[31] = 0xE8
            bytes[32] = 0x03
            bytes[35] = 5
            bytes[37] = 0xFE
            bytes[38] = 0xFF
            bytes[137] = 0x34
            bytes[138] = 0x12
            bytes[141] = 7
        }
        let parsed = try Whoop5HistoricalRecordParser.parse(frame)
        guard case .r22(let queued) = parsed.payload else { return XCTFail("Expected R22 queued-channel payload") }
        XCTAssertEqual(queued.innerVersionRaw, 9)
        XCTAssertEqual(queued.innerSubversionRaw, 3)
        XCTAssertEqual(queued.channelRaw, 7)
        XCTAssertEqual(queued.metadataRaw, 0x1234)
        XCTAssertEqual(Array(queued.sampleBitsRaw.prefix(3)), [UInt32(1_000), 1_005, 1_003])
        XCTAssertEqual(queued.sampleBitsRaw.count, 50)
    }

    func testHistoricalR22UnknownVersionPreservesOnlyRawVersionFields() throws {
        let frame = try makeHistoricalRecordFrame(layout: 22, totalLength: 188) { bytes in
            bytes[21] = 8
            bytes[22] = 4
        }
        let parsed = try Whoop5HistoricalRecordParser.parse(frame)
        guard case .r22(let queued) = parsed.payload else { return XCTFail("Expected R22 queued-channel payload") }
        XCTAssertNil(queued.channelRaw)
        XCTAssertNil(queued.metadataRaw)
        XCTAssertTrue(queued.sampleBitsRaw.isEmpty)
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
