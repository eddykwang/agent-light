import Darwin
import DiskArbitration
import Foundation
import IOKit

struct MiniSignalUpdateTarget {
    let locationID: Int
    let usbSerial: String

    init?(port: MiniSignalPort) {
        guard let locationID = port.locationID, locationID > 0,
              let usbSerial = port.usbSerial, !usbSerial.isEmpty else { return nil }
        self.locationID = locationID
        self.usbSerial = usbSerial
    }

    func matches(_ port: MiniSignalPort) -> Bool {
        port.locationID == locationID && port.usbSerial == usbSerial
    }

    func matchesBootloader(vendor: Int?, product: Int?, location: Int?, name: String?) -> Bool {
        vendor == 0x2E8A && product == 0x0003 && location == locationID && name == "RP2 Boot"
    }
}

enum MiniSignalFirmwareUpdate {
    private enum UpdateError: LocalizedError {
        case bootloaderNotMounted, volumeChanged, firmwareDidNotReturn, wrongFirmware

        var errorDescription: String? {
            switch self {
            case .bootloaderNotMounted: "Mini Signal’s USB update volume did not mount. Reconnect it and try again."
            case .volumeChanged: "The verified Mini Signal volume disconnected before the write."
            case .firmwareDidNotReturn: "Mini Signal did not reconnect. Unplug it and try again."
            case .wrongFirmware: "Mini Signal reconnected, but the expected firmware version was not installed."
            }
        }
    }

    private struct BootVolume: Equatable {
        let usbRegistryID: UInt64
        let bsdName: String
        let mountPoint: URL
    }

    static func install(_ package: MiniSignalFirmwarePackage, on target: MiniSignalUpdateTarget) async throws {
        let deadline = ContinuousClock.now + .seconds(15)
        while ContinuousClock.now < deadline {
            if let volume = bootVolume(for: target) {
                // BOOTSEL may detach on receipt of the final block, before macOS finishes flushing.
                let transfer = Result { try copy(package.image, to: volume, target: target) }
                do {
                    try await verifyRestart(on: target, expected: package.info)
                } catch {
                    try transfer.get()
                    throw error
                }
                return
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw UpdateError.bootloaderNotMounted
    }

    private static func bootVolume(for target: MiniSignalUpdateTarget) -> BootVolume? {
        guard let session = DASessionCreate(kCFAllocatorDefault) else { return nil }
        var volumes = Set<String>()
        var candidate: BootVolume?
        MiniSignalUSBRegistry.forEachDevice { device in
            var registryID: UInt64 = 0
            guard target.matchesBootloader(
                vendor: MiniSignalUSBRegistry.property("idVendor", of: device) as? Int,
                product: MiniSignalUSBRegistry.property("idProduct", of: device) as? Int,
                location: MiniSignalUSBRegistry.property("locationID", of: device) as? Int,
                name: MiniSignalUSBRegistry.usbString("kUSBProductString", legacy: "USB Product Name", of: device)
            ), IORegistryEntryGetRegistryEntryID(device, &registryID) == KERN_SUCCESS else { return }

            MiniSignalUSBRegistry.forEachDescendant(of: device) { media in
                guard IOObjectConformsTo(media, "IOMedia") != 0,
                      let disk = DADiskCreateFromIOMedia(kCFAllocatorDefault, session, media),
                      let bsdName = DADiskGetBSDName(disk),
                      let details = DADiskCopyDescription(disk) as? [String: Any],
                      let url = details[kDADiskDescriptionVolumePathKey as String] as? URL else { return }
                let name = String(cString: bsdName)
                volumes.insert(name)
                candidate = BootVolume(usbRegistryID: registryID, bsdName: name, mountPoint: url)
            }
        }
        return volumes.count == 1 ? candidate : nil
    }

    private static func copy(_ image: Data, to volume: BootVolume, target: MiniSignalUpdateTarget) throws {
        let directory = Darwin.open(volume.mountPoint.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else { throw posixError() }
        defer { Darwin.close(directory) }
        var mount = statfs()
        guard fstatfs(directory, &mount) == 0 else { throw posixError() }
        let source = withUnsafeBytes(of: mount.f_mntfromname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        // Recheck the registry and use a directory descriptor so a recycled path cannot redirect the write.
        guard source == "/dev/\(volume.bsdName)", bootVolume(for: target) == volume else { throw UpdateError.volumeChanged }

        let file = openat(directory, "MINISIG.UF2", O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard file >= 0 else { throw posixError() }
        defer { Darwin.close(file) }
        try image.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { throw UpdateError.wrongFirmware }
            var written = 0
            while written < bytes.count {
                let count = Darwin.write(file, base.advanced(by: written), bytes.count - written)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw posixError() }
                written += count
            }
        }
        guard fsync(file) == 0 else { throw posixError() }
    }

    private static func verifyRestart(on target: MiniSignalUpdateTarget, expected: MiniSignalFirmwareInfo) async throws {
        let deadline = ContinuousClock.now + .seconds(15)
        var port: MiniSignalPort?
        var serial: MiniSignalSerial?
        while ContinuousClock.now < deadline {
            let candidates = MiniSignalPort.connected().filter(target.matches)
            let candidate = candidates.count == 1 ? candidates.first : nil
            if port != candidate || serial == nil {
                serial = candidate.flatMap { try? MiniSignalSerial(port: $0) }
                port = candidate
            }
            if let serial, (try? serial.pollHandshake()) == true {
                guard serial.firmware == expected else { throw UpdateError.wrongFirmware }
                return
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw UpdateError.firmwareDidNotReturn
    }

    private static func posixError() -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }
}
