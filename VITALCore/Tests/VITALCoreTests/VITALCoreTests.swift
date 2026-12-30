import XCTest
@testable import VITALCore

final class VITALCoreTests: XCTestCase {
    func testRMSSDKnownVector() throws {
        let result = try HRVCalculator.rmssd(milliseconds: [800, 810, 790, 805, 795])
        XCTAssertEqual(result, sqrt(206.25), accuracy: 0.001)
    }

    func testLatestHeartRateFieldRoundTripsThroughCodable() throws {
        let original = DailySnapshot(
            date: Date(timeIntervalSince1970: 1_700_000_000),
            latestHeartRateBPM: 74,
            origin: .whoop
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let decoded = try decoder.decode(DailySnapshot.self, from: encoder.encode(original))
        XCTAssertEqual(decoded.latestHeartRateBPM, 74)
        XCTAssertNil(decoded.averageHeartRateBPM)
        XCTAssertEqual(decoded.origin, .whoop)
    }

    func testLegacySnapshotWithoutLatestHeartRateStillDecodes() throws {
        let legacy = """
        {"date":"2023-11-14T22:13:20Z","sampleCounts":{"hrvWindows":0,"restingHeartRateNights":0,"respiratoryRateNights":0},"origin":"whoop"}
        """.data(using: .utf8)!
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let decoded = try decoder.decode(DailySnapshot.self, from: legacy)
        XCTAssertNil(decoded.latestHeartRateBPM)
    }

    func testRMSSDFiltersImplausibleIntervals() throws {
        let result = try HRVCalculator.rmssd(milliseconds: [800, 810, 2_500, 790, 805, 795])
        XCTAssertGreaterThan(result, 0)
    }

    func testRMSSDFailsWithInsufficientValidIntervals() {
        XCTAssertThrowsError(try HRVCalculator.rmssd(milliseconds: [100, 2_500, 800]))
    }

    func testReadinessReturnsScoreWithTwoPersonalMetrics() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let snapshot = DailySnapshot(date: date, hrvRMSSDMilliseconds: 60, restingHeartRateBPM: 50, sampleCounts: .init(hrvWindows: 1, restingHeartRateNights: 1))
        let baseline = PersonalBaseline(
            hrvRMSSD: .init(mean: 50, standardDeviation: 5, sampleCount: 14),
            restingHeartRate: .init(mean: 55, standardDeviation: 3, sampleCount: 14)
        )
        let result = ReadinessEngine.evaluate(snapshot: snapshot, baseline: baseline)
        XCTAssertNotNil(result.score)
        XCTAssertEqual(result.confidence, .medium)
    }

    func testReadinessAbstainsWithInsufficientMetrics() {
        let snapshot = DailySnapshot(date: .now, hrvRMSSDMilliseconds: 60)
        let result = ReadinessEngine.evaluate(snapshot: snapshot, baseline: .init())
        XCTAssertNil(result.score)
        XCTAssertEqual(result.confidence, .low)
    }

    func testReadinessRequiresCurrentSampleCounts() {
        let snapshot = DailySnapshot(
            date: .now,
            hrvRMSSDMilliseconds: 60,
            restingHeartRateBPM: 50,
            sampleCounts: .init()
        )
        let baseline = PersonalBaseline(
            hrvRMSSD: .init(mean: 50, standardDeviation: 5, sampleCount: 14),
            restingHeartRate: .init(mean: 55, standardDeviation: 3, sampleCount: 14)
        )
        let result = ReadinessEngine.evaluate(snapshot: snapshot, baseline: baseline)
        XCTAssertNil(result.score)
    }

    func testEdwardsLoadUsesWeightedZones() {
        let samples = [
            HeartRateMinute(heartRateBPM: 110), // 55% -> 1
            HeartRateMinute(heartRateBPM: 130), // 65% -> 2
            HeartRateMinute(heartRateBPM: 170)  // 85% -> 4
        ]
        XCTAssertEqual(TrainingLoadCalculator.edwardsLoad(minutes: samples, maximumHeartRateBPM: 200), 7)
    }

    func testReadinessRejectsBaselineWithFewerThanSevenSamples() {
        let snapshot = DailySnapshot(
            date: Date(timeIntervalSince1970: 1_700_000_000),
            hrvRMSSDMilliseconds: 60,
            restingHeartRateBPM: 50,
            sampleCounts: .init(hrvWindows: 1, restingHeartRateNights: 1)
        )
        let baseline = PersonalBaseline(
            hrvRMSSD: .init(mean: 50, standardDeviation: 5, sampleCount: 6),
            restingHeartRate: .init(mean: 55, standardDeviation: 3, sampleCount: 6)
        )
        let result = ReadinessEngine.evaluate(snapshot: snapshot, baseline: baseline)
        XCTAssertNil(result.score)
    }

    func testBaselineUsesCompletedNonDemoDaysInRollingWindow() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let end = Date(timeIntervalSince1970: 1_700_000_000)
        let endDay = calendar.startOfDay(for: end)
        let snapshots = (1...8).map { offset in
            DailySnapshot(
                date: calendar.date(byAdding: .day, value: -offset, to: endDay)!,
                hrvRMSSDMilliseconds: Double(40 + offset),
                restingHeartRateBPM: Double(60 - offset) + 1,
                sampleCounts: .init(hrvWindows: 1, restingHeartRateNights: 1),
                origin: .whoop
            )
        } + [
            DailySnapshot(date: endDay, hrvRMSSDMilliseconds: 200, sampleCounts: .init(hrvWindows: 1), origin: .whoop),
            DailySnapshot(date: calendar.date(byAdding: .day, value: -2, to: endDay)!, hrvRMSSDMilliseconds: 99,
                          sampleCounts: .init(hrvWindows: 1), origin: .demo)
        ]

        let baseline = BaselineCalculator.calculate(from: snapshots, endingBefore: end, windowDays: 28, calendar: calendar)
        XCTAssertEqual(baseline.hrvRMSSD?.sampleCount, 8)
        XCTAssertEqual(baseline.hrvRMSSD?.mean ?? 0, 44.5, accuracy: 0.001)
        XCTAssertEqual(baseline.restingHeartRate?.sampleCount, 8)
        XCTAssertEqual(baseline.windowDays, 28)
    }

    func testBaselineRequiresSevenValidDailySamplesPerMetric() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let snapshots = (1...6).map { offset in
            DailySnapshot(date: date.addingTimeInterval(-Double(offset) * 86_400),
                          hrvRMSSDMilliseconds: 50,
                          sampleCounts: .init(hrvWindows: 1), origin: .whoop)
        }
        let baseline = BaselineCalculator.calculate(from: snapshots, endingBefore: date)
        XCTAssertNil(baseline.hrvRMSSD)
    }
}

final class Whoop5ProtocolTests: XCTestCase {
    func testRMSSDDoesNotBridgeRejectedBeat() throws {
        let value = try HRVCalculator.rmssd(milliseconds: [800, 810, 5_000, 900, 910])
        XCTAssertEqual(value, 10, accuracy: 0.001)
    }

    func testReassemblerDropsBadHeaderWithoutWaitingForItsLength() {
        var reassembler = Whoop5FrameReassembler()
        let results = reassembler.append([0xAA, 0x01, 0xFF, 0x00, 0, 0, 0, 0])
        XCTAssertEqual(results, [.failure(.headerChecksumMismatch)])
    }

    private let clientHello: [UInt8] = [
        0xAA, 0x01, 0x08, 0x00, 0x00, 0x01, 0xE6, 0x71,
        0x23, 0x01, 0x91, 0x01, 0x36, 0x3E, 0x5C, 0x8D
    ]

    func testDocumentedClientHelloFrame() throws {
        let frame = try Whoop5FrameDecoder.decode(clientHello)
        XCTAssertEqual(frame.packetType, 35)
        XCTAssertEqual(frame.sequence, 1)
        XCTAssertEqual(frame.command, 0x91)
        XCTAssertEqual(frame.payload, [0x01])
    }

    func testFrameDecoderRejectsTrailingBytes() {
        var extended = clientHello
        extended.append(0x00)
        XCTAssertThrowsError(try Whoop5FrameDecoder.decode(extended)) { error in
            XCTAssertEqual(
                error as? Whoop5FrameError,
                .trailingBytes(expected: clientHello.count, actual: extended.count)
            )
        }
    }

    func testWhoop5GATTProfileExposesOnlyDocumentedNotificationChannels() {
        XCTAssertEqual(Whoop5GATTProfile.notificationCharacteristicUUIDs.count, 4)
        XCTAssertTrue(Whoop5GATTProfile.isNotificationCharacteristic(
            "FD4B0003-CCE1-4033-93CE-002D5875F58A"
        ))
        XCTAssertFalse(Whoop5GATTProfile.isNotificationCharacteristic(
            Whoop5GATTProfile.commandCharacteristicUUID
        ))
    }

    func testNotificationPipelineKeepsChannelsIndependent() {
        var pipeline = Whoop5NotificationPipeline()
        let channelA = Whoop5GATTProfile.notificationCharacteristicUUIDs[0]
        let channelB = Whoop5GATTProfile.notificationCharacteristicUUIDs[1]

        XCTAssertTrue(pipeline.append(
            Array(clientHello.prefix(5)),
            characteristicUUID: channelA
        ).isEmpty)

        let channelBResults = pipeline.append(
            clientHello,
            characteristicUUID: channelB
        )
        XCTAssertEqual(channelBResults.count, 1)
        XCTAssertEqual(try? channelBResults[0].get().packetType, 35)

        let channelAResults = pipeline.append(
            Array(clientHello.dropFirst(5)),
            characteristicUUID: channelA
        )
        XCTAssertEqual(channelAResults.count, 1)
        XCTAssertEqual(try? channelAResults[0].get().packetType, 35)
    }

    func testRejectsCorruptHeaderChecksum() {
        var corrupted = clientHello
        corrupted[4] ^= 0x01
        XCTAssertThrowsError(try Whoop5FrameDecoder.decode(corrupted)) { error in
            XCTAssertEqual(error as? Whoop5FrameError, .headerChecksumMismatch)
        }
    }

    func testRejectsCorruptPayloadChecksum() {
        var corrupted = clientHello
        corrupted[11] ^= 0x01
        XCTAssertThrowsError(try Whoop5FrameDecoder.decode(corrupted)) { error in
            XCTAssertEqual(error as? Whoop5FrameError, .payloadChecksumMismatch)
        }
    }

    func testReassemblesFragmentedNotification() {
        var reassembler = Whoop5FrameReassembler()
        XCTAssertTrue(reassembler.append(Array(clientHello[0..<5])).isEmpty)
        let output = reassembler.append(Array(clientHello[5..<clientHello.count]))
        XCTAssertEqual(output.count, 1)
        XCTAssertEqual(try? output[0].get().packetType, 35)
    }
}

final class Whoop5RealtimeHeartRateParserTests: XCTestCase {
    private func makeType40Frame(
        timestamp: UInt32 = 1_700_000_000,
        subsecond: UInt16 = 123,
        heartRate: UInt8 = 72,
        declaredRRCount: UInt8? = nil,
        rrWords: [UInt16]
    ) throws -> Whoop5Frame {
        let count = declaredRRCount ?? UInt8(rrWords.count)
        var inner: [UInt8] = [40, 7]
        inner.append(contentsOf: [
            UInt8(timestamp & 0xFF),
            UInt8((timestamp >> 8) & 0xFF),
            UInt8((timestamp >> 16) & 0xFF),
            UInt8((timestamp >> 24) & 0xFF),
            UInt8(subsecond & 0xFF),
            UInt8(subsecond >> 8),
            heartRate,
            count
        ])
        for word in rrWords {
            inner.append(UInt8(word & 0xFF))
            inner.append(UInt8(word >> 8))
        }

        let declaredLength = inner.count + 4
        var bytes: [UInt8] = [
            0xAA, 0x01,
            UInt8(declaredLength & 0xFF),
            UInt8((declaredLength >> 8) & 0xFF),
            0x00, 0x00, 0x00, 0x00
        ]
        let headerCRC = Whoop5FrameDecoder.crc16Modbus(Array(bytes[0..<6]))
        bytes[6] = UInt8(headerCRC & 0xFF)
        bytes[7] = UInt8(headerCRC >> 8)
        bytes.append(contentsOf: inner)
        let bodyCRC = Whoop5FrameDecoder.crc32(inner)
        bytes.append(contentsOf: [
            UInt8(bodyCRC & 0xFF),
            UInt8((bodyCRC >> 8) & 0xFF),
            UInt8((bodyCRC >> 16) & 0xFF),
            UInt8((bodyCRC >> 24) & 0xFF)
        ])
        return try Whoop5FrameDecoder.decode(bytes)
    }

    func testParsesTimestampHeartRateAndRRMilliseconds() throws {
        let frame = try makeType40Frame(rrWords: [1_024, 800])
        let result = try Whoop5RealtimeHeartRateParser.parse(frame)

        XCTAssertEqual(result.rawTimestampSeconds, 1_700_000_000)
        XCTAssertEqual(result.timestamp.timeIntervalSince1970, 1_700_000_000, accuracy: 0.001)
        XCTAssertEqual(result.deviceSubsecondField, 123)
        XCTAssertEqual(result.heartRateBPM, 72)
        XCTAssertEqual(result.rrRawWords, [1_024, 800])
        XCTAssertEqual(result.rrIntervalsMilliseconds, [1_024, 800])
    }

    func testOmitsZeroRRWordsButPreservesRawWords() throws {
        let frame = try makeType40Frame(rrWords: [0, 1_024])
        let result = try Whoop5RealtimeHeartRateParser.parse(frame)

        XCTAssertEqual(result.rrRawWords, [0, 1_024])
        XCTAssertEqual(result.rrIntervalsMilliseconds, [1_024])
    }

    func testRejectsWrongPacketType() throws {
        let frame = try Whoop5FrameDecoder.decode([
            0xAA, 0x01, 0x08, 0x00, 0x00, 0x01, 0xE6, 0x71,
            0x23, 0x01, 0x91, 0x01, 0x36, 0x3E, 0x5C, 0x8D
        ])
        XCTAssertThrowsError(try Whoop5RealtimeHeartRateParser.parse(frame)) { error in
            XCTAssertEqual(error as? Whoop5RealtimeHeartRateError, .unsupportedPacketType(35))
        }
    }

    func testRejectsRRCountBeyondCompleteWordsBeforeCRC() throws {
        let frame = try makeType40Frame(declaredRRCount: 2, rrWords: [1_024])
        XCTAssertThrowsError(try Whoop5RealtimeHeartRateParser.parse(frame)) { error in
            XCTAssertEqual(
                error as? Whoop5RealtimeHeartRateError,
                .truncatedRRData(expectedWords: 2, availableWords: 1)
            )
        }
    }
}

final class StandardHeartRateParserTests: XCTestCase {
    func testParsesHeartRateAndRRIntervals() throws {
        let result = try StandardHeartRateParser.parse([0x10, 0x48, 0x00, 0x04, 0xC0, 0x03])
        XCTAssertEqual(result.heartRateBPM, 72)
        XCTAssertEqual(result.rrIntervalsMilliseconds.count, 2)
        XCTAssertEqual(result.rrIntervalsMilliseconds[0], 1_000, accuracy: 0.001)
        XCTAssertEqual(result.rrIntervalsMilliseconds[1], 937.5, accuracy: 0.001)
    }

    func testPreservesRawRRWordsAndBluetoothSIGDefaultUnit() throws {
        let result = try StandardHeartRateParser.parse([0x10, 0x48, 0x00, 0x04])
        XCTAssertEqual(result.rrRawWords, [1_024])
        XCTAssertEqual(result.rrIntervalUnit, .bluetoothSIG1024HzTicks)
        XCTAssertEqual(result.rrIntervalsMilliseconds[0], 1_000, accuracy: 0.001)
    }

    func testWhoop5ProfileReadsStandardCharacteristicRRWordsAsMilliseconds() throws {
        // WHOOP 5 firmware 50.41.1.0 uses the raw word directly as milliseconds on 0x2A37.
        let result = try StandardHeartRateParser.parse(
            [0x10, 0x48, 0x20, 0x03, 0x2A, 0x03],
            rrIntervalUnit: .whoop5Milliseconds
        )
        XCTAssertEqual(result.rrRawWords, [800, 810])
        XCTAssertEqual(result.rrIntervalUnit, .whoop5Milliseconds)
        XCTAssertEqual(result.rrIntervalsMilliseconds, [800, 810])
    }

    func testParsesUInt16HeartRateAndOptionalEnergy() throws {
        let result = try StandardHeartRateParser.parse([0x09, 0x2C, 0x01, 0x0A, 0x00])
        XCTAssertEqual(result.heartRateBPM, 300)
        XCTAssertEqual(result.energyExpendedKiloJoules, 10)
    }

    func testDetectsTruncatedRRData() {
        XCTAssertThrowsError(try StandardHeartRateParser.parse([0x10, 0x48, 0x00, 0x04, 0x01]))
    }
}


final class HRVWindowAnalyzerTests: XCTestCase {
    func testCalculatesRMSSDFromThirtyAcceptedAdjacentRRIntervals() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let samples = (0..<30).map { index in
            PhysiologicalSample(
                timestamp: start.addingTimeInterval(Double(index)),
                kind: .rrIntervalMilliseconds,
                value: index.isMultiple(of: 2) ? 800 : 810,
                unit: "ms",
                origin: .whoop,
                quality: .accepted,
                deviceID: "strap-A"
            )
        }

        let result = HRVWindowAnalyzer.analyze(samples: samples)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.rmssdMilliseconds ?? 0, 10, accuracy: 0.001)
        XCTAssertEqual(result?.intervalCount, 30)
        XCTAssertEqual(result?.successivePairCount, 29)
    }

    func testRejectedIntervalBreaksAdjacencyInsteadOfBridging() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        var samples = (0..<15).map { index in
            PhysiologicalSample(
                timestamp: start.addingTimeInterval(Double(index)),
                kind: .rrIntervalMilliseconds,
                value: 800 + Double(index % 2) * 10,
                unit: "ms",
                origin: .whoop,
                quality: .accepted,
                deviceID: "strap-A"
            )
        }
        samples.append(
            PhysiologicalSample(
                timestamp: start.addingTimeInterval(15),
                kind: .rrIntervalMilliseconds,
                value: 3_000,
                unit: "ms",
                origin: .whoop,
                quality: .rejected,
                deviceID: "strap-A"
            )
        )
        samples.append(contentsOf: (16..<31).map { index in
            PhysiologicalSample(
                timestamp: start.addingTimeInterval(Double(index)),
                kind: .rrIntervalMilliseconds,
                value: 800 + Double(index % 2) * 10,
                unit: "ms",
                origin: .whoop,
                quality: .accepted,
                deviceID: "strap-A"
            )
        })

        XCTAssertNil(HRVWindowAnalyzer.analyze(samples: samples))
    }

    func testAnalyzerDoesNotMixSamplesFromDifferentDevices() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let samples = (0..<30).map { index in
            PhysiologicalSample(
                timestamp: start.addingTimeInterval(Double(index)),
                kind: .rrIntervalMilliseconds,
                value: 800 + Double(index % 2) * 10,
                unit: "ms",
                origin: .whoop,
                quality: .accepted,
                deviceID: index < 15 ? "strap-A" : "strap-B"
            )
        }

        XCTAssertNil(HRVWindowAnalyzer.analyze(samples: samples))
    }

    func testAnalyzerDoesNotMixUnlabelledSamplesWithNamedDeviceSamples() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let samples = (0..<30).map { index in
            PhysiologicalSample(
                timestamp: start.addingTimeInterval(Double(index)),
                kind: .rrIntervalMilliseconds,
                value: 800 + Double(index % 2) * 10,
                unit: "ms",
                origin: .whoop,
                quality: .accepted,
                deviceID: index < 15 ? "strap-A" : nil
            )
        }

        // The latest group is unlabeled and has only 15 intervals. It must not be
        // combined with the 15 intervals from the named strap to satisfy the gate.
        XCTAssertNil(HRVWindowAnalyzer.analyze(samples: samples))
    }

    func testAnalyzerRequiresEnoughSamplesInsideConfiguredWindow() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let samples = (0..<30).map { index in
            PhysiologicalSample(
                timestamp: start.addingTimeInterval(Double(index) * 10),
                kind: .rrIntervalMilliseconds,
                value: 800,
                unit: "ms",
                origin: .whoop,
                quality: .accepted,
                deviceID: "strap-A"
            )
        }

        XCTAssertNil(HRVWindowAnalyzer.analyze(samples: samples))
    }
}

final class RRIntervalSequenceTrackerTests: XCTestCase {
    func testIndicesContinueAcrossPacketsWithTheSameTimestamp() {
        var tracker = RRIntervalSequenceTracker()
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)

        let first = tracker.makeSamples(
            intervalsMilliseconds: [800, 810],
            timestamp: timestamp,
            deviceID: "strap-A",
            sourceFrameID: UUID()
        )
        let second = tracker.makeSamples(
            intervalsMilliseconds: [820, 830],
            timestamp: timestamp,
            deviceID: "strap-A",
            sourceFrameID: UUID()
        )

        XCTAssertEqual(first.map { $0.sequenceIndex ?? -1 }, [0, 1])
        XCTAssertEqual(second.map { $0.sequenceIndex ?? -1 }, [2, 3])
        XCTAssertTrue((first + second).allSatisfy { $0.timestamp == timestamp })
    }

    func testSequenceIndicesAreIndependentPerDevice() {
        var tracker = RRIntervalSequenceTracker()
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)

        let strapAFirst = tracker.makeSamples(
            intervalsMilliseconds: [800, 810], timestamp: timestamp, deviceID: "strap-A"
        )
        let strapBFirst = tracker.makeSamples(
            intervalsMilliseconds: [900, 910], timestamp: timestamp, deviceID: "strap-B"
        )
        let strapASecond = tracker.makeSamples(
            intervalsMilliseconds: [820], timestamp: timestamp, deviceID: "strap-A"
        )

        XCTAssertEqual(strapAFirst.map { $0.sequenceIndex ?? -1 }, [0, 1])
        XCTAssertEqual(strapBFirst.map { $0.sequenceIndex ?? -1 }, [0, 1])
        XCTAssertEqual(strapASecond.first?.sequenceIndex, 2)
    }

    func testRestoreResumesAfterHighestPersistedIndexAndKeepsHighWaterMark() {
        var tracker = RRIntervalSequenceTracker()
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let stored = [
            PhysiologicalSample(
                timestamp: timestamp, kind: .rrIntervalMilliseconds, value: 800, unit: "ms",
                origin: .whoop, quality: .accepted, deviceID: "strap-A", sequenceIndex: 2
            ),
            PhysiologicalSample(
                timestamp: timestamp, kind: .rrIntervalMilliseconds, value: 900, unit: "ms",
                origin: .whoop, quality: .accepted, deviceID: "strap-B", sequenceIndex: 10
            )
        ]

        tracker.restore(from: stored)
        tracker.restore(from: Array(stored.prefix(1)))

        let strapA = tracker.makeSamples(intervalsMilliseconds: [810], timestamp: timestamp, deviceID: "strap-A")
        let strapB = tracker.makeSamples(intervalsMilliseconds: [910], timestamp: timestamp, deviceID: "strap-B")

        XCTAssertEqual(strapA.first?.sequenceIndex, 3)
        XCTAssertEqual(strapB.first?.sequenceIndex, 11)
    }

    func testAnalyzerRetainsPacketArrivalOrderForSameSecondRRValues() {
        var tracker = RRIntervalSequenceTracker()
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let values = (0..<30).map { $0.isMultiple(of: 2) ? 800.0 : 810.0 }

        let firstPacket = tracker.makeSamples(
            intervalsMilliseconds: Array(values[..<15]),
            timestamp: timestamp,
            deviceID: "strap-A"
        )
        let secondPacket = tracker.makeSamples(
            intervalsMilliseconds: Array(values[15...]),
            timestamp: timestamp,
            deviceID: "strap-A"
        )

        // Deliberately reverse input arrival in memory: the persisted sequence index
        // must reconstruct the original order when timestamps tie at whole seconds.
        let result = HRVWindowAnalyzer.analyze(
            samples: Array(secondPacket.reversed()) + Array(firstPacket.reversed())
        )

        XCTAssertEqual(result?.rmssdMilliseconds ?? 0, 10, accuracy: 0.001)
        XCTAssertEqual(result?.intervalCount, 30)
        XCTAssertEqual(result?.successivePairCount, 29)
    }

    func testRejectedIntervalsStillConsumeTheirSequencePosition() {
        var tracker = RRIntervalSequenceTracker()
        let samples = tracker.makeSamples(
            intervalsMilliseconds: [800, 3_000, 810],
            timestamp: Date(timeIntervalSince1970: 1_700_000_000),
            deviceID: "strap-A"
        )

        XCTAssertEqual(samples.map { $0.sequenceIndex ?? -1 }, [0, 1, 2])
        XCTAssertEqual(samples.map(\.quality), [.accepted, .rejected, .accepted])
    }
}

final class HRVTimeDomainAnalyzerTests: XCTestCase {
    private func makeSamples(
        count: Int,
        intervalAt: (Int) -> Double,
        timestampStep: TimeInterval = 1,
        deviceIDAt: (Int) -> String? = { _ in "whoop-5" },
        rejectedIndices: Set<Int> = []
    ) -> [PhysiologicalSample] {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        return (0..<count).map { index in
            PhysiologicalSample(
                timestamp: start.addingTimeInterval(Double(index) * timestampStep),
                kind: .rrIntervalMilliseconds,
                value: intervalAt(index),
                unit: "ms",
                origin: .whoop,
                quality: rejectedIndices.contains(index) ? .rejected : .accepted,
                deviceID: deviceIDAt(index),
                sequenceIndex: index
            )
        }
    }

    func testCalculatesFiveMinuteTimeDomainMetrics() {
        let samples = makeSamples(count: 300) { index in
            index.isMultiple(of: 2) ? 800 : 810
        }

        let result = HRVTimeDomainAnalyzer.analyze(samples: samples)

        XCTAssertNotNil(result)
        XCTAssertEqual(result?.meanRRMilliseconds ?? 0, 805, accuracy: 0.001)
        XCTAssertEqual(result?.medianRRMilliseconds ?? 0, 805, accuracy: 0.001)
        XCTAssertEqual(result?.rmssdMilliseconds ?? 0, 10, accuracy: 0.001)
        XCTAssertEqual(result?.pRR20Percent ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(result?.pRR50Percent ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(result?.intervalCount, 300)
        XCTAssertEqual(result?.successivePairCount, 299)
        XCTAssertEqual(result?.rejectedIntervalCount, 0)
        XCTAssertEqual(result?.acceptedFraction ?? 0, 1, accuracy: 0.001)
        XCTAssertEqual(result?.windowDurationSeconds ?? 0, 299, accuracy: 0.001)
        XCTAssertGreaterThan(result?.sdrrMilliseconds ?? 0, 5)
        XCTAssertGreaterThan(result?.coefficientOfVariationPercent ?? 0, 0)
    }

    func testPoincareAxesMatchRotatedSuccessiveRRPairCoordinates() {
        let pattern = [800.0, 810, 790, 820, 780, 830]
        let samples = makeSamples(count: 300) { index in
            pattern[index % pattern.count]
        }

        let result = HRVTimeDomainAnalyzer.analyze(samples: samples)
        let intervals = samples.map(\.value)
        let differenceCoordinates = zip(intervals, intervals.dropFirst()).map { previous, current in
            (previous - current) / sqrt(2.0)
        }
        let identityCoordinates = zip(intervals, intervals.dropFirst()).map { previous, current in
            (previous + current) / sqrt(2.0)
        }

        func referenceSampleSD(_ values: [Double]) -> Double {
            let mean = values.reduce(0, +) / Double(values.count)
            let variance = values.reduce(0.0) { partial, value in
                let delta = value - mean
                return partial + delta * delta
            } / Double(values.count - 1)
            return sqrt(variance)
        }

        let expectedSD1 = referenceSampleSD(differenceCoordinates)
        let expectedSD2 = referenceSampleSD(identityCoordinates)

        XCTAssertEqual(result?.sd1Milliseconds ?? 0, expectedSD1, accuracy: 0.0001)
        XCTAssertEqual(result?.sd2Milliseconds ?? 0, expectedSD2, accuracy: 0.0001)
        XCTAssertEqual(result?.sd1Sd2Ratio ?? 0, expectedSD1 / expectedSD2, accuracy: 0.0001)
        XCTAssertEqual(result?.successivePairCount, 299)
    }

    func testCalculatesPRR20AndPRR50FromSuccessiveDifferences() {
        let samples = makeSamples(count: 300) { index in
            index.isMultiple(of: 2) ? 800 : 870
        }

        let result = HRVTimeDomainAnalyzer.analyze(samples: samples)

        XCTAssertEqual(result?.rmssdMilliseconds ?? 0, 70, accuracy: 0.001)
        XCTAssertEqual(result?.pRR20Percent ?? 0, 100, accuracy: 0.001)
        XCTAssertEqual(result?.pRR50Percent ?? 0, 100, accuracy: 0.001)
    }

    func testRejectedIntervalsBreakAdjacencyWithoutBridging() {
        let samples = makeSamples(
            count: 300,
            intervalAt: { $0.isMultiple(of: 2) ? 800 : 810 },
            rejectedIndices: [150]
        )

        let result = HRVTimeDomainAnalyzer.analyze(samples: samples)

        XCTAssertNotNil(result)
        XCTAssertEqual(result?.intervalCount, 299)
        XCTAssertEqual(result?.rejectedIntervalCount, 1)
        XCTAssertEqual(result?.successivePairCount, 297)
        XCTAssertEqual(result?.rmssdMilliseconds ?? 0, 10, accuracy: 0.001)
        XCTAssertGreaterThan(result?.sd1Milliseconds ?? 0, 0)
        XCTAssertEqual(result?.sd2Milliseconds ?? -1, 0, accuracy: 0.001)
        XCTAssertNil(result?.sd1Sd2Ratio)
    }

    func testRequiresAtLeastFourMinutesOfObservedCoverage() {
        let samples = makeSamples(count: 180) { _ in 800 }
        XCTAssertNil(HRVTimeDomainAnalyzer.analyze(samples: samples))
    }

    func testRejectsWindowWithTooManyRejectedIntervals() {
        let rejected = Set(0..<70)
        let samples = makeSamples(
            count: 300,
            intervalAt: { _ in 800 },
            rejectedIndices: rejected
        )
        XCTAssertNil(HRVTimeDomainAnalyzer.analyze(samples: samples))
    }

    func testDoesNotMixSamplesFromDifferentDevices() {
        let samples = makeSamples(
            count: 300,
            intervalAt: { $0.isMultiple(of: 2) ? 800 : 810 },
            deviceIDAt: { $0 < 150 ? "strap-A" : "strap-B" }
        )
        XCTAssertNil(HRVTimeDomainAnalyzer.analyze(samples: samples))
    }

    func testRejectsInvalidAnalyzerConfiguration() {
        let samples = makeSamples(count: 300) { _ in 800 }
        XCTAssertNil(HRVTimeDomainAnalyzer.analyze(samples: samples, windowSeconds: .infinity))
        XCTAssertNil(HRVTimeDomainAnalyzer.analyze(samples: samples, minimumAcceptedFraction: 1.1))
        XCTAssertNil(HRVTimeDomainAnalyzer.analyze(samples: samples, minimumDurationSeconds: 301))
    }
}

final class VITALDataArchiveTests: XCTestCase {
    func testJSONArchiveRoundTripsSnapshotsSamplesAndRawPayloads() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let frameID = UUID()
        let snapshot = DailySnapshot(date: date, latestHeartRateBPM: 72, origin: .whoop)
        let sample = PhysiologicalSample(
            timestamp: date,
            kind: .heartRateBPM,
            value: 72,
            unit: "bpm",
            origin: .whoop,
            quality: .accepted,
            deviceID: "strap-A",
            sourceFrameID: frameID
        )
        let rawFrame = RawBLEFrame(
            id: frameID,
            receivedAt: date,
            deviceID: "strap-A",
            serviceUUID: "180D",
            characteristicUUID: "2A37",
            payload: Data([0x10, 0x48, 0x00]),
            origin: .whoop
        )

        let archive = VITALDataArchive(
            appVersion: "0.5.0",
            exportedAt: date,
            snapshots: [snapshot],
            samples: [sample],
            rawFrames: [rawFrame]
        )
        let decoded = try VITALDataArchive.decodeJSON(archive.jsonData())

        XCTAssertEqual(decoded.archiveType, "vital-data-archive")
        XCTAssertEqual(decoded.schemaVersion, VITALDataArchive.currentSchemaVersion)
        XCTAssertEqual(decoded.snapshots.count, 1)
        XCTAssertEqual(decoded.samples.first?.value, 72)
        XCTAssertEqual(decoded.rawFrames.first?.payload, Data([0x10, 0x48, 0x00]))
    }

    func testArchiveRejectsUnsupportedSchemaVersion() throws {
        let archive = VITALDataArchive(
            appVersion: "0.5.0",
            snapshots: [],
            samples: [],
            rawFrames: []
        )
        let data = try archive.jsonData()
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        object["schemaVersion"] = 99
        let incompatible = try JSONSerialization.data(withJSONObject: object)

        XCTAssertThrowsError(try VITALDataArchive.decodeJSON(incompatible)) { error in
            XCTAssertEqual(error as? VITALDataArchiveError, .unsupportedSchemaVersion(99))
        }
    }

    func testArchiveExcludesDemoAndSimulatedData() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let real = DailySnapshot(date: date, origin: .whoop)
        let demo = DailySnapshot(date: date.addingTimeInterval(86_400), origin: .demo)
        let simulated = PhysiologicalSample(
            timestamp: date,
            kind: .heartRateBPM,
            value: 100,
            unit: "bpm",
            origin: .simulated,
            quality: .simulated
        )

        let archive = VITALDataArchive(
            appVersion: "0.5.0",
            snapshots: [real, demo],
            samples: [simulated],
            rawFrames: []
        )

        XCTAssertEqual(archive.snapshots.count, 1)
        XCTAssertTrue(archive.samples.isEmpty)
    }
}

final class TrainingLoadAnalyzerTests: XCTestCase {
    func testCalculatesEdwardsLoadFromTwoFullyObservedMinutes() {
        let start = Date(timeIntervalSince1970: 1_700_000_040)
        let samples = (0..<120).map { index in
            PhysiologicalSample(
                timestamp: start.addingTimeInterval(Double(index)),
                kind: .heartRateBPM,
                value: 150,
                unit: "bpm",
                origin: .whoop,
                quality: .accepted,
                deviceID: "strap-A"
            )
        }

        let result = TrainingLoadAnalyzer.analyze(samples: samples, maximumHeartRateBPM: 200)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.edwardsPoints ?? 0, 6, accuracy: 0.001)
        XCTAssertEqual(result?.observedMinutes, 2)
        XCTAssertEqual(result?.samplesUsed, 120)
    }

    func testRejectsPartiallyObservedMinuteInsteadOfGuessingLoad() {
        let start = Date(timeIntervalSince1970: 1_700_000_040)
        let samples = (0..<30).map { index in
            PhysiologicalSample(
                timestamp: start.addingTimeInterval(Double(index)),
                kind: .heartRateBPM,
                value: 150,
                unit: "bpm",
                origin: .whoop,
                quality: .accepted,
                deviceID: "strap-A"
            )
        }

        XCTAssertNil(TrainingLoadAnalyzer.analyze(samples: samples, maximumHeartRateBPM: 200))
    }

    func testRejectsMinuteWithLongObservationGap() {
        let start = Date(timeIntervalSince1970: 1_700_000_040)
        let samples = (0..<60).map { index in
            let offset = index < 20 ? Double(index) : Double(index + 10)
            return PhysiologicalSample(
                timestamp: start.addingTimeInterval(offset),
                kind: .heartRateBPM,
                value: 150,
                unit: "bpm",
                origin: .whoop,
                quality: .accepted,
                deviceID: "strap-A"
            )
        }

        XCTAssertNil(TrainingLoadAnalyzer.analyze(samples: samples, maximumHeartRateBPM: 200))
    }

    func testRejectsDemoAndSimulatedHeartRateSamples() {
        let start = Date(timeIntervalSince1970: 1_700_000_040)
        let samples = (0..<60).map { index in
            PhysiologicalSample(
                timestamp: start.addingTimeInterval(Double(index)),
                kind: .heartRateBPM,
                value: 150,
                unit: "bpm",
                origin: index.isMultiple(of: 2) ? .demo : .simulated,
                quality: .simulated,
                deviceID: "simulator"
            )
        }

        XCTAssertNil(TrainingLoadAnalyzer.analyze(samples: samples, maximumHeartRateBPM: 200))
    }

    func testTrainingLoadDoesNotCombineSamplesFromDifferentDevices() {
        let start = Date(timeIntervalSince1970: 1_700_000_040)
        let samples = (0..<60).map { index in
            PhysiologicalSample(
                timestamp: start.addingTimeInterval(Double(index)),
                kind: .heartRateBPM,
                value: 150,
                unit: "bpm",
                origin: .whoop,
                quality: .accepted,
                deviceID: index < 30 ? "strap-A" : "strap-B"
            )
        }

        // The latest device has only half a minute of samples; the other device
        // cannot be used to fill its missing coverage.
        XCTAssertNil(TrainingLoadAnalyzer.analyze(samples: samples, maximumHeartRateBPM: 200))
    }

    func testRejectsUnreasonableMaximumHeartRate() {
        let start = Date(timeIntervalSince1970: 1_700_000_040)
        let samples = (0..<60).map { index in
            PhysiologicalSample(
                timestamp: start.addingTimeInterval(Double(index)),
                kind: .heartRateBPM,
                value: 150,
                unit: "bpm",
                origin: .whoop,
                quality: .accepted,
                deviceID: "strap-A"
            )
        }

        XCTAssertNil(TrainingLoadAnalyzer.analyze(samples: samples, maximumHeartRateBPM: 20))
    }
}

final class DailySnapshotRepositoryTests: XCTestCase {
    func testUpsertReplacesSameCalendarDayAndPersists() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("VITALTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let firstDate = calendar.date(from: DateComponents(year: 2023, month: 11, day: 15, hour: 9))!
        let secondDate = firstDate.addingTimeInterval(6 * 60 * 60)
        let repository = try DailySnapshotRepository(directoryURL: directory)

        try await repository.upsert(DailySnapshot(date: firstDate, hrvRMSSDMilliseconds: 48, origin: .whoop), calendar: calendar)
        try await repository.upsert(DailySnapshot(date: secondDate, hrvRMSSDMilliseconds: 55, origin: .whoop), calendar: calendar)

        let stored = try await repository.allSnapshots()
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored.first?.hrvRMSSDMilliseconds, 55)
        XCTAssertEqual(stored.first?.date, secondDate)
    }
}

final class SQLiteRepositoryTests: XCTestCase {
    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("VITALSQLiteTests-\(UUID().uuidString)", isDirectory: true)
    }

    func testSQLitePersistsSamplesAndRawFramesButRejectsSimulation() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try DailySnapshotRepository(directoryURL: directory)
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let frameID = UUID()
        let realSample = PhysiologicalSample(
            timestamp: timestamp,
            kind: .heartRateBPM,
            value: 72,
            unit: "bpm",
            origin: .whoop,
            quality: .accepted,
            deviceID: "test-device",
            sourceFrameID: frameID
        )
        let demoSample = PhysiologicalSample(
            timestamp: timestamp,
            kind: .heartRateBPM,
            value: 99,
            unit: "bpm",
            origin: .simulated,
            quality: .simulated,
            deviceID: PhysiologicalSampleSimulator.deviceID
        )
        let realFrame = RawBLEFrame(
            id: frameID,
            receivedAt: timestamp,
            deviceID: "test-device",
            serviceUUID: "180D",
            characteristicUUID: "2A37",
            payload: Data([0x00, 0x48]),
            origin: .whoop
        )
        let demoFrame = RawBLEFrame(
            receivedAt: timestamp,
            deviceID: "simulator",
            serviceUUID: "180D",
            characteristicUUID: "2A37",
            payload: Data([0x00, 0x63]),
            origin: .simulated
        )

        let savedSamples = try await repository.save(samples: [realSample, demoSample])
        let savedFrames = try await repository.save(rawFrames: [realFrame, demoFrame])
        let whoopSampleCount = try await repository.sampleCount(origin: .whoop)
        let simulatedSampleCount = try await repository.sampleCount(origin: .simulated)
        let rawFrameCount = try await repository.rawFrameCount()
        XCTAssertEqual(savedSamples, 1)
        XCTAssertEqual(savedFrames, 1)
        XCTAssertEqual(whoopSampleCount, 1)
        XCTAssertEqual(simulatedSampleCount, 0)
        XCTAssertEqual(rawFrameCount, 1)

        let stored = try await repository.samples(
            kind: .heartRateBPM,
            from: timestamp.addingTimeInterval(-1),
            to: timestamp.addingTimeInterval(1),
            origin: .whoop
        )
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored.first?.value, 72)
        XCTAssertEqual(stored.first?.sourceFrameID, frameID)

        let storedFrames = try await repository.rawFrames(origin: .whoop)
        XCTAssertEqual(storedFrames.count, 1)
        XCTAssertEqual(storedFrames.first?.id, frameID)
        XCTAssertEqual(storedFrames.first?.payload, Data([0x00, 0x48]))
    }

    func testRecordBatchAtomicallyStoresSnapshotSamplesAndFrame() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try DailySnapshotRepository(directoryURL: directory)
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let frameID = UUID()
        let snapshot = DailySnapshot(date: timestamp, latestHeartRateBPM: 68, origin: .whoop)
        let sample = PhysiologicalSample(
            timestamp: timestamp,
            kind: .heartRateBPM,
            value: 68,
            unit: "bpm",
            origin: .whoop,
            quality: .accepted,
            deviceID: "test-device",
            sourceFrameID: frameID
        )
        let frame = RawBLEFrame(
            id: frameID,
            receivedAt: timestamp,
            deviceID: "test-device",
            serviceUUID: "180D",
            characteristicUUID: "2A37",
            payload: Data([0x00, 0x44]),
            origin: .whoop
        )

        try await repository.recordBatch(snapshot: snapshot, samples: [sample], rawFrames: [frame])

        let snapshots = try await repository.allSnapshots()
        let samples = try await repository.sampleCount(origin: .whoop)
        let frames = try await repository.rawFrameCount()
        XCTAssertEqual(snapshots.count, 1)
        XCTAssertEqual(samples, 1)
        XCTAssertEqual(frames, 1)
    }

    func testHistoricalChunkAndOpaqueCursorCommitAtomicallyAndSurviveReopen() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let deviceID = "whoop-5-test"
        let frameID = UUID()
        let sample = PhysiologicalSample(
            timestamp: timestamp,
            kind: .heartRateBPM,
            value: 72,
            unit: "bpm",
            origin: .whoop,
            quality: .accepted,
            deviceID: deviceID,
            sourceFrameID: frameID
        )
        let matchingFrame = RawBLEFrame(
            id: frameID,
            receivedAt: timestamp,
            deviceID: deviceID,
            serviceUUID: Whoop5GATTProfile.serviceUUID,
            characteristicUUID: Whoop5GATTProfile.notificationCharacteristicUUIDs[0],
            payload: Data([0xAA, 0x01]),
            origin: .whoop
        )
        let otherDeviceFrame = RawBLEFrame(
            receivedAt: timestamp,
            deviceID: "another-device",
            serviceUUID: Whoop5GATTProfile.serviceUUID,
            characteristicUUID: Whoop5GATTProfile.notificationCharacteristicUUIDs[0],
            payload: Data([0x01]),
            origin: .whoop
        )
        let simulatedSample = PhysiologicalSample(
            timestamp: timestamp,
            kind: .heartRateBPM,
            value: 180,
            unit: "bpm",
            origin: .simulated,
            quality: .simulated,
            deviceID: deviceID
        )
        let cursor = Data([0x00, 0xFF, 0x10, 0x80, 0x00, 0x7F, 0x01, 0xFE])

        do {
            let repository = try DailySnapshotRepository(directoryURL: directory)
            try await repository.commitSyncBatch(
                deviceID: deviceID,
                samples: [sample, simulatedSample],
                rawFrames: [matchingFrame, otherDeviceFrame],
                cursor: cursor,
                committedAt: timestamp
            )
            let sampleCount = try await repository.sampleCount(origin: .whoop)
            let frameCount = try await repository.rawFrameCount()
            XCTAssertEqual(sampleCount, 1)
            XCTAssertEqual(frameCount, 1)
        }

        let reopened = try DailySnapshotRepository(directoryURL: directory)
        let optionalState = try await reopened.syncState(for: deviceID)
        let state = try XCTUnwrap(optionalState)
        XCTAssertEqual(state.deviceID, deviceID)
        XCTAssertEqual(state.lastSeenAt, timestamp)
        XCTAssertEqual(state.lastSyncAt, timestamp)
        XCTAssertEqual(state.cursor, cursor)
        XCTAssertEqual(state.updatedAt, timestamp)
        let reopenedSampleCount = try await reopened.sampleCount(origin: .whoop)
        let reopenedFrameCount = try await reopened.rawFrameCount()
        XCTAssertEqual(reopenedSampleCount, 1)
        XCTAssertEqual(reopenedFrameCount, 1)
    }

    func testSyncBatchRejectsEmptyDeviceID() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try DailySnapshotRepository(directoryURL: directory)
        do {
            try await repository.commitSyncBatch(
                deviceID: "  ",
                samples: [],
                rawFrames: [],
                cursor: Data([0x01])
            )
            XCTFail("Expected an empty device ID to be rejected")
        } catch let error as VITALStorageError {
            XCTAssertEqual(error, .invalidValue("ID dispositivo vuoto"))
        }
    }

    func testArchiveImportDeduplicatesAndPreservesExistingDailySnapshots() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try DailySnapshotRepository(directoryURL: directory)

        let firstDay = Date(timeIntervalSince1970: 1_700_000_000)
        let secondDay = firstDay.addingTimeInterval(86_400)
        let localSnapshot = DailySnapshot(date: firstDay, latestHeartRateBPM: 60, origin: .whoop)
        let archivedReplacement = DailySnapshot(date: firstDay, latestHeartRateBPM: 99, origin: .whoop)
        let archivedNewDay = DailySnapshot(date: secondDay, latestHeartRateBPM: 72, origin: .whoop)
        try await repository.upsert(localSnapshot)

        let frameID = UUID()
        let sampleOne = PhysiologicalSample(
            timestamp: firstDay,
            kind: .heartRateBPM,
            value: 60,
            unit: "bpm",
            origin: .whoop,
            quality: .accepted,
            deviceID: "strap-A",
            sourceFrameID: frameID
        )
        let sampleTwo = PhysiologicalSample(
            timestamp: secondDay,
            kind: .heartRateBPM,
            value: 72,
            unit: "bpm",
            origin: .whoop,
            quality: .accepted,
            deviceID: "strap-A"
        )
        let frame = RawBLEFrame(
            id: frameID,
            receivedAt: firstDay,
            deviceID: "strap-A",
            serviceUUID: "180D",
            characteristicUUID: "2A37",
            payload: Data([0x10, 0x48, 0x00]),
            origin: .whoop
        )
        let archive = VITALDataArchive(
            appVersion: "0.7.0",
            snapshots: [archivedReplacement, archivedNewDay],
            samples: [sampleOne, sampleTwo],
            rawFrames: [frame]
        )

        let firstImport = try await repository.importArchive(archive)
        XCTAssertEqual(firstImport.snapshotsAdded, 1)
        XCTAssertEqual(firstImport.samplesAdded, 2)
        XCTAssertEqual(firstImport.rawFramesAdded, 1)

        let secondImport = try await repository.importArchive(archive)
        XCTAssertEqual(secondImport.snapshotsAdded, 0)
        XCTAssertEqual(secondImport.samplesAdded, 0)
        XCTAssertEqual(secondImport.rawFramesAdded, 0)

        let storedSnapshots = try await repository.allSnapshots()
        XCTAssertEqual(storedSnapshots.count, 2)
        XCTAssertEqual(storedSnapshots.first?.latestHeartRateBPM, 60)
        XCTAssertEqual(storedSnapshots.last?.latestHeartRateBPM, 72)
        let storedSampleCount = try await repository.sampleCount(origin: .whoop)
        let storedRawFrameCount = try await repository.rawFrameCount()
        XCTAssertEqual(storedSampleCount, 2)
        XCTAssertEqual(storedRawFrameCount, 1)
    }

    func testLegacyJSONSnapshotsAreMigratedAndPreservedAsBackup() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let snapshot = DailySnapshot(
            date: Date(timeIntervalSince1970: 1_700_000_000),
            latestHeartRateBPM: 71,
            origin: .whoop
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let legacyURL = directory.appendingPathComponent("daily-snapshots.json")
        try encoder.encode([snapshot]).write(to: legacyURL)

        let repository = try DailySnapshotRepository(directoryURL: directory)
        let restored = try await repository.allSnapshots()

        XCTAssertEqual(restored.count, 1)
        XCTAssertEqual(restored.first?.latestHeartRateBPM, 71)
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent("vital.sqlite").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent("daily-snapshots.json.migrated").path))
    }

    func testSimulatorProducesDeterministicExplicitlySimulatedSamples() {
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let first = PhysiologicalSampleSimulator.makeBatch(at: timestamp, sequence: 12)
        let second = PhysiologicalSampleSimulator.makeBatch(at: timestamp, sequence: 12)

        XCTAssertEqual(first.timestamp, second.timestamp)
        XCTAssertEqual(first.heartRateBPM, second.heartRateBPM)
        XCTAssertEqual(first.rrIntervalsMilliseconds, second.rrIntervalsMilliseconds)
        XCTAssertTrue((25...240).contains(first.heartRateBPM))
        XCTAssertEqual(first.samples.count, 5)
        XCTAssertTrue(first.samples.allSatisfy { $0.origin == .simulated && $0.quality == .simulated })
        XCTAssertEqual(first.samples.filter { $0.kind == .rrIntervalMilliseconds }.count, 4)
    }
}


final class Whoop5HistoricalRecordParserTests: XCTestCase {
    private func put16(_ v: UInt16, _ b: inout [UInt8], _ i: Int) {
        b[i] = UInt8(v & 0xFF); b[i + 1] = UInt8(v >> 8)
    }
    private func put32(_ v: UInt32, _ b: inout [UInt8], _ i: Int) {
        b[i] = UInt8(v & 0xFF); b[i + 1] = UInt8((v >> 8) & 0xFF)
        b[i + 2] = UInt8((v >> 16) & 0xFF); b[i + 3] = UInt8(v >> 24)
    }
    private func makeFrame(
        layout: UInt8, length: Int, configure: (inout [UInt8]) -> Void = { _ in }
    ) throws -> Whoop5Frame {
        var b = [UInt8](repeating: 0, count: length)
        b[8] = 47; b[9] = layout; b[10] = 0x80
        put32(1_234, &b, 11); put32(1_700_000_000, &b, 15)
        configure(&b)
        let inner = Array(b[8..<(length - 4)])
        b[0] = 0xAA; b[1] = 0x01; put16(UInt16(inner.count + 4), &b, 2)
        put16(Whoop5FrameDecoder.crc16Modbus(Array(b[0..<6])), &b, 6)
        put32(Whoop5FrameDecoder.crc32(inner), &b, length - 4)
        return try Whoop5FrameDecoder.decode(b)
    }

    func testR18DecodesOnlyDeclaredRawRRWords() throws {
        let frame = try makeFrame(layout: 18, length: 124) { b in
            b[22] = 72; b[23] = 2
            self.put16(1_024, &b, 24); self.put16(0, &b, 26); b[36] = 0x55
        }
        let r = try Whoop5HistoricalRecordParser.parse(frame)
        XCTAssertEqual(r.header?.recordIndex, 1_234)
        XCTAssertEqual(r.header?.timestampSeconds, 1_700_000_000)
        guard case .r18(let s) = r.payload else { return XCTFail("Expected R18") }
        XCTAssertEqual(s.heartRateBPM, 72)
        XCTAssertEqual(s.rrRawWords, [1_024, 0])
        XCTAssertEqual(s.rrIntervalsMilliseconds, [1_024])
        XCTAssertEqual(s.qualityFlagsRaw, 0x55)
    }

    func testR18RejectsRRCountAboveFour() throws {
        let f = try makeFrame(layout: 18, length: 124) { b in b[23] = 5 }
        XCTAssertThrowsError(try Whoop5HistoricalRecordParser.parse(f)) { e in
            XCTAssertEqual(e as? Whoop5HistoricalRecordError, .invalidCount(layout: 18, field: "rrCount", actual: 5, maximum: 4))
        }
    }

    func testFirmware504410PolicyDecodesOnlyObservedR18Envelope() throws {
        let capturedShape = try makeFrame(layout: 18, length: 124) { b in
            self.put32(1_234, &b, 11)
            self.put32(1_700_000_000, &b, 15)
            b[22] = 75
            b[23] = 2
            self.put16(720, &b, 24)
            self.put16(735, &b, 26)
            b[36] = 0x02
        }

        let parsed = try Whoop5HistoricalRecordParser.parse(
            capturedShape, policy: .firmware504410R18
        )
        XCTAssertEqual(parsed.header?.layout, 18)
        XCTAssertEqual(parsed.header?.marker, 0x80)
        XCTAssertEqual(parsed.header?.recordIndex, 1_234)
        XCTAssertEqual(parsed.header?.timestampSeconds, 1_700_000_000)
        guard case .r18(let summary) = parsed.payload else {
            return XCTFail("Expected target-firmware R18 diagnostic decode")
        }
        XCTAssertEqual(summary.heartRateBPM, 75)
        XCTAssertEqual(summary.rrRawWords, [720, 735])

        let unvalidatedLayout = try makeFrame(layout: 20, length: 2_140)
        let opaque = try Whoop5HistoricalRecordParser.parse(
            unvalidatedLayout, policy: .firmware504410R18
        )
        XCTAssertNil(opaque.header)
        XCTAssertEqual(opaque.payload, .opaque)
    }

    func testFirmware504410PolicyRequiresObservedR18Marker() throws {
        let unexpectedMarker = try makeFrame(layout: 18, length: 124) { b in
            b[10] = 0x81
            b[22] = 75
            b[23] = 1
            self.put16(720, &b, 24)
        }
        let parsed = try Whoop5HistoricalRecordParser.parse(
            unexpectedMarker, policy: .firmware504410R18
        )
        XCTAssertNil(parsed.header)
        XCTAssertEqual(parsed.payload, .opaque)
    }

    func testR20UsesSlotCountAndKeepsSignedOpticalCodesRaw() throws {
        let f = try makeFrame(layout: 20, length: 2_140) { b in
            b[26] = 2
            self.put32(UInt32(bitPattern: -100), &b, 47)
            self.put32(200, &b, 51)
            self.put32(300, &b, 247)
            self.put32(UInt32(bitPattern: -400), &b, 251)
        }
        let r = try Whoop5HistoricalRecordParser.parse(f)
        guard case .r20(let blocks) = r.payload else { return XCTFail("Expected R20") }
        XCTAssertEqual(blocks.count, 5)
        XCTAssertEqual(blocks[0].samplesA, [-100, 200])
        XCTAssertEqual(blocks[0].samplesB, [300, -400])
        XCTAssertTrue(blocks[1].samplesA.isEmpty)
    }

    func testR20RejectsCountAboveFifty() throws {
        let f = try makeFrame(layout: 20, length: 2_140) { b in b[26] = 51 }
        XCTAssertThrowsError(try Whoop5HistoricalRecordParser.parse(f)) { e in
            XCTAssertEqual(e as? Whoop5HistoricalRecordError, .invalidCount(layout: 20, field: "opticalSlotCount", actual: 51, maximum: 50))
        }
    }

    func testR21KeepsAccelerometerAndGyroscopeCountsIndependent() throws {
        let f = try makeFrame(layout: 21, length: 1_244) { b in
            self.put16(2, &b, 24); self.put16(1, &b, 630)
            self.put16(UInt16(bitPattern: -10), &b, 28)
            self.put16(20, &b, 228); self.put16(30, &b, 428)
            self.put16(40, &b, 30); self.put16(50, &b, 230); self.put16(60, &b, 430)
            self.put16(70, &b, 640); self.put16(80, &b, 840); self.put16(90, &b, 1_040)
        }
        let r = try Whoop5HistoricalRecordParser.parse(f)
        guard case .r21(let imu) = r.payload else { return XCTFail("Expected R21") }
        XCTAssertEqual(imu.accelerometerSamples, [
            Whoop5IMUVector(x: -10, y: 20, z: 30),
            Whoop5IMUVector(x: 40, y: 50, z: 60)
        ])
        XCTAssertEqual(imu.gyroscopeSamples, [Whoop5IMUVector(x: 70, y: 80, z: 90)])
    }

    func testR21RejectsAxisCountAboveOneHundred() throws {
        let f = try makeFrame(layout: 21, length: 1_244) { b in self.put16(101, &b, 24) }
        XCTAssertThrowsError(try Whoop5HistoricalRecordParser.parse(f)) { e in
            XCTAssertEqual(e as? Whoop5HistoricalRecordError, .invalidCount(layout: 21, field: "accelerometerCount", actual: 101, maximum: 100))
        }
    }

    func testR26ReconstructsRawBaseAndSignedDeltas() throws {
        let f = try makeFrame(layout: 26, length: 88) { b in
            self.put32(100_000, &b, 23)
            self.put16(UInt16(bitPattern: 10), &b, 27)
            self.put16(UInt16(bitPattern: -5), &b, 29)
        }
        let r = try Whoop5HistoricalRecordParser.parse(f)
        guard case .r26(let optical) = r.payload else { return XCTFail("Expected R26") }
        XCTAssertEqual(optical.reconstructedRawSamples.count, 25)
        XCTAssertEqual(optical.reconstructedRawSamples[0], 100_000)
        XCTAssertEqual(optical.reconstructedRawSamples[1], 100_010)
        XCTAssertEqual(optical.reconstructedRawSamples[2], 100_005)
    }

    func testFirmware504410R26PolicyRequiresObservedEnvelope() throws {
        let valid = try makeFrame(layout: 26, length: 88) { b in
            self.put16(25, &b, 19)
            self.put16(42, &b, 21)
            self.put32(147_954, &b, 23)
            self.put16(UInt16(bitPattern: 190), &b, 27)
            self.put16(UInt16(bitPattern: -462), &b, 29)
        }
        let parsed = try Whoop5HistoricalRecordParser.parse(
            valid, policy: .firmware504410R18R26
        )
        XCTAssertEqual(parsed.header?.layout, 26)
        guard case .r26(let optical) = parsed.payload else {
            return XCTFail("Expected target-firmware R26 decode")
        }
        XCTAssertEqual(optical.rawBaseValue, 147_954)
        XCTAssertEqual(optical.reconstructedRawSamples[1], 148_144)
        XCTAssertEqual(optical.reconstructedRawSamples[2], 147_682)

        let wrongMarker = try makeFrame(layout: 26, length: 88) { b in b[10] = 0x81 }
        let rejectedMarker = try Whoop5HistoricalRecordParser.parse(
            wrongMarker, policy: .firmware504410R18R26
        )
        XCTAssertNil(rejectedMarker.header)
        XCTAssertEqual(rejectedMarker.payload, .opaque)

        let wrongLength = try makeFrame(layout: 26, length: 89)
        let rejectedLength = try Whoop5HistoricalRecordParser.parse(
            wrongLength, policy: .firmware504410R18R26
        )
        XCTAssertNil(rejectedLength.header)
        XCTAssertEqual(rejectedLength.payload, .opaque)

        let r20 = try makeFrame(layout: 20, length: 2_140)
        let rejectedR20 = try Whoop5HistoricalRecordParser.parse(
            r20, policy: .firmware504410R18R26
        )
        XCTAssertNil(rejectedR20.header)
        XCTAssertEqual(rejectedR20.payload, .opaque)
    }

    func testUnknownAndLengthMismatchedLayoutsStayOpaque() throws {
        let unknown = try makeFrame(layout: 19, length: 80)
        let u = try Whoop5HistoricalRecordParser.parse(unknown)
        XCTAssertNil(u.header); XCTAssertEqual(u.payload, .opaque)
        let mismatch = try makeFrame(layout: 18, length: 125)
        let m = try Whoop5HistoricalRecordParser.parse(mismatch)
        XCTAssertNil(m.header); XCTAssertEqual(m.payload, .opaque)
        XCTAssertEqual(m.rawFrame.count, 125)
    }

    func testRejectsWrongPacketTypeAndRevalidatesEnvelope() throws {
        let live = try Whoop5FrameDecoder.decode([
            0xAA, 0x01, 0x08, 0x00, 0x00, 0x01, 0xE6, 0x71,
            0x23, 0x01, 0x91, 0x01, 0x36, 0x3E, 0x5C, 0x8D
        ])
        XCTAssertThrowsError(try Whoop5HistoricalRecordParser.parse(live)) { e in
            XCTAssertEqual(e as? Whoop5HistoricalRecordError, .unsupportedPacketType(35))
        }
        var invalid = try makeFrame(layout: 18, length: 124).rawBytes
        invalid[invalid.count - 1] ^= 1
        let forged = Whoop5Frame(packetType: 47, sequence: 0, command: 18, payload: [], rawBytes: invalid)
        XCTAssertThrowsError(try Whoop5HistoricalRecordParser.parse(forged))
    }
}


final class WhoopHistoricalRecordPersistenceTests: XCTestCase {
    private func put16(_ v: UInt16, _ b: inout [UInt8], _ i: Int) {
        b[i] = UInt8(v & 0xFF); b[i + 1] = UInt8(v >> 8)
    }
    private func put32(_ v: UInt32, _ b: inout [UInt8], _ i: Int) {
        b[i] = UInt8(v & 0xFF); b[i + 1] = UInt8((v >> 8) & 0xFF)
        b[i + 2] = UInt8((v >> 16) & 0xFF); b[i + 3] = UInt8(v >> 24)
    }
    private func makeStoredRecord(deviceID: String = "whoop-archive-test") throws -> StoredWhoopHistoricalRecord {
        var b = [UInt8](repeating: 0, count: 124)
        b[8] = 47; b[9] = 18; b[10] = 0x80
        put32(1_234, &b, 11); put32(1_700_000_000, &b, 15)
        b[22] = 71; b[23] = 1; put16(1_024, &b, 24)
        let inner = Array(b[8..<120])
        b[0] = 0xAA; b[1] = 0x01; put16(UInt16(inner.count + 4), &b, 2)
        put16(Whoop5FrameDecoder.crc16Modbus(Array(b[0..<6])), &b, 6)
        put32(Whoop5FrameDecoder.crc32(inner), &b, 120)
        let parsed = try Whoop5HistoricalRecordParser.parse(Whoop5FrameDecoder.decode(b))
        return StoredWhoopHistoricalRecord(
            deviceID: deviceID, receivedAt: Date(timeIntervalSince1970: 1_700_000_100),
            serviceUUID: Whoop5GATTProfile.serviceUUID,
            characteristicUUID: Whoop5GATTProfile.notificationCharacteristicUUIDs[0],
            record: parsed
        )
    }
    private func makeStoredR26Record(
        deviceID: String = "whoop-r26-archive-test",
        recordIndex: UInt32 = 1_234,
        timestampSeconds: UInt32 = 1_700_000_000,
        burstCounter: UInt16 = 39,
        rawBaseValue: UInt32 = 147_954,
        firstDelta: Int16 = 190,
        secondDelta: Int16 = -462,
        onWristSummaryRaw: UInt8 = 1,
        signalAcceptanceRaw: UInt8 = 0
    ) throws -> StoredWhoopHistoricalRecord {
        var b = [UInt8](repeating: 0, count: 88)
        b[8] = 47; b[9] = 26; b[10] = 0x80
        put32(recordIndex, &b, 11)
        put32(timestampSeconds, &b, 15)
        put16(25, &b, 19)
        put16(burstCounter, &b, 21)
        put32(rawBaseValue, &b, 23)
        put16(UInt16(bitPattern: firstDelta), &b, 27)
        put16(UInt16(bitPattern: secondDelta), &b, 29)
        put32(0x3BC8_0000, &b, 75)
        put16(2_912, &b, 79)
        b[81] = onWristSummaryRaw
        b[82] = signalAcceptanceRaw
        b[83] = 0

        let inner = Array(b[8..<84])
        b[0] = 0xAA; b[1] = 0x01
        put16(UInt16(inner.count + 4), &b, 2)
        put16(Whoop5FrameDecoder.crc16Modbus(Array(b[0..<6])), &b, 6)
        put32(Whoop5FrameDecoder.crc32(inner), &b, 84)

        let parsed = try Whoop5HistoricalRecordParser.parse(
            Whoop5FrameDecoder.decode(b),
            policy: .firmware504410R18R26
        )
        return StoredWhoopHistoricalRecord(
            deviceID: deviceID,
            receivedAt: Date(timeIntervalSince1970: TimeInterval(timestampSeconds) + 10),
            serviceUUID: Whoop5GATTProfile.serviceUUID,
            characteristicUUID: Whoop5GATTProfile.notificationCharacteristicUUIDs[0],
            record: parsed,
            decoderVersion: 2
        )
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    func testHistoricalRecordsDeduplicateAndSurviveDatabaseReopen() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let record = try makeStoredRecord()
        do {
            let repository = try DailySnapshotRepository(directoryURL: directory)
            try await repository.save(historicalRecords: [record, record])
            let count = try await repository.historicalRecordCount()
            XCTAssertEqual(count, 1)
        }
        let reopened = try DailySnapshotRepository(directoryURL: directory)
        let records = try await reopened.historicalRecords(deviceID: record.deviceID, limit: 10)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records.first?.layout, 18)
        XCTAssertEqual(records.first?.recordIndex, 1_234)
        XCTAssertEqual(records.first?.timestampSeconds, 1_700_000_000)
        XCTAssertEqual(records.first?.rawFrame, record.rawFrame)
        XCTAssertEqual(records.first?.payload, record.payload)
    }

    func testHistoricalSyncBatchCommitsRecordsAndCursorTogether() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let record = try makeStoredRecord()
        let cursor = Data([0x00, 0xFF, 0x10, 0x80, 0x01, 0xFE, 0x7F, 0xAA])
        do {
            let repository = try DailySnapshotRepository(directoryURL: directory)
            try await repository.commitHistoricalSyncBatch(
                deviceID: record.deviceID, historicalRecords: [record],
                cursor: cursor, committedAt: record.receivedAt
            )
        }
        let reopened = try DailySnapshotRepository(directoryURL: directory)
        let state = try await reopened.syncState(for: record.deviceID)
        let count = try await reopened.historicalRecordCount(deviceID: record.deviceID)
        XCTAssertEqual(state?.cursor, cursor)
        XCTAssertEqual(count, 1)
    }

    func testPreviouslyOpaqueR18RecordCanBeRedecodedWithoutReplacingRawFrame() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = try makeStoredRecord()
        let frame = try Whoop5FrameDecoder.decode(Array(source.rawFrame))
        let opaqueParsed = try Whoop5HistoricalRecordParser.parse(frame, policy: .opaqueOnly)
        let opaque = StoredWhoopHistoricalRecord(
            id: source.id,
            deviceID: source.deviceID,
            receivedAt: source.receivedAt,
            serviceUUID: source.serviceUUID,
            characteristicUUID: source.characteristicUUID,
            record: opaqueParsed,
            decoderVersion: 1
        )
        let repository = try DailySnapshotRepository(directoryURL: directory)
        try await repository.save(historicalRecords: [opaque])

        let targetParsed = try Whoop5HistoricalRecordParser.parse(
            frame, policy: .firmware504410R18
        )
        let refreshed = StoredWhoopHistoricalRecord(
            id: opaque.id,
            deviceID: opaque.deviceID,
            receivedAt: opaque.receivedAt,
            serviceUUID: opaque.serviceUUID,
            characteristicUUID: opaque.characteristicUUID,
            record: targetParsed,
            decoderVersion: 2
        )
        try await repository.updateDecodedHistoricalRecords([refreshed])

        let reopened = try DailySnapshotRepository(directoryURL: directory)
        let records = try await reopened.historicalRecords(deviceID: source.deviceID, limit: 10)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records.first?.id, source.id)
        XCTAssertEqual(records.first?.rawFrame, source.rawFrame)
        XCTAssertEqual(records.first?.receivedAt, source.receivedAt)
        XCTAssertEqual(records.first?.serviceUUID, source.serviceUUID)
        XCTAssertEqual(records.first?.characteristicUUID, source.characteristicUUID)
        XCTAssertEqual(records.first?.decoderVersion, 2)
        XCTAssertEqual(records.first?.recordIndex, 1_234)
        guard let stored = records.first, case .r18(let summary) = stored.payload else {
            return XCTFail("Expected persisted R18 decoding")
        }
        XCTAssertEqual(summary.heartRateBPM, 71)
    }

    func testR26DiagnosticsReportRawCoverageAcrossBurstsAndIndexGaps() throws {
        let records = [
            try makeStoredR26Record(
                recordIndex: 100, timestampSeconds: 1_700_000_000,
                burstCounter: 39, rawBaseValue: 100_000,
                onWristSummaryRaw: 1
            ),
            try makeStoredR26Record(
                recordIndex: 101, timestampSeconds: 1_700_000_001,
                burstCounter: 39, rawBaseValue: 200_000,
                onWristSummaryRaw: 1, signalAcceptanceRaw: 1
            ),
            try makeStoredR26Record(
                recordIndex: 110, timestampSeconds: 1_700_000_010,
                burstCounter: 44, rawBaseValue: 150_000,
                firstDelta: Int16.max, secondDelta: Int16.min,
                onWristSummaryRaw: 0
            )
        ]

        guard let diagnostics = Whoop5R26OpticalAnalyzer.analyze(records: records) else {
            return XCTFail("Expected R26 raw diagnostics")
        }
        XCTAssertEqual(diagnostics.recordCount, 3)
        XCTAssertEqual(diagnostics.rawSampleCount, 75)
        XCTAssertEqual(diagnostics.distinctBurstCount, 2)
        XCTAssertEqual(diagnostics.recordTransitionCount, 2)
        XCTAssertEqual(diagnostics.consecutiveRecordTransitions, 1)
        XCTAssertEqual(diagnostics.minimumBaseCode, 100_000)
        XCTAssertEqual(diagnostics.medianBaseCode ?? 0, 150_000, accuracy: 0.001)
        XCTAssertEqual(diagnostics.maximumBaseCode, 200_000)
        XCTAssertEqual(diagnostics.minimumReconstructedCode, 99_728)
        XCTAssertEqual(diagnostics.medianReconstructedCode ?? 0, 149_999, accuracy: 0.001)
        XCTAssertEqual(diagnostics.maximumReconstructedCode, 200_190)
        XCTAssertEqual(diagnostics.positiveDeltaCount, 3)
        XCTAssertEqual(diagnostics.negativeDeltaCount, 3)
        XCTAssertEqual(diagnostics.zeroDeltaCount, 66)
        XCTAssertEqual(diagnostics.saturatedPositiveDeltaCount, 1)
        XCTAssertEqual(diagnostics.saturatedNegativeDeltaCount, 1)
        XCTAssertEqual(diagnostics.nonzeroOnWristSummaryCount, 2)
        XCTAssertEqual(diagnostics.nonzeroSignalAcceptanceCount, 1)
        XCTAssertEqual(diagnostics.nonzeroPaddingCount, 0)
    }

    func testPreviouslyOpaqueR26RecordCanBeRedecodedAndSurvivesDatabaseAndArchiveRoundTrips() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = try makeStoredR26Record()
        let frame = try Whoop5FrameDecoder.decode(Array(source.rawFrame))
        let opaqueParsed = try Whoop5HistoricalRecordParser.parse(frame, policy: .opaqueOnly)
        let opaque = StoredWhoopHistoricalRecord(
            id: source.id,
            deviceID: source.deviceID,
            receivedAt: source.receivedAt,
            serviceUUID: source.serviceUUID,
            characteristicUUID: source.characteristicUUID,
            record: opaqueParsed,
            decoderVersion: 1
        )

        do {
            let repository = try DailySnapshotRepository(directoryURL: directory)
            try await repository.save(historicalRecords: [opaque])
            let targetParsed = try Whoop5HistoricalRecordParser.parse(
                frame, policy: .firmware504410R18R26
            )
            let refreshed = StoredWhoopHistoricalRecord(
                id: opaque.id,
                deviceID: opaque.deviceID,
                receivedAt: opaque.receivedAt,
                serviceUUID: opaque.serviceUUID,
                characteristicUUID: opaque.characteristicUUID,
                record: targetParsed,
                decoderVersion: 2
            )
            try await repository.updateDecodedHistoricalRecords([refreshed])
        }

        let reopened = try DailySnapshotRepository(directoryURL: directory)
        let records = try await reopened.historicalRecords(deviceID: source.deviceID, limit: 10)
        XCTAssertEqual(records.count, 1)
        guard let stored = records.first else {
            return XCTFail("Expected the persisted R26 record")
        }
        XCTAssertEqual(stored.id, source.id)
        XCTAssertEqual(stored.rawFrame, source.rawFrame)
        XCTAssertEqual(stored.receivedAt, source.receivedAt)
        XCTAssertEqual(stored.serviceUUID, source.serviceUUID)
        XCTAssertEqual(stored.characteristicUUID, source.characteristicUUID)
        XCTAssertEqual(stored.decoderVersion, 2)
        XCTAssertEqual(stored.recordIndex, 1_234)
        guard case .r26(let optical) = stored.payload else {
            return XCTFail("Expected persisted R26 decoding")
        }
        XCTAssertEqual(optical.burstCounter, 39)
        XCTAssertEqual(optical.rawBaseValue, 147_954)
        XCTAssertEqual(
            Array(optical.reconstructedRawSamples.prefix(3)),
            [147_954, 148_144, 147_682]
        )

        let archive = VITALDataArchive(
            appVersion: "0.16.19 (build 42)",
            snapshots: [],
            samples: [],
            rawFrames: [],
            historicalRecords: records
        )
        let archiveRoundTrip = try VITALDataArchive.decodeJSON(archive.jsonData())
        XCTAssertEqual(archiveRoundTrip.historicalRecords.count, 1)
        guard let archivedRecord = archiveRoundTrip.historicalRecords.first else {
            return XCTFail("Expected R26 record in portable archive")
        }
        XCTAssertEqual(archivedRecord.rawFrame, source.rawFrame)
        XCTAssertEqual(archivedRecord.payload, source.payload)
        XCTAssertEqual(archivedRecord.decoderVersion, 2)
    }

    func testCompletedHistoricalChunkBatchPersistsEndMetadataAndRecordsTogether() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let record = try makeStoredRecord(deviceID: "device-A")
        let endFramePayload = Data([0xAA, 0x01, 0x10, 0x00, 0x31, 0x07, 0x02, 0x03])
        let endFrame = RawBLEFrame(
            receivedAt: Date(timeIntervalSince1970: 1_700_000_101),
            deviceID: record.deviceID,
            serviceUUID: record.serviceUUID,
            characteristicUUID: record.characteristicUUID,
            payload: endFramePayload,
            origin: .whoop
        )
        let repository = try DailySnapshotRepository(directoryURL: directory)

        try await repository.recordBatch(
            snapshot: nil, samples: [], rawFrames: [endFrame], historicalRecords: [record]
        )

        let storedRecords = try await repository.historicalRecords(deviceID: record.deviceID, limit: 10)
        let storedFrames = try await repository.rawFrames(origin: .whoop)
        XCTAssertEqual(storedRecords.count, 1)
        XCTAssertTrue(storedFrames.contains { $0.payload == endFramePayload && $0.deviceID == record.deviceID })
    }

    func testArchiveRoundTripsAndDeduplicatesHistoricalRecords() async throws {
        let record = try makeStoredRecord()
        let archive = VITALDataArchive(
            appVersion: "0.16.5 (build 28)", snapshots: [], samples: [],
            rawFrames: [], historicalRecords: [record],
            userSettings: VITALUserSettings(maximumHeartRateBPM: 188)
        )
        let decoded = try VITALDataArchive.decodeJSON(archive.jsonData())
        XCTAssertEqual(decoded.schemaVersion, 3)
        XCTAssertEqual(decoded.historicalRecords.count, 1)
        XCTAssertEqual(decoded.historicalRecords.first?.rawFrame, record.rawFrame)
        XCTAssertEqual(decoded.userSettings?.maximumHeartRateBPM, 188)

        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try DailySnapshotRepository(directoryURL: directory)
        let first = try await repository.importArchive(decoded)
        let second = try await repository.importArchive(decoded)
        let count = try await repository.historicalRecordCount()
        XCTAssertEqual(first.historicalRecordsAdded, 1)
        XCTAssertEqual(second.historicalRecordsAdded, 0)
        XCTAssertEqual(count, 1)
    }

    func testVersionTwoArchiveWithoutUserSettingsRemainsImportable() throws {
        let legacy = """
        {"archiveType":"vital-data-archive","schemaVersion":2,"appVersion":"0.16.0","exportedAt":"2026-12-22T00:00:00Z","snapshots":[],"samples":[],"rawFrames":[],"historicalRecords":[]}
        """.data(using: .utf8)!
        let archive = try VITALDataArchive.decodeJSON(legacy)
        XCTAssertEqual(archive.schemaVersion, 2)
        XCTAssertNil(archive.userSettings)
    }

    func testArchiveRejectsInvalidMaximumHeartRateSetting() {
        let archive = VITALDataArchive(
            appVersion: "test",
            snapshots: [],
            samples: [],
            rawFrames: [],
            userSettings: VITALUserSettings(maximumHeartRateBPM: 99)
        )

        XCTAssertThrowsError(try archive.validateForImport()) { error in
            XCTAssertEqual(error as? VITALDataArchiveError, .invalidMaximumHeartRate(99))
        }
    }

    func testArchivedMaximumHeartRateOnlyRestoresAnUnsetOrInvalidLocalValue() {
        let settings = VITALUserSettings(maximumHeartRateBPM: 188)

        XCTAssertEqual(settings.maximumHeartRateToRestore(existingValue: nil), 188)
        XCTAssertEqual(settings.maximumHeartRateToRestore(existingValue: 0), 188)
        XCTAssertEqual(settings.maximumHeartRateToRestore(existingValue: 250), 188)
        XCTAssertNil(settings.maximumHeartRateToRestore(existingValue: 185))
        XCTAssertNil(VITALUserSettings().maximumHeartRateToRestore(existingValue: nil))
    }

    func testVersionOneArchiveWithoutHistoricalRecordsRemainsImportable() throws {
        let legacy = """
        {"archiveType":"vital-data-archive","schemaVersion":1,"appVersion":"0.12.0","exportedAt":"2026-12-22T00:00:00Z","snapshots":[],"samples":[],"rawFrames":[]}
        """.data(using: .utf8)!
        let archive = try VITALDataArchive.decodeJSON(legacy)
        XCTAssertEqual(archive.schemaVersion, 1)
        XCTAssertTrue(archive.historicalRecords.isEmpty)
    }
}
