import AgentTrafficLightsCore
import Combine
import Foundation

@MainActor
final class MiniSignalController: ObservableObject {
    enum BrightnessAvailability {
        case disconnected, firmwareUpdateRequired, available
    }

    private enum UpdateProgress {
        case installing(MiniSignalFirmwareVersion)
        case completed(MiniSignalFirmwareVersion)
        case failed(String)
    }

    @Published private(set) var brightnessAvailability: BrightnessAvailability = .disconnected
    @Published private(set) var activeLEDTest: MiniSignalLEDTest?
    @Published private(set) var ledTestMessage: String?
    @Published private var supportsRGB = false
    @Published private(set) var projects: [MiniSignalProject] = []
    @Published private var currentStatus: MiniSignalStatus = .unavailable
    @Published private var completionProject: String?
    @Published private var appliedBrightness: UInt8?
    @Published private var firmware: MiniSignalFirmwareInfo?
    @Published private var updateProgress: UpdateProgress?

    private let firmwarePackage = Bundle.main.resourceURL.flatMap {
        MiniSignalFirmwarePackage(resourceDirectory: $0.appendingPathComponent("MiniSignal", isDirectory: true))
    }
    private var port: MiniSignalPort?
    private var serial: MiniSignalSerial?
    private var heartbeat = MiniSignalHeartbeat(after: .distantFuture)
    private var completions = MiniSignalCompletions(after: .distantFuture)
    private var previewTask: Task<Void, Never>?
    private var previewBrightness: UInt8?
    private var completionTask: Task<Void, Never>?
    private var snapshotUpdatedAt: Date?
    private var isSleeping = false
    private var brightness: UInt8
    private var modes: MiniSignalModes

    init(brightness: UInt8, modes: MiniSignalModes) {
        self.brightness = brightness
        self.modes = modes
    }

    var isUpdating: Bool {
        if case .installing = updateProgress { return true }
        return false
    }

    private var availableUpdate: MiniSignalFirmwarePackage? {
        guard let firmware, let firmwarePackage, firmwarePackage.isNewer(than: firmware),
              let port, MiniSignalUpdateTarget(port: port) != nil else { return nil }
        return firmwarePackage
    }

    var canUpdateFirmware: Bool { !isUpdating && !isPreviewing && availableUpdate != nil }

    func ledTestUnavailableReason(_ test: MiniSignalLEDTest) -> String? {
        if isUpdating { return "Wait for the firmware update to finish." }
        if brightnessAvailability == .disconnected || isSleeping { return "Connect Mini Signal to run a test." }
        if test == .rgbChannels && !supportsRGB { return "RGB channel testing requires firmware v0.3.2 or later." }
        if test == .dayNightBrightness && brightnessAvailability != .available {
            return "Update Mini Signal firmware to test brightness."
        }
        if appliedBrightness == 0 { return "Raise LED brightness above 0% to test." }
        return nil
    }

    private var isPreviewing: Bool { activeLEDTest != nil }

    var statusSession: AgentSession? {
        guard !isUpdating, !isPreviewing, completionProject == nil, appliedBrightness != 0,
              MiniSignalStatus.fresh(snapshotUpdatedAt, now: Date()) else { return nil }
        return currentStatus.session
    }

    var attentionSession: AgentSession? { currentStatus.needsAttention ? statusSession : nil }

    var lightReason: String {
        if isUpdating { return "Firmware update in progress." }
        if isPreviewing { return "Running an LED test." }
        if brightnessAvailability == .disconnected { return "Connect Mini Signal with USB-C." }
        if appliedBrightness == 0 { return "LED brightness is set to 0%." }
        if let completionProject { return "Turn completed in \(completionProject)." }
        if let session = statusSession { return "\(session.status.displayName) · \(session.projectName)" }
        if currentStatus.quieted { return "Night mode is showing only states that need attention." }
        if !MiniSignalStatus.fresh(snapshotUpdatedAt, now: Date()) { return "Waiting for a fresh agent status." }
        return modes.projectPath == nil ? "No active agent status." : "No active status in the selected project."
    }

    var firmwareStatus: String {
        switch updateProgress {
        case .installing(let version): return "Installing v\(version). Keep Mini Signal plugged in."
        case .completed(let version): return "Firmware v\(version) installed and verified."
        case .failed(let message): return message
        case nil: break
        }
        guard brightnessAvailability != .disconnected else { return "Connect Mini Signal with USB-C." }
        guard let firmware else { return "Install firmware v0.3.0 or later once using BOOT to enable USB updates." }
        guard let firmwarePackage else { return "Firmware v\(firmware.version). This App has no valid update package." }
        guard firmware.board == firmwarePackage.info.board else { return "Firmware v\(firmware.version). No update for this board." }
        if let availableUpdate { return "Firmware v\(firmware.version). v\(availableUpdate.info.version) is available." }
        if firmwarePackage.isNewer(than: firmware) { return "Cannot identify the USB port. Reconnect Mini Signal to update." }
        return "Firmware v\(firmware.version) is up to date."
    }

    func tick(snapshot: StatusSnapshot?) {
        updateProjects(snapshot)
        guard !isSleeping, !isUpdating else { return }

        let ports = MiniSignalPort.connected()
        if let port, !ports.contains(port) {
            disconnect()
        }
        do {
            guard let serial else {
                if let candidate = ports.first {
                    serial = try MiniSignalSerial(port: candidate)
                    port = candidate
                }
                return
            }
            let now = Date()
            if !serial.isReady {
                guard try serial.pollHandshake() else { return }
                heartbeat = MiniSignalHeartbeat(after: now)
                completions = MiniSignalCompletions(after: now)
                firmware = serial.firmware
                supportsRGB = serial.supportsRGB
                try applyBrightness(to: serial, now: now)
                brightnessAvailability = serial.supportsBrightness ? .available : .firmwareUpdateRequired
                return
            }
            try applyBrightness(to: serial, now: now)
        } catch {
            disconnect()
            return
        }
        deliverLight(snapshot: snapshot)
    }

    func statusDidChange(snapshot: StatusSnapshot?) {
        updateProjects(snapshot)
        deliverLight(snapshot: snapshot)
    }

    private func deliverLight(snapshot: StatusSnapshot?) {
        guard !isSleeping, !isUpdating, let serial, serial.isReady else { return }
        do { try updateLight(using: serial, snapshot: snapshot, now: Date()) }
        catch { disconnect() }
    }

    private func updateProjects(_ snapshot: StatusSnapshot?) {
        let nextProjects = MiniSignalProject.choices(in: snapshot?.sessions ?? [])
        if nextProjects != projects { projects = nextProjects }
    }

    private func updateLight(using serial: MiniSignalSerial, snapshot: StatusSnapshot?, now: Date) throws {
        let quiet = modes.nightAttentionOnly && modes.isNight(at: now)
        let sessions = snapshot.map(modes.sessions) ?? []
        let nextStatus = snapshot.map { MiniSignalStatus.resolve($0, sessions: sessions, quiet: quiet, now: now) } ?? .unavailable
        snapshotUpdatedAt = snapshot?.updatedAt
        let fresh = MiniSignalStatus.fresh(snapshotUpdatedAt, now: now)
        if currentStatus != nextStatus { currentStatus = nextStatus }
        let finished = fresh ? completions.observe(sessions, now: now) : nil

        if quiet || !nextStatus.allowsCompletionFlash || appliedBrightness == 0 {
            cancelCompletionFlash(sendOff: nextStatus.status != .working)
        }
        guard !isPreviewing, completionTask == nil else { return }
        if let finished, modes.flashOnCompletion, !quiet, nextStatus.allowsCompletionFlash, appliedBrightness != 0 {
            startCompletionFlash(serial: serial, session: finished)
        } else if let color = heartbeat.command(for: nextStatus.status, updatedAt: snapshotUpdatedAt, now: now) {
            try serial.set(color)
        }
    }

    private func startCompletionFlash(serial: MiniSignalSerial, session: AgentSession) {
        completionProject = session.projectName
        completionTask = Task { @MainActor [weak self] in
            do {
                try Task.checkCancellation()
                try serial.set(.green)
                try await Task.sleep(for: MiniSignalCompletionFlashTiming.green)
                try self?.finishCompletionFlash(serial: serial)
            } catch is CancellationError {
                return
            } catch {
                self?.disconnect()
            }
        }
    }

    private func finishCompletionFlash(serial: MiniSignalSerial) throws {
        completionTask = nil
        completionProject = nil
        let color = heartbeat.command(for: currentStatus.status, updatedAt: snapshotUpdatedAt, now: Date())
        try serial.set(color ?? .off)
    }

    private func cancelCompletionFlash(sendOff: Bool) {
        guard let completionTask else { return }
        completionTask.cancel()
        self.completionTask = nil
        completionProject = nil
        if sendOff { try? serial?.set(.off) }
    }

    func startLEDTest(_ test: MiniSignalLEDTest) {
        guard !isPreviewing, ledTestUnavailableReason(test) == nil, let serial, serial.isReady,
              let port, MiniSignalPort.connected().contains(port) else { return }
        activeLEDTest = test
        let level = brightness
        cancelCompletionFlash(sendOff: true)
        previewTask = Task { @MainActor [weak self] in
            do {
                try await test.play(brightness: level) { step in
                    guard let self else { throw CancellationError() }
                    self.previewBrightness = step.brightness
                    try self.applyBrightness(to: serial, now: Date())
                    switch step.output {
                    case .status(let color): try serial.set(color)
                    case .blue: try serial.setRGB(red: 0, green: 0, blue: 255)
                    }
                    self.ledTestMessage = step.message
                }
                self?.stopPreview()
            } catch is CancellationError {
                return
            } catch {
                self?.disconnect()
            }
        }
    }

    func stopPreview() {
        guard isPreviewing else { return }
        cancelPreview()
        // Resume only on a collector snapshot published after the preview ended.
        let now = Date()
        heartbeat = MiniSignalHeartbeat(after: now)
        guard let serial else { return }
        do {
            try serial.set(.off)
            try applyBrightness(to: serial, now: now)
        } catch {
            disconnect()
        }
    }

    private func cancelPreview() {
        previewTask?.cancel()
        previewTask = nil
        previewBrightness = nil
        if activeLEDTest != nil { activeLEDTest = nil }
        if ledTestMessage != nil { ledTestMessage = nil }
    }

    func configure(brightness: UInt8, modes: MiniSignalModes) {
        let now = Date()
        let scopeChanged = self.modes.projectPath != modes.projectPath
        self.brightness = brightness
        self.modes = modes
        if scopeChanged {
            currentStatus = .unavailable
            snapshotUpdatedAt = nil
            heartbeat = MiniSignalHeartbeat(after: now)
            completions = MiniSignalCompletions(after: now)
        }
        if scopeChanged || !modes.flashOnCompletion { cancelCompletionFlash(sendOff: true) }
        guard !isUpdating, let serial, serial.isReady else { return }
        do {
            if scopeChanged, !isPreviewing { try serial.set(.off) }
            try applyBrightness(to: serial, now: now)
        } catch {
            disconnect()
        }
    }

    private func applyBrightness(to serial: MiniSignalSerial, now: Date) throws {
        let value = previewBrightness ?? modes.brightness(brightness, at: now)
        guard serial.supportsBrightness, appliedBrightness != value else { return }
        try serial.setBrightness(value)
        appliedBrightness = value
    }

    func updateFirmware() {
        guard canUpdateFirmware, let package = availableUpdate, let serial, let port,
              MiniSignalPort.connected().contains(port), let target = MiniSignalUpdateTarget(port: port) else { return }
        do {
            cancelCompletionFlash(sendOff: false)
            try serial.enterBootloader()
        } catch {
            updateProgress = .failed(error.localizedDescription)
            return
        }

        updateProgress = .installing(package.info.version)
        Task { @MainActor in
            let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Updating Mini Signal firmware")
            defer { ProcessInfo.processInfo.endActivity(activity) }
            do {
                let deadline = ContinuousClock.now + .seconds(4)
                // Keep the serial port open until the BOOTSEL command has reached the device.
                while MiniSignalPort.connected().contains(port) {
                    guard ContinuousClock.now < deadline else {
                        updateProgress = .failed("Mini Signal did not enter update mode. Try again.")
                        return
                    }
                    try await Task.sleep(for: .milliseconds(100))
                }
                disconnect(sendOff: false)
                try await Task.detached(priority: .userInitiated) {
                    try await MiniSignalFirmwareUpdate.install(package, on: target)
                }.value
                updateProgress = .completed(package.info.version)
            } catch {
                updateProgress = .failed(error.localizedDescription)
            }
        }
    }

    func suspend() {
        isSleeping = true
        disconnect()
    }

    func resume() {
        disconnect()
        isSleeping = false
    }

    func disconnect(sendOff: Bool = true) {
        cancelPreview()
        cancelCompletionFlash(sendOff: false)
        if sendOff, let serial, serial.isReady {
            try? serial.set(.off)
        }
        if port != nil, case .completed = updateProgress { updateProgress = nil }
        serial = nil
        port = nil
        if appliedBrightness != nil { appliedBrightness = nil }
        snapshotUpdatedAt = nil
        if supportsRGB { supportsRGB = false }
        if currentStatus != .unavailable { currentStatus = .unavailable }
        if firmware != nil { firmware = nil }
        if brightnessAvailability != .disconnected {
            brightnessAvailability = .disconnected
        }
    }
}

struct MiniSignalHeartbeat {
    private let resumeAfter: Date
    private var newestSnapshotAt: Date = .distantPast
    private var lastColor: MiniSignalColor = .off

    init(after: Date) {
        resumeAfter = after
    }

    mutating func command(for status: AgentStatus, updatedAt: Date?, now: Date) -> MiniSignalColor? {
        let color: MiniSignalColor
        if let updatedAt, updatedAt > resumeAfter, updatedAt >= newestSnapshotAt,
           MiniSignalStatus.fresh(updatedAt, now: now) {
            newestSnapshotAt = updatedAt
            color = switch status {
            case .failed: .red
            case .needsInput: .yellow
            case .working: .green
            case .idle, .unknown: .off
            }
        } else {
            color = .off
        }

        // The USB watchdog runs independently of the slower collector. Renew only until the snapshot expires.
        guard color != .off || lastColor != .off else { return nil }
        lastColor = color
        return color
    }
}
