import XCTest
@testable import VITALCore

final class WhoopProtocolCaptureTests: XCTestCase {
    private func makeFrame(type: UInt8, sequence: UInt8, command: UInt8, payload: [UInt8] = []) -> [UInt8] {
        var inner = [type, sequence, command] + payload
        while inner.count % 4 != 0 { inner.append(0) }
        let declaredLength = inner.count + 4
        var bytes: [UInt8] = [
            0xAA, 0x01,
            UInt8(declaredLength & 0xFF), UInt8((declaredLength >> 8) & 0xFF),
            0x00, 0x01, 0x00, 0x00
        ]
        let headerCRC = Whoop5FrameDecoder.crc16Modbus(Array(bytes[0..<6]))
        bytes[6] = UInt8(headerCRC & 0xFF)
        bytes[7] = UInt8(headerCRC >> 8)
        bytes.append(contentsOf: inner)
        let payloadCRC = Whoop5FrameDecoder.crc32(inner)
        bytes.append(contentsOf: [
            UInt8(payloadCRC & 0xFF), UInt8((payloadCRC >> 8) & 0xFF),
            UInt8((payloadCRC >> 16) & 0xFF), UInt8(payloadCRC >> 24)
        ])
        return bytes
    }

    private func notification(
        _ bytes: [UInt8],
        at seconds: TimeInterval,
        deviceID: String = "strap-A",
        characteristic: String = Whoop5GATTProfile.notificationCharacteristicUUIDs[0],
        service: String = Whoop5GATTProfile.serviceUUID
    ) -> RawBLEFrame {
        RawBLEFrame(
            receivedAt: Date(timeIntervalSince1970: seconds),
            deviceID: deviceID,
            serviceUUID: service,
            characteristicUUID: characteristic,
            payload: Data(bytes),
            origin: .whoop
        )
    }

    func testReassemblesInterleavedChannelsAndIncludesOnlyHistoryProtocolTypes() {
        let type47 = makeFrame(type: 47, sequence: 10, command: 18, payload: [1, 2, 3, 4])
        let type49 = makeFrame(type: 49, sequence: 11, command: 2, payload: [9, 8, 7])
        let type56 = makeFrame(type: 56, sequence: 12, command: 1, payload: [6, 5])
        let realtime = makeFrame(type: 40, sequence: 13, command: 1, payload: [72, 0x00, 0x04])
        let unrelated = makeFrame(type: 99, sequence: 14, command: 1)
        var corrupt = makeFrame(type: 56, sequence: 15, command: 2)
        corrupt[corrupt.count - 1] ^= 0x80
        let channelA = Whoop5GATTProfile.notificationCharacteristicUUIDs[0]
        let channelB = Whoop5GATTProfile.notificationCharacteristicUUIDs[1]
        let notifications = [
            notification(Array(type47.prefix(7)), at: 1, characteristic: channelA),
            notification(type49, at: 2, characteristic: channelB),
            notification(Array(type47.dropFirst(7)), at: 3, characteristic: channelA),
            notification(realtime, at: 4, characteristic: channelA),
            notification(type56, at: 5, characteristic: channelB),
            notification(unrelated, at: 6, characteristic: channelA),
            notification(corrupt, at: 7, characteristic: channelB),
            notification(type47, at: 8, deviceID: "strap-B", characteristic: channelA)
        ]

        let result = WhoopProtocolCaptureBuilder.build(
            rawNotifications: notifications,
            deviceID: "strap-A",
            modelNumber: "WHOOP 5.0",
            hardwareRevision: "WG50",
            firmwareRevision: "50.41.1.0",
            appVersion: "0.15.3 (build 22)"
        )
        let archive = result.archive
        XCTAssertEqual(archive.frames.map { $0.packetType }, [49, 47, 56])
        XCTAssertEqual(archive.frames[0].rawFrame, Data(type49))
        XCTAssertEqual(archive.frames[1].rawFrame, Data(type47))
        XCTAssertEqual(archive.frames[2].rawFrame, Data(type56))
        XCTAssertEqual(archive.frames[0].characteristicUUID, channelB)
        XCTAssertEqual(archive.summary.notificationsExamined, 7)
        XCTAssertEqual(archive.summary.validFramesDecoded, 5)
        XCTAssertEqual(archive.summary.includedFrames, 3)
        XCTAssertEqual(archive.summary.realtimeFramesExcluded, 1)
        XCTAssertEqual(archive.summary.unrelatedFramesExcluded, 1)
        XCTAssertEqual(archive.summary.invalidFrames, 1)
        XCTAssertEqual(archive.summary.truncatedFrames, 0)
        XCTAssertEqual(archive.firmwareRevision, "50.41.1.0")
    }

    func testCaptureArchiveOmitsPeripheralIdentifierAndRealtimeSamples() throws {
        let frame = makeFrame(type: 49, sequence: 1, command: 1)
        let result = WhoopProtocolCaptureBuilder.build(
            rawNotifications: [notification(frame, at: 1, deviceID: "private-peripheral-id")],
            deviceID: "private-peripheral-id",
            modelNumber: "WHOOP 5.0",
            hardwareRevision: "WG50",
            firmwareRevision: "50.41.1.0",
            appVersion: "0.15.3 (build 22)"
        )
        XCTAssertEqual(result.archive.frames.count, 1)
        let json = String(decoding: try result.archive.jsonData(), as: UTF8.self)
        XCTAssertFalse(json.contains("private-peripheral-id"))
        XCTAssertFalse(json.contains("physiologicalSamples"))
        XCTAssertFalse(json.contains("heartRateBPM"))
        XCTAssertFalse(json.contains("rrIntervals"))
        XCTAssertEqual(result.archive.includedPacketTypes.sorted(), [47, 49, 56])
    }

    func testCaptureFrameLimitIsBoundedAndReported() {
        let one = makeFrame(type: 49, sequence: 1, command: 1)
        let two = makeFrame(type: 49, sequence: 2, command: 2)
        let result = WhoopProtocolCaptureBuilder.build(
            rawNotifications: [notification(one, at: 1), notification(two, at: 2)],
            deviceID: "strap-A",
            modelNumber: nil,
            hardwareRevision: nil,
            firmwareRevision: nil,
            appVersion: "test",
            maximumFrames: 1
        )
        XCTAssertEqual(result.archive.frames.count, 1)
        XCTAssertEqual(result.archive.summary.truncatedFrames, 1)
    }
}
