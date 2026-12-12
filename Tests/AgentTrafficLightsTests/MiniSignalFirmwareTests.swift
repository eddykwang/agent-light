import XCTest
@testable import AgentTrafficLights

final class MiniSignalFirmwareTests: XCTestCase {
    private let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/MiniSignal", isDirectory: true)

    func testPackageIsForThisBoardAndNeverOffersSameOrOlderVersion() throws {
        let package = try XCTUnwrap(MiniSignalFirmwarePackage(resourceDirectory: resources))
        let older = try XCTUnwrap(MiniSignalFirmwareVersion("0.3.0"))
        let newer = try XCTUnwrap(MiniSignalFirmwareVersion("0.10.0"))
        XCTAssertTrue(package.isNewer(than: .init(version: older, board: package.info.board)))
        XCTAssertFalse(package.isNewer(than: .init(version: older, board: "other-board")))
        XCTAssertFalse(package.isNewer(than: package.info))
        XCTAssertFalse(package.isNewer(than: .init(version: newer, board: package.info.board)))
        XCTAssertNil(MiniSignalFirmwareVersion("0.3"))
        XCTAssertNil(MiniSignalFirmwareVersion("0.3.1 beta"))
    }

    func testFirmwareRejectsBrokenUF2AndHashMismatch() throws {
        let package = try XCTUnwrap(MiniSignalFirmwarePackage(resourceDirectory: resources))
        XCTAssertFalse(MiniSignalFirmwarePackage.validImage(package.image.dropLast()))
        var wrongFamily = package.image
        wrongFamily[28] = 0
        XCTAssertFalse(MiniSignalFirmwarePackage.validImage(wrongFamily))

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.copyItem(at: resources, to: directory)
        var changedPayload = package.image
        changedPayload[32] ^= 1
        XCTAssertTrue(MiniSignalFirmwarePackage.validImage(changedPayload))
        try changedPayload.write(to: directory.appendingPathComponent("mini-signal.uf2"))
        XCTAssertNil(MiniSignalFirmwarePackage(resourceDirectory: directory))
    }

    func testUpdateTargetPinsBootloaderToUSBLocationAndChecksRuntimeSerial() throws {
        let port = MiniSignalPort(registryID: 1, path: "/dev/cu.usbmodem1", locationID: 100, usbSerial: "unit-a")
        let target = try XCTUnwrap(MiniSignalUpdateTarget(port: port))
        XCTAssertTrue(target.matchesBootloader(vendor: 0x2E8A, product: 3, location: 100, name: "RP2 Boot"))
        XCTAssertFalse(target.matchesBootloader(vendor: 0x2E8A, product: 3, location: 101, name: "RP2 Boot"))
        XCTAssertFalse(target.matchesBootloader(vendor: 0x2E8A, product: 10, location: 100, name: "RP2 Boot"))
        XCTAssertFalse(target.matchesBootloader(vendor: 0x2E8A, product: 3, location: 100, name: "Other"))
        XCTAssertTrue(target.matches(.init(registryID: 2, path: "/dev/cu.usbmodem2", locationID: 100, usbSerial: "unit-a")))
        XCTAssertFalse(target.matches(.init(registryID: 2, path: "/dev/cu.usbmodem2", locationID: 100, usbSerial: "unit-b")))
        XCTAssertNil(MiniSignalUpdateTarget(port: .init(registryID: 2, path: "/dev/cu.usbmodem2")))
    }
}
