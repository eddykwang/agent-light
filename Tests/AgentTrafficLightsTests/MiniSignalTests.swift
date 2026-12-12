import Darwin
import XCTest
@testable import AgentTrafficLights

final class MiniSignalTests: XCTestCase {
    func testLEDTestsCheckStatusColorsRGBAndACompleteTurn() {
        let status = MiniSignalLEDTest.statusColors.steps(brightness: 100)
        XCTAssertEqual(status.map(\.output), [.status(.red), .status(.yellow), .status(.green),
                                              .status(.red), .status(.yellow), .status(.green)])
        let channels = MiniSignalLEDTest.rgbChannels.steps(brightness: 100)
        XCTAssertEqual(channels.map(\.output), [.status(.red), .status(.green), .blue])
        let turn = MiniSignalLEDTest.agentTurn.steps(brightness: 100)
        XCTAssertEqual(turn.map(\.output), [.status(.green), .status(.yellow), .status(.green), .status(.off), .status(.green)])
        XCTAssertEqual(turn.suffix(2).map(\.duration), [MiniSignalCompletionFlashTiming.gap, MiniSignalCompletionFlashTiming.green])
    }

    func testBrightnessComparisonShowsTheSameColorAtBothScheduleLevels() {
        let comparison = MiniSignalLEDTest.dayNightBrightness.steps(brightness: 200)
        XCTAssertEqual(comparison.map(\.output), [.status(.green), .status(.green)])
        XCTAssertEqual(comparison.map(\.brightness), [200, 30])
        XCTAssertEqual(comparison.map(\.duration), [.seconds(2), .seconds(2)])
    }

    @MainActor
    func testLEDTestCancellationStopsSendingColors() async {
        var colors: [MiniSignalLEDTest.Output] = []
        let task = Task {
            try await MiniSignalLEDTest.statusColors.play(brightness: 32) {
                colors.append($0.output)
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        do {
            try await task.value
            XCTFail("An interrupted LED test should cancel")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(colors, [.status(.red)])
    }

    func testWorkingStaysLitAcrossSlowCollectorCycles() {
        let started = Date(timeIntervalSince1970: 100)
        var heartbeat = MiniSignalHeartbeat(after: started)
        let first = started + 1
        for second in 0..<18 {
            let snapshotTime = second < 9 ? first : first + 9
            XCTAssertEqual(heartbeat.command(for: .working, updatedAt: snapshotTime, now: first + Double(second)), .green)
        }
    }

    func testAnUnchangedSnapshotStopsRenewingAfterItsDeadline() {
        let started = Date(timeIntervalSince1970: 100)
        var heartbeat = MiniSignalHeartbeat(after: started)
        let snapshot = started + 1
        let deadline = snapshot + StatusStore.defaultFileStaleAfter
        XCTAssertEqual(heartbeat.command(for: .needsInput, updatedAt: snapshot, now: snapshot), .yellow)
        XCTAssertEqual(heartbeat.command(for: .needsInput, updatedAt: snapshot, now: deadline), .yellow)
        XCTAssertEqual(heartbeat.command(for: .needsInput, updatedAt: snapshot, now: deadline + 1), .off)
        XCTAssertNil(heartbeat.command(for: .needsInput, updatedAt: snapshot, now: deadline + 2))
        XCTAssertEqual(heartbeat.command(for: .failed, updatedAt: deadline + 2, now: deadline + 2), .red)
        XCTAssertEqual(heartbeat.command(for: .working, updatedAt: deadline + 1, now: deadline + 2), .off)
        XCTAssertNil(heartbeat.command(for: .idle, updatedAt: deadline + 3, now: deadline + 3))
    }

    func testReconnectOrWakeWaitsForSnapshotAfterHandshake() {
        let reconnected = Date(timeIntervalSince1970: 100)
        var heartbeat = MiniSignalHeartbeat(after: reconnected)
        XCTAssertNil(heartbeat.command(for: .needsInput, updatedAt: reconnected - 1, now: reconnected))
        XCTAssertNil(heartbeat.command(for: .needsInput, updatedAt: reconnected, now: reconnected))
        XCTAssertNil(heartbeat.command(for: .working, updatedAt: reconnected + 2, now: reconnected + 1))
        XCTAssertEqual(heartbeat.command(for: .working, updatedAt: reconnected + 1, now: reconnected + 1), .green)
        XCTAssertEqual(heartbeat.command(for: .unknown, updatedAt: nil, now: reconnected + 2), .off)
    }

    func testUSBIdentityRequiresBothStringsAndIDs() {
        XCTAssertTrue(MiniSignalPort.matches(vendorID: 0x2E8A, productID: 0x000A,
                                             manufacturer: "Agent Light", product: "Mini Signal"))
        XCTAssertFalse(MiniSignalPort.matches(vendorID: 0x2E8A, productID: 0x000A,
                                              manufacturer: "Raspberry Pi", product: "Pico"))
        XCTAssertFalse(MiniSignalPort.matches(vendorID: 0x2E8A, productID: 0x0003,
                                              manufacturer: "Raspberry Pi", product: "RP2 Boot"))
        XCTAssertFalse(MiniSignalPort.matches(vendorID: 0x2E8A, productID: 0x000A,
                                              manufacturer: nil, product: "Mini Signal"))
    }

    func testSerialHandshakeAndSetOverPseudoTerminal() throws {
        try exerciseSerial(supportsBrightness: false)
    }

    func testNegotiatesAndWritesLiveBrightnessOverPseudoTerminal() throws {
        try exerciseSerial(supportsBrightness: true)
    }

    func testNegotiatesFirmwareUpdateAndSendsSessionBoundBootCommand() throws {
        try exerciseSerial(supportsBrightness: true, supportsUpdate: true)
    }

    func testNegotiatesRGBAndWritesZeroPaddedColor() throws {
        try exerciseSerial(supportsBrightness: true, supportsUpdate: true, supportsRGB: true, singlePoll: true)
    }

    private func exerciseSerial(
        supportsBrightness: Bool, supportsUpdate: Bool = false, supportsRGB: Bool = false, singlePoll: Bool = false
    ) throws {
        var master: Int32 = -1
        var slave: Int32 = -1
        var name = [CChar](repeating: 0, count: Int(PATH_MAX))
        try XCTSkipUnless(openpty(&master, &slave, &name, nil, nil) == 0, "PTY unavailable")
        defer {
            Darwin.close(master)
            Darwin.close(slave)
        }
        XCTAssertEqual(fcntl(master, F_SETFL, O_NONBLOCK), 0)
        let serial = try MiniSignalSerial(port: MiniSignalPort(registryID: 0, path: String(cString: name)))
        XCTAssertThrowsError(try serial.set(.red))
        XCTAssertThrowsError(try serial.setBrightness(100))
        XCTAssertThrowsError(try serial.enterBootloader())
        XCTAssertThrowsError(try serial.setRGB(red: 0, green: 8, blue: 255))
        let greetings = try readFrames(from: master, newlineCount: 5).split(separator: "\n")
        XCTAssertEqual(greetings.count, 4)
        XCTAssertEqual(greetings.first, "MS1 CAP BRIGHTNESS")
        XCTAssertTrue(greetings.contains("MS1 CAP UPDATE"))
        XCTAssertTrue(greetings.contains("MS1 CAP RGB"))
        let hello = try XCTUnwrap(greetings.last)
        XCTAssertTrue(hello.hasPrefix("MS1 HELLO "))
        let nonce = String(hello.dropFirst("MS1 HELLO ".count))
        XCTAssertEqual(nonce.count, 32)
        XCTAssertFalse(try serial.pollHandshake())
        let brightness = supportsBrightness ? " BRIGHTNESS" : ""
        let update = supportsUpdate ? " UPDATE 0.3.0 rp2040-zero-gp16-grb" : ""
        let rgb = supportsRGB ? " RGB" : ""
        let tail = "\(nonce)\(brightness)\(update)\(rgb)\n"
        if singlePoll {
            let frame = "MS1 READY " + tail
            XCTAssertGreaterThan(frame.utf8.count, 64)
            write(frame, to: master)
            guard try serial.pollHandshake() else {
                return XCTFail("The buffered firmware reply must be consumed in a single poll")
            }
        } else {
            write("MS1 READY ", to: master)
            XCTAssertFalse(try serial.pollHandshake())
            write(tail, to: master)
            try waitUntil { try serial.pollHandshake() }
        }
        XCTAssertEqual(serial.supportsBrightness, supportsBrightness)
        try serial.set(.yellow)
        XCTAssertEqual(try readFrames(from: master), "MS1 SET yellow\n")
        if supportsBrightness {
            try serial.setBrightness(0)
            XCTAssertEqual(try readFrames(from: master), "MS1 BRIGHTNESS 0\n")
            try serial.setBrightness(255)
            XCTAssertEqual(try readFrames(from: master), "MS1 BRIGHTNESS 255\n")
        } else {
            XCTAssertThrowsError(try serial.setBrightness(100))
        }
        XCTAssertEqual(serial.supportsRGB, supportsRGB)
        if supportsRGB {
            try serial.setRGB(red: 0, green: 8, blue: 255)
            XCTAssertEqual(try readFrames(from: master), "MS1 RGB 0008ff\n")
        } else {
            XCTAssertThrowsError(try serial.setRGB(red: 0, green: 8, blue: 255))
        }
        try serial.set(.off)
        XCTAssertEqual(try readFrames(from: master), "MS1 SET off\n")
        if supportsUpdate {
            XCTAssertEqual(serial.firmware?.version.description, "0.3.0")
            XCTAssertEqual(serial.firmware?.board, "rp2040-zero-gp16-grb")
            try serial.enterBootloader()
            XCTAssertEqual(try readFrames(from: master), "MS1 BOOTSEL \(nonce)\n")
        } else {
            XCTAssertNil(serial.firmware)
            XCTAssertThrowsError(try serial.enterBootloader())
        }
    }

    private func readFrames(from fd: Int32, newlineCount: Int = 1) throws -> String {
        var line = ""
        try waitUntil {
            var bytes = [UInt8](repeating: 0, count: 64)
            let length = bytes.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            if length > 0 { line += String(decoding: bytes.prefix(length), as: UTF8.self) }
            return line.filter { $0 == "\n" }.count >= newlineCount
        }
        return line
    }

    private func write(_ value: String, to fd: Int32) {
        let bytes = Array(value.utf8)
        XCTAssertEqual(bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }, bytes.count)
    }

    private func waitUntil(_ predicate: () throws -> Bool) throws {
        let deadline = ContinuousClock.now + .seconds(1)
        repeat {
            if try predicate() { return }
            Thread.sleep(forTimeInterval: 0.01)
        } while ContinuousClock.now < deadline
        XCTFail("Timed out waiting for serial data")
    }
}
