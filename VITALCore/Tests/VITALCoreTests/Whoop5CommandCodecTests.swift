import XCTest
@testable import VITALCore

final class Whoop5CommandCodecTests: XCTestCase {
    func testClientHelloIsTheKnownValidSixteenByteFrame() throws {
        let expected: [UInt8] = [
            0xAA, 0x01, 0x08, 0x00, 0x00, 0x01, 0xE6, 0x71,
            0x23, 0x01, 0x91, 0x01, 0x36, 0x3E, 0x5C, 0x8D
        ]
        XCTAssertEqual(Whoop5CommandCodec.clientHelloFrame, expected)
        let decoded = try Whoop5FrameDecoder.decode(Whoop5CommandCodec.clientHelloFrame)
        XCTAssertEqual(decoded.packetType, 35)
        XCTAssertEqual(decoded.sequence, 1)
        XCTAssertEqual(decoded.command, 145)
        XCTAssertEqual(decoded.payload, [1])
    }

    func testHistoryRequestUsesCommand22AndZeroBody() throws {
        let bytes = Whoop5CommandCodec.historyRequestFrame(sequence: 7)
        let decoded = try Whoop5FrameDecoder.decode(bytes)
        XCTAssertEqual(decoded.packetType, 35)
        XCTAssertEqual(decoded.sequence, 7)
        XCTAssertEqual(decoded.command, 22)
        XCTAssertEqual(decoded.payload, [0])
    }

    func testHistoryAcknowledgementEchoesAllEightTokenBytes() throws {
        let token = Data([0x10, 0x20, 0x30, 0x40, 0x51, 0x62, 0x73, 0x84])
        let bytes = try Whoop5CommandCodec.historyAcknowledgementFrame(sequence: 9, endToken: token)
        let decoded = try Whoop5FrameDecoder.decode(bytes)
        XCTAssertEqual(decoded.command, 23)
        XCTAssertEqual(decoded.sequence, 9)
        XCTAssertEqual(decoded.payload, [1] + Array(token))
    }

    func testAcknowledgementRejectsTruncatedOrExpandedToken() {
        XCTAssertThrowsError(try Whoop5CommandCodec.historyAcknowledgementFrame(sequence: 1, endToken: Data([1, 2, 3])))
        XCTAssertThrowsError(try Whoop5CommandCodec.historyAcknowledgementFrame(sequence: 1, endToken: Data(repeating: 0, count: 9)))
    }

    func testCommandResponsePreservesOriginSequenceAndUnknownResult() {
        let frame = Whoop5Frame(
            packetType: 36, sequence: 44, command: 145,
            payload: [1, 0xFE, 0xAA], rawBytes: []
        )
        let response = Whoop5CommandCodec.response(from: frame)
        XCTAssertEqual(response, Whoop5CommandResponse(
            command: 145, originSequence: 1, result: 0xFE, body: [0xAA]
        ))
    }
}