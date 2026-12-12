import Darwin
import Foundation

@MainActor
final class StatusFileWatcher {
    private var timer: Timer?
    private var source: DispatchSourceFileSystemObject?
    private var generation = 0

    func start(path: String, fallbackInterval: TimeInterval = 2, onTick: @escaping (String, Bool) -> Void) {
        stop()
        let directory = URL(fileURLWithPath: path).deletingLastPathComponent().path
        let generation = self.generation
        let onChange = { onTick(path, false) }
        watchDirectory(directory, onChange: onChange)
        onTick(path, true)
        let timer = Timer(timeInterval: fallbackInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.generation == generation else { return }
                self.watchDirectory(directory, onChange: onChange)
                onTick(path, true)
            }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .eventTracking)
        self.timer = timer
    }

    private func watchDirectory(_ path: String, onChange: @escaping () -> Void) {
        guard source == nil else { return }
        // The writer atomically replaces the file, so its inode cannot be watched persistently.
        let fd = open(path, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return }
        let invalidation: DispatchSource.FileSystemEvent = [.delete, .rename, .revoke]
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, invalidation], queue: .main
        )
        let generation = self.generation
        source.setEventHandler { [weak self] in
            guard let self, self.generation == generation, let source = self.source else { return }
            if !source.data.intersection(invalidation).isEmpty {
                source.cancel()
                self.source = nil
            }
            onChange()
        }
        source.setCancelHandler { close(fd) }
        self.source = source
        source.activate()
    }

    func stop() {
        generation += 1
        source?.cancel()
        source = nil
        timer?.invalidate()
        timer = nil
    }

    deinit {
        source?.cancel()
        timer?.invalidate()
    }
}
