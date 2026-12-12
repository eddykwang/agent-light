import AppKit
import Combine
@preconcurrency import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings()
    private let store = StatusStore()
    private let watcher = StatusFileWatcher()
    private lazy var miniSignal = MiniSignalController(brightness: settings.miniSignalBrightness, modes: settings.miniSignalModes)
    private let updateChecker = UpdateChecker()
    private var alertNotifier: SessionAlertNotifier?
    private var statusBarController: StatusBarController?
    private var desktopLightController: DesktopLightController?
    private var collectorProcess: CollectorProcess?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let controller = StatusBarController(store: store, settings: settings, miniSignal: miniSignal, updateChecker: updateChecker)
        let desktopLight = DesktopLightController(store: store, settings: settings)
        desktopLight.onOpenStatusPanel = { [weak controller] frame in
            controller?.togglePanel(relativeTo: frame)
        }
        let notifier = SessionAlertNotifier()
        statusBarController = controller
        desktopLightController = desktopLight
        alertNotifier = notifier

        startCollector()

        store.$aggregateStatus
            .sink { [weak controller] _ in
                // `@Published` fires in `willSet`, so the property still holds the OLD value here.
                // Defer to the next main-actor tick so `updateIcon()` reads the committed value and
                // the menu-bar icon stays in sync with the SwiftUI panel (which renders post-commit).
                Task { @MainActor in controller?.updateIcon() }
            }
            .store(in: &cancellables)

        settings.$orientation
            .sink { [weak controller] _ in
                Task { @MainActor in controller?.updateIcon() }
            }
            .store(in: &cancellables)

        settings.$miniSignalBrightness
            .combineLatest(settings.$miniSignalModes)
            .dropFirst()
            .sink { [weak settings, weak miniSignal] _ in
                Task { @MainActor in
                    if let settings {
                        miniSignal?.configure(brightness: settings.miniSignalBrightness, modes: settings.miniSignalModes)
                    }
                }
            }
            .store(in: &cancellables)

        settings.$claudeCodeStatusMode
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor in self?.restartCollector() }
            }
            .store(in: &cancellables)

        settings.$statusFilePath
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.restartCollector()
                    self?.startStatusWatcher()
                }
            }
            .store(in: &cancellables)

        updateChecker.$state
            .dropFirst()
            .sink { [weak self] state in
                Task { @MainActor in self?.handleUpdateState(state) }
            }
            .store(in: &cancellables)

        let workspaceNotifications = NSWorkspace.shared.notificationCenter
        workspaceNotifications.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        workspaceNotifications.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)

        startStatusWatcher()

        Task { @MainActor in
            controller.showOnboardingIfNeeded()
        }

        Task { @MainActor in
            await updateChecker.checkIfNeeded()
        }
    }

    private func startStatusWatcher() {
        watcher.start(
            path: settings.statusFilePath,
            onTick: { [store, settings, miniSignal, weak alertNotifier] path, isFallback in
                let changed = store.reload(from: path)
                if isFallback {
                    miniSignal.tick(snapshot: store.snapshot)
                } else if changed {
                    miniSignal.statusDidChange(snapshot: store.snapshot)
                }
                guard changed || isFallback else { return }
                let enabled = settings.notificationsEnabled
                alertNotifier?.update(
                    aggregate: store.aggregateStatus,
                    sessions: store.snapshot?.sessions ?? [],
                    hasUnavailableProviders: store.snapshot?.unavailableProviders?.isEmpty == false,
                    notifyOnAttention: enabled && settings.notifyOnAttention,
                    notifyOnSessionCompletion: enabled && settings.notifyOnSessionCompletion,
                    notifyOnAllCompletion: enabled && settings.notifyOnCompletion
                )
            }
        )
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        miniSignal.isUpdating ? .terminateCancel : .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        miniSignal.disconnect()
        desktopLightController?.closeImmediately()
        collectorProcess?.stop()
        watcher.stop()
    }

    private func startCollector() {
        let collectorURL = Bundle.main.bundleURL
            .appendingPathComponent("Contents/MacOS/AgentStatusCollector")
        let collector = CollectorProcess(
            binaryURL: collectorURL,
            statusPath: settings.statusFilePath,
            claudeHooksEnabled: settings.claudeCodeStatusMode == .hooks
        )
        collector.start()
        collectorProcess = collector
    }

    private func restartCollector() {
        miniSignal.disconnect()
        collectorProcess?.stop()
        startCollector()
    }

    @objc private func willSleep(_ notification: Notification) {
        miniSignal.suspend()
    }

    @objc private func didWake(_ notification: Notification) {
        miniSignal.resume()
    }

    private func handleUpdateState(_ state: UpdateCheckState) {
        guard settings.notificationsEnabled,
              case let .updateAvailable(update) = state,
              updateChecker.shouldNotifyUser(about: update) else {
            return
        }

        updateChecker.markUserNotified(about: update)

        let content = UNMutableNotificationContent()
        content.title = "Agent Light \(update.version) is available"
        content.body = "You are running \(update.currentVersion). Open Agent Light from the menu bar to view the release."
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "agent-light-update-\(update.version)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}
