import Darwin
import Foundation
import IOKit

enum MiniSignalColor: String {
    case red, yellow, green, off
}

struct MiniSignalPort: Equatable {
    let registryID: UInt64
    let path: String
    let locationID: Int?
    let usbSerial: String?

    init(registryID: UInt64, path: String, locationID: Int? = nil, usbSerial: String? = nil) {
        self.registryID = registryID
        self.path = path
        self.locationID = locationID
        self.usbSerial = usbSerial
    }

    static func connected() -> [Self] {
        var ports: [Self] = []
        MiniSignalUSBRegistry.forEachDevice { device in
            guard matches(
                vendorID: MiniSignalUSBRegistry.property("idVendor", of: device) as? Int,
                productID: MiniSignalUSBRegistry.property("idProduct", of: device) as? Int,
                manufacturer: MiniSignalUSBRegistry.usbString("kUSBVendorString", legacy: "USB Vendor Name", of: device),
                product: MiniSignalUSBRegistry.usbString("kUSBProductString", legacy: "USB Product Name", of: device)
            ) else { return }

            let locationID = MiniSignalUSBRegistry.property("locationID", of: device) as? Int
            let usbSerial = MiniSignalUSBRegistry.usbString("kUSBSerialNumberString", legacy: "USB Serial Number", of: device)
            MiniSignalUSBRegistry.forEachDescendant(of: device) { service in
                var id: UInt64 = 0
                if IOObjectConformsTo(service, "IOSerialBSDClient") != 0,
                   let path = MiniSignalUSBRegistry.property("IOCalloutDevice", of: service) as? String,
                   path.hasPrefix("/dev/cu."),
                   IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS {
                    ports.append(Self(registryID: id, path: path, locationID: locationID, usbSerial: usbSerial))
                }
            }
        }
        return ports.sorted { $0.path < $1.path }
    }

    static func matches(vendorID: Int?, productID: Int?, manufacturer: String?, product: String?) -> Bool {
        vendorID == 0x2E8A && productID == 0x000A && manufacturer == "Agent Light" && product == "Mini Signal"
    }
}

enum MiniSignalUSBRegistry {
    static func forEachDevice(_ visit: (io_service_t) -> Void) {
        guard let matching = IOServiceMatching("IOUSBHostDevice") else { return }
        var devices: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &devices) == KERN_SUCCESS else { return }
        visitEntries(devices, visit)
    }

    static func forEachDescendant(of device: io_service_t, _ visit: (io_service_t) -> Void) {
        var descendants: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(device, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively),
                                            &descendants) == KERN_SUCCESS else { return }
        visitEntries(descendants, visit)
    }

    private static func visitEntries(_ iterator: io_iterator_t, _ visit: (io_service_t) -> Void) {
        defer { IOObjectRelease(iterator) }
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            visit(entry)
        }
    }

    static func property(_ key: String, of entry: io_registry_entry_t) -> CFTypeRef? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    static func usbString(_ key: String, legacy: String, of entry: io_registry_entry_t) -> String? {
        (property(key, of: entry) ?? property(legacy, of: entry)) as? String
    }
}

final class MiniSignalSerial {
    enum ConnectionError: LocalizedError {
        case incompleteWrite, disconnected, badReply, handshakeTimedOut, brightnessUnsupported, updatesUnsupported

        var errorDescription: String? {
            switch self {
            case .incompleteWrite: "Could not send a complete Mini Signal frame"
            case .disconnected: "Mini Signal disconnected"
            case .badReply: "Invalid Mini Signal handshake response"
            case .handshakeTimedOut: "Mini Signal did not answer the version 1 handshake"
            case .brightnessUnsupported: "Mini Signal firmware does not support brightness control"
            case .updatesUnsupported: "Mini Signal firmware does not support USB updates"
            }
        }
    }

    private let fd: Int32
    private let nonce: String
    private let handshakeDeadline = ContinuousClock.now + .seconds(3)
    private var reply: [UInt8] = []
    private(set) var isReady = false
    private(set) var supportsBrightness = false
    private(set) var supportsRGB = false
    private(set) var firmware: MiniSignalFirmwareInfo?

    init(port: MiniSignalPort) throws {
        let descriptor = Darwin.open(port.path, O_RDWR | O_NOCTTY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { throw Self.posixError() }

        let nonce = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        do {
            var settings = termios()
            guard ioctl(descriptor, TIOCEXCL) == 0, tcgetattr(descriptor, &settings) == 0 else {
                throw Self.posixError()
            }
            cfmakeraw(&settings)
            settings.c_iflag &= ~tcflag_t(IXON | IXOFF | IXANY)
            settings.c_cflag &= ~tcflag_t(CSTOPB | CCTS_OFLOW | CRTS_IFLOW)
            settings.c_cflag |= tcflag_t(CLOCAL | CREAD | HUPCL)
            withUnsafeMutableBytes(of: &settings.c_cc) {
                $0[Int(VMIN)] = 1
                $0[Int(VTIME)] = 0
            }
            cfsetspeed(&settings, speed_t(B115200))
            guard tcsetattr(descriptor, TCSANOW, &settings) == 0, tcflush(descriptor, TCIOFLUSH) == 0 else {
                throw Self.posixError()
            }
            try Self.write("\nMS1 CAP BRIGHTNESS\nMS1 CAP UPDATE\nMS1 CAP RGB\nMS1 HELLO \(nonce)\n", to: descriptor)
        } catch {
            Darwin.close(descriptor)
            throw error
        }
        fd = descriptor
        self.nonce = nonce
    }

    deinit {
        Darwin.close(fd)
    }

    func pollHandshake() throws -> Bool {
        if isReady { return true }

        // READY can span multiple USB reads; drain buffered bytes before the next timer tick.
        var bytes = [UInt8](repeating: 0, count: 64)
        while ContinuousClock.now < handshakeDeadline {
            let count = bytes.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            if count < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN { return false }
                throw Self.posixError()
            }
            guard count > 0 else { throw ConnectionError.disconnected }
            for byte in bytes.prefix(count) {
                if byte == 0x0A {
                    try acceptReply()
                    isReady = true
                    return true
                }
                guard reply.count < 128 else { throw ConnectionError.badReply }
                reply.append(byte)
            }
        }
        throw ConnectionError.handshakeTimedOut
    }

    private func acceptReply() throws {
        let fields = String(decoding: reply, as: UTF8.self).split(separator: " ", omittingEmptySubsequences: false)
        guard fields.count >= 3, fields[0] == "MS1", fields[1] == "READY", fields[2] == nonce else {
            throw ConnectionError.badReply
        }
        var features = fields.dropFirst(3)
        if features.first == "BRIGHTNESS" {
            supportsBrightness = true
            features = features.dropFirst()
        }
        if features.last == "RGB" {
            supportsRGB = true
            features = features.dropLast()
        }
        if !features.isEmpty {
            guard features.count == 3, features.first == "UPDATE",
                  let version = MiniSignalFirmwareVersion(String(features[features.startIndex + 1])),
                  let board = features.last, MiniSignalFirmwareInfo.validBoard(String(board)) else {
                throw ConnectionError.badReply
            }
            firmware = MiniSignalFirmwareInfo(version: version, board: String(board))
        }
    }

    func set(_ color: MiniSignalColor) throws {
        guard isReady else { throw ConnectionError.badReply }
        try Self.write("MS1 SET \(color.rawValue)\n", to: fd)
    }

    func setBrightness(_ value: UInt8) throws {
        guard supportsBrightness else { throw ConnectionError.brightnessUnsupported }
        try Self.write("MS1 BRIGHTNESS \(value)\n", to: fd)
    }

    func setRGB(red: UInt8, green: UInt8, blue: UInt8) throws {
        guard isReady, supportsRGB else { throw ConnectionError.badReply }
        let hex = String(format: "%02x%02x%02x", Int(red), Int(green), Int(blue))
        try Self.write("MS1 RGB \(hex)\n", to: fd)
    }

    func enterBootloader() throws {
        guard isReady, firmware != nil else { throw ConnectionError.updatesUnsupported }
        try Self.write("MS1 BOOTSEL \(nonce)\n", to: fd)
    }

    private static func write(_ frame: String, to fd: Int32) throws {
        let bytes = Array(frame.utf8)
        let count = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
        if count < 0 { throw posixError() }
        // A partial frame is discarded on reconnect by the leading LF before HELLO.
        guard count == bytes.count else { throw ConnectionError.incompleteWrite }
    }

    private static func posixError() -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }
}
