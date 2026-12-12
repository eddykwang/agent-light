import CryptoKit
import Foundation

struct MiniSignalFirmwareVersion: Comparable, CustomStringConvertible {
    private let major: UInt32
    private let minor: UInt32
    private let patch: UInt32

    init?(_ value: String) {
        let fields = value.split(separator: ".", omittingEmptySubsequences: false)
        guard fields.count == 3, let major = UInt32(fields[0]), let minor = UInt32(fields[1]),
              let patch = UInt32(fields[2]), value == "\(major).\(minor).\(patch)" else { return nil }
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    var description: String { "\(major).\(minor).\(patch)" }

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

struct MiniSignalFirmwareInfo: Equatable {
    let version: MiniSignalFirmwareVersion
    let board: String

    static func validBoard(_ board: String) -> Bool {
        (1...40).contains(board.utf8.count) && board.utf8.allSatisfy {
            (97...122).contains($0) || (48...57).contains($0) || $0 == 45
        }
    }
}

struct MiniSignalFirmwarePackage {
    private struct Manifest: Decodable {
        let version: String
        let board: String
        let sha256: String
    }

    let info: MiniSignalFirmwareInfo
    let image: Data

    init?(resourceDirectory: URL) {
        guard let manifestData = try? Data(contentsOf: resourceDirectory.appendingPathComponent("manifest.json")),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: manifestData),
              let version = MiniSignalFirmwareVersion(manifest.version),
              MiniSignalFirmwareInfo.validBoard(manifest.board),
              let image = try? Data(contentsOf: resourceDirectory.appendingPathComponent("mini-signal.uf2")),
              Self.validImage(image),
              SHA256.hash(data: image).map({ String(format: "%02x", $0) }).joined() == manifest.sha256 else { return nil }
        info = MiniSignalFirmwareInfo(version: version, board: manifest.board)
        self.image = image
    }

    func isNewer(than firmware: MiniSignalFirmwareInfo) -> Bool {
        info.board == firmware.board && info.version > firmware.version
    }

    static func validImage(_ image: Data) -> Bool {
        // Mini Signal ships contiguous 256-byte RP2040 flash blocks for a 2 MiB board.
        guard !image.isEmpty, image.count <= 4 * 1024 * 1024, image.count.isMultiple(of: 512) else { return false }
        return image.withUnsafeBytes { bytes in
            let blockCount = UInt32(bytes.count / 512)
            for index in 0..<blockCount {
                let base = Int(index) * 512
                func word(_ offset: Int) -> UInt32 {
                    bytes.loadUnaligned(fromByteOffset: base + offset, as: UInt32.self).littleEndian
                }
                guard word(0) == 0x0A324655, word(4) == 0x9E5D5157, word(508) == 0x0AB16F30,
                      word(8) == 0x2000, word(28) == 0xE48BFF56,
                      word(12) == 0x10000000 + index * 256, word(16) == 256,
                      word(20) == index, word(24) == blockCount else { return false }
            }
            return true
        }
    }
}
