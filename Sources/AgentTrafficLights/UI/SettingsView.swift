import AppKit
import SwiftUI
import UniformTypeIdentifiers
@preconcurrency import UserNotifications

struct SettingsView: View {
    private static let githubURL = URL(string: "https://github.com/eddykwang/agent-light")!

    @ObservedObject var settings: AppSettings
    @ObservedObject var miniSignal: MiniSignalController
    @State private var selectedTab: SettingsTab
    @State private var selectedLEDTest: MiniSignalLEDTest = .statusColors
    @State private var selectedAgent: AgentIntegration = .claudeCode
    @State private var launchAtLoginError: String?
    @State private var notificationAuthorizationStatus: UNAuthorizationStatus?
    @State private var notificationTestMessage: String?
    @State private var claudeHooksInstalled = false
    @State private var claudeHooksPresent = false
    @State private var claudeHookMessage: String?
    @State private var copilotHookStatus: CopilotHookInstallStatus = .notInstalled
    @State private var copilotHookMessage: String?
    @State private var lastCopilotEvent: Date?
    @FocusState private var isPathFieldFocused: Bool

    init(settings: AppSettings, miniSignal: MiniSignalController, selectedTab: SettingsTab = .general) {
        self.settings = settings
        self.miniSignal = miniSignal
        _selectedTab = State(initialValue: selectedTab)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar

            Divider()

            contentPane
        }
        .frame(minWidth: 720, minHeight: 500)
        .background(Color(nsColor: .windowBackgroundColor))
        .animation(.smooth(duration: 0.18), value: settings.orientation)
        .animation(.smooth(duration: 0.18), value: settings.claudeCodeStatusMode)
        .animation(.smooth(duration: 0.16), value: selectedTab)
        .onAppear {
            refreshLaunchAtLoginStatus()
            refreshNotificationAuthorizationStatus()
            refreshClaudeHookStatus()
            refreshCopilotHookStatus()
        }
        .task(id: selectedTab) {
            guard selectedTab == .agents else { return }
            while !Task.isCancelled {
                lastCopilotEvent = CopilotHookInstaller.lastReceivedEvent()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 20) {
            appIdentity

            VStack(spacing: 2) {
                ForEach(SettingsTab.allCases) { tab in
                    SettingsTabButton(
                        tab: tab,
                        isSelected: selectedTab == tab
                    ) {
                        selectedTab = tab
                    }
                }
            }

            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.top, 24)
        .frame(width: 218)
        .background(.bar)
    }

    private var appIdentity: some View {
        HStack(spacing: 12) {
            Image(systemName: "circle.grid.3x3")
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text("Agent Light")
                    .font(.system(size: 14, weight: .semibold))
                Text("Local agent monitor")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 4)
    }

    private var contentPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(selectedTab.title)
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.primary)
                    .textSelection(.disabled)

                tabContent
                    .id(selectedTab)
                    .transition(.opacity.combined(with: .scale(scale: 0.99, anchor: .top)))
            }
            .padding(.horizontal, 28)
            .padding(.top, 28)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .general:
            generalPane
        case .agents:
            agentsPane
        case .miniSignal:
            miniSignalPane
        case .notifications:
            notificationsPane
        case .advanced:
            advancedPane
        case .about:
            aboutPane
        }
    }

    private var generalPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup(title: "Appearance") {
                SettingsRow(
                    title: "Traffic light layout",
                    subtitle: settings.orientation == .vertical ? "Vertical menu bar signal" : "Horizontal menu bar signal",
                    systemImage: "menubar.rectangle"
                ) {
                    HStack(spacing: 10) {
                        TrafficLightPreview(orientation: settings.orientation)

                        Picker("Traffic light layout", selection: $settings.orientation) {
                            ForEach(TrafficLightOrientation.allCases) { orientation in
                                Text(orientation.displayName).tag(orientation)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 178)
                    }
                }

                SettingsDivider()

                SettingsToggleRow(
                    title: "Desktop Light",
                    subtitle: "Keep a draggable glass traffic light above your windows and across Spaces.",
                    systemImage: "rectangle.on.rectangle",
                    isOn: $settings.desktopLightVisible
                )
            }

            SettingsGroup(title: "Startup") {
                SettingsToggleRow(
                    title: "Launch at login",
                    subtitle: "Start Agent Light automatically when you sign in to this Mac.",
                    systemImage: "power",
                    isOn: launchAtLoginBinding
                )

                if let launchAtLoginError {
                    SettingsDivider()

                    Text(launchAtLoginError)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                }
            }
        }
    }

    private var miniSignalPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup(title: "Status") {
                SettingsRow(title: "Current light", subtitle: miniSignal.lightReason, systemImage: "trafficlight") {
                    if let session = miniSignal.statusSession {
                        let openAction = OpenCodexAction()
                        if openAction.threadURLToOpen(for: session) != nil {
                            Button("Open Thread") { openAction.openThread(session) }
                        } else if openAction.folderURL(for: session) != nil {
                            Button("Open Project") { openAction.openFolder(session) }
                        }
                    }
                }

                SettingsDivider()

                SettingsRow(title: "Project focus", subtitle: "Choose which projects Mini Signal follows.", systemImage: "folder") {
                    Picker("Project focus", selection: $settings.miniSignalModes.projectPath) {
                        Text("All Projects").tag(nil as String?)
                        ForEach(miniSignal.projects) { project in
                            let duplicateName = miniSignal.projects.filter { $0.name == project.name }.count > 1
                            Text(duplicateName ? project.id : project.name).tag(Optional(project.id))
                        }
                        if let path = settings.miniSignalModes.projectPath, !miniSignal.projects.contains(where: { $0.id == path }) {
                            Text("\(URL(fileURLWithPath: path).lastPathComponent) (inactive)").tag(Optional(path))
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 178)
                }

                SettingsDivider()

                SettingsToggleRow(title: "Completion flash", subtitle: "Briefly flash green when a turn finishes and the light is idle.",
                                  systemImage: "checkmark.seal", isOn: $settings.miniSignalModes.flashOnCompletion)
            }

            SettingsGroup(title: "Night mode") {
                SettingsToggleRow(title: "Scheduled dimming", subtitle: "Use 15% of your usual brightness during these hours.",
                                  systemImage: "moon", isOn: $settings.miniSignalModes.nightEnabled)

                if settings.miniSignalModes.nightEnabled {
                    SettingsDivider()

                    SettingsRow(title: "Quiet hours", subtitle: "Mac local time. Matching times apply all day.", systemImage: "clock") {
                        HStack(spacing: 8) {
                            DatePicker("Start of quiet hours", selection: nightTimeBinding(\.nightStartMinute), displayedComponents: .hourAndMinute)
                                .labelsHidden()
                            Text("to").foregroundStyle(.secondary)
                            DatePicker("End of quiet hours", selection: nightTimeBinding(\.nightEndMinute), displayedComponents: .hourAndMinute)
                                .labelsHidden()
                        }
                    }

                    SettingsDivider()

                    SettingsToggleRow(title: "Only show attention", subtitle: "During quiet hours, show failures and input requests.",
                                      systemImage: "exclamationmark.circle", isOn: $settings.miniSignalModes.nightAttentionOnly)
                }
            }

            miniSignalDeviceGroup
        }
    }

    private var miniSignalDeviceGroup: some View {
        SettingsGroup(title: "Device") {
            SettingsRow(title: "LED brightness", subtitle: miniSignalSubtitle, systemImage: "lightbulb") {
                let brightness = Binding(
                    get: { Double(settings.miniSignalBrightness) },
                    set: { settings.miniSignalBrightness = UInt8($0.rounded()) }
                )
                let percentage = (brightness.wrappedValue / 255).formatted(.percent.precision(.fractionLength(0)))

                HStack(spacing: 8) {
                    Slider(value: brightness, in: 0...255, step: 1) {
                        Text("Mini Signal brightness")
                    }
                        .labelsHidden()
                        .frame(width: 126)
                        .accessibilityValue(percentage)
                        .disabled(miniSignal.brightnessAvailability != .available || miniSignal.isUpdating
                                  || miniSignal.activeLEDTest == .dayNightBrightness)
                    Text(percentage)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 42, alignment: .trailing)
                        .accessibilityHidden(true)
                }
            }

            SettingsDivider()

            miniSignalTestRow

            SettingsDivider()

            SettingsRow(title: "Firmware", subtitle: miniSignal.firmwareStatus, systemImage: "arrow.down.circle") {
                if miniSignal.isUpdating {
                    ProgressView().controlSize(.small)
                } else if miniSignal.canUpdateFirmware {
                    Button("Update Mini Signal") { miniSignal.updateFirmware() }
                }
            }
        }
    }

    private var miniSignalTestRow: some View {
        let test = miniSignal.activeLEDTest ?? selectedLEDTest
        let unavailable = miniSignal.ledTestUnavailableReason(test)
        let selection = Binding(get: { test }, set: { selectedLEDTest = $0 })

        return SettingsRow(title: "LED test", subtitle: miniSignal.ledTestMessage ?? unavailable ?? test.summary,
                           systemImage: "checkmark.circle", subtitleLineLimit: nil) {
            HStack(spacing: 8) {
                Picker("LED test pattern", selection: selection) {
                    ForEach(MiniSignalLEDTest.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .labelsHidden()
                .frame(width: 150)
                .disabled(miniSignal.activeLEDTest != nil || miniSignal.isUpdating)

                if miniSignal.activeLEDTest != nil {
                    Button("Stop Test") { miniSignal.stopPreview() }
                } else {
                    Button("Run Test") { miniSignal.startLEDTest(test) }
                        .disabled(unavailable != nil)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(2)
        }
    }

    private func nightTimeBinding(_ key: WritableKeyPath<MiniSignalModes, Int>) -> Binding<Date> {
        Binding {
            let minute = settings.miniSignalModes[keyPath: key]
            return Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? .now
        } set: { date in
            let time = Calendar.current.dateComponents([.hour, .minute], from: date)
            settings.miniSignalModes[keyPath: key] = (time.hour ?? 0) * 60 + (time.minute ?? 0)
        }
    }

    private var miniSignalSubtitle: String {
        switch miniSignal.brightnessAvailability {
        case .disconnected: "Connect Mini Signal with USB-C."
        case .firmwareUpdateRequired: "Update Mini Signal firmware to adjust brightness."
        case .available: "Adjusts the board’s LED while an agent status is lit."
        }
    }

    private var claudeCodePane: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup(title: "Mode comparison") {
                ClaudeModeComparisonTable()
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            }

            SettingsGroup(title: "Claude Code hooks") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Hooks ask Claude Code to send lifecycle status events to Agent Light, such as working, permission needed, input needed, and completed.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Agent Light only stores status metadata. It does not access or store your prompts, tool inputs, or model responses.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)

                SettingsDivider()

                SettingsRow(
                    title: "Status detection",
                    subtitle: claudeDetectionSubtitle,
                    systemImage: "claude.code.brand"
                ) {
                    Picker("Claude Code status detection", selection: claudeModeBinding) {
                        ForEach(ClaudeCodeStatusMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 170)
                }

                SettingsDivider()

                SettingsRow(
                    title: claudeHooksInstalled ? "Hooks installed" : (claudeHooksPresent ? "Hooks need reinstalling" : "Hooks not installed"),
                    subtitle: claudeHooksInstalled
                        ? "Agent Light hook entries are present in Claude Code settings."
                        : "Install or repair hooks at the current app path before using Hooks mode.",
                    systemImage: claudeHooksInstalled ? "checkmark.seal" : "link.badge.plus"
                ) {
                    HStack(spacing: 8) {
                        Button {
                            installClaudeHooks()
                        } label: {
                            Label("Install", systemImage: "plus")
                        }
                        .disabled(claudeHooksInstalled)

                        Button {
                            removeClaudeHooks()
                        } label: {
                            Label("Remove", systemImage: "minus")
                        }
                        .disabled(!claudeHooksPresent)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if let claudeHookMessage {
                    SettingsDivider()

                    Text(claudeHookMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                }
            }
        }
    }

    private var agentsPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            Picker("Agent integration", selection: $selectedAgent) {
                ForEach(AgentIntegration.allCases) { agent in
                    Text(agent.displayName).tag(agent)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 360)

            switch selectedAgent {
            case .codex:
                CodexHooksView()
            case .claudeCode:
                claudeCodePane
            case .copilotCLI:
                copilotCLIPane
            }
        }
    }

    private var copilotCLIPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsInfoBox(
                title: "Copilot CLI uses local lifecycle hooks",
                message: "Hooks report work, completion, permission or input requests, and unrecoverable errors or session timeouts. Agent Light stores only status metadata."
            )

            SettingsGroup(title: "Copilot CLI hooks") {
                SettingsRow(
                    title: copilotHookStatusTitle,
                    subtitle: copilotHookStatusSubtitle,
                    systemImage: copilotHookStatusIcon
                ) {
                    HStack(spacing: 8) {
                        Button {
                            installCopilotHooks()
                        } label: {
                            Label(copilotHookStatus == .needsReinstall ? "Reinstall" : "Install", systemImage: "plus")
                        }
                        .disabled(copilotHookStatus == .installed || copilotHookStatus == .conflict)

                        Button {
                            removeCopilotHooks()
                        } label: {
                            Label("Remove", systemImage: "minus")
                        }
                        .disabled(copilotHookStatus == .notInstalled || copilotHookStatus == .conflict)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                SettingsDivider()

                SettingsRow(
                    title: "Configuration file",
                    subtitle: CopilotHookInstaller.defaultHooksURL.path,
                    systemImage: "doc.text"
                ) {
                    Text("User hook")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                if let copilotHookMessage {
                    SettingsDivider()

                    Text(copilotHookMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                }
            }

            SettingsInfoBox(
                title: "Start a new Copilot CLI session after changes",
                message: "Copilot loads user hooks when a session starts. Agent Light does not install, sign in to, or update Copilot CLI itself."
            )
        }
    }

    private var advancedPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsInfoBox(
                title: "Most users should keep the default",
                message: "Agent Light reads a local JSON status file written by its collector. Change this only if you are debugging, testing another collector, or intentionally using a custom compatible status file."
            )

            SettingsGroup(title: "Status source") {
                SettingsRow(
                    title: "Status file",
                    subtitle: isUsingDefaultStatusFile ? "Default local status file." : "Custom local status file.",
                    systemImage: "doc.text.magnifyingglass"
                ) {
                    TextField("Status source path", text: $settings.statusFilePath)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .focused($isPathFieldFocused)
                        .frame(width: 290)
                }

                SettingsDivider()

                SettingsRow(
                    title: "File actions",
                    subtitle: "Reveal the current file or restore the default path.",
                    systemImage: "folder"
                ) {
                    HStack(spacing: 8) {
                        Button {
                            chooseStatusFile()
                        } label: {
                            Image(systemName: "folder")
                                .frame(width: 18)
                        }
                        .help("Choose status file")
                        .accessibilityLabel("Choose status file")

                        Button {
                            revealStatusFile()
                        } label: {
                            Image(systemName: "arrow.up.forward.square")
                                .frame(width: 18)
                        }
                        .help("Reveal status file")
                        .accessibilityLabel("Reveal status file")

                        Button {
                            settings.statusFilePath = AppSettings.defaultStatusFilePath
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .frame(width: 18)
                        }
                        .disabled(isUsingDefaultStatusFile)
                        .help("Use default status file")
                        .accessibilityLabel("Use default status file")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    private var notificationsPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup(title: "Agent Light notifications") {
                SettingsToggleRow(
                    title: "Allow notifications",
                    subtitle: "Turn off all Agent Light notifications.",
                    systemImage: "bell.badge",
                    isOn: $settings.notificationsEnabled
                )

                SettingsDivider()

                VStack(spacing: 0) {
                    SettingsToggleRow(
                        title: "Needs attention",
                        subtitle: "Notify when an agent needs input or fails.",
                        systemImage: "hand.raised",
                        isOn: $settings.notifyOnAttention
                    )

                    SettingsDivider()

                    SettingsRow(
                        title: "Completion",
                        subtitle: settings.completionNotificationMode.description,
                        systemImage: "checkmark.circle"
                    ) {
                        Picker("Completion notifications", selection: $settings.completionNotificationMode) {
                            ForEach(CompletionNotificationMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 232)
                    }

                    SettingsDivider()

                    SettingsInfoBox(
                        title: "When notifications fire",
                        message: "Completion alerts use turn completion events. Each agent can notify you when it needs input or fails, even when another agent already controls the light."
                    )
                }
                .disabled(!settings.notificationsEnabled)
                .opacity(settings.notificationsEnabled ? 1 : 0.55)
            }

            SettingsGroup(title: "macOS permission") {
                SettingsRow(
                    title: "System permission",
                    subtitle: notificationPermissionSubtitle,
                    systemImage: notificationPermissionIcon
                ) {
                    Menu {
                        Button("Task Completed") {
                            sendTestNotification(title: "Task completed", sound: .completion)
                        }
                        Button("Needs Input") {
                            sendTestNotification(title: "Agent needs input", sound: .needsInput)
                        }
                    } label: {
                        Label("Send Test", systemImage: "paperplane")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .help("Send a test notification")
                    .accessibilityLabel("Send a test notification")
                }

                if let notificationTestMessage {
                    SettingsDivider()

                    Text(notificationTestMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                }
            }
        }
    }

    private var aboutPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup(title: "Application") {
                HStack(alignment: .center, spacing: 18) {
                    Image(nsImage: TrafficLightIconRenderer.image(status: .working, orientation: .horizontal))
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 66, height: 48)
                        .background(.black.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 5) {
                        Text("Agent Light")
                            .font(.system(size: 17, weight: .semibold))
                        Text("Version \(appVersion)")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("A quiet menu bar app that watches local Codex, Claude Code, and Copilot CLI sessions and tells you when work is running, done, blocked, or failed.")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer()
                }
                .padding(20)
            }

            SettingsGroup(title: "Open source") {
                SettingsRow(
                    title: "GitHub",
                    subtitle: Self.githubURL.absoluteString,
                    systemImage: "chevron.left.forwardslash.chevron.right"
                ) {
                    Button {
                        NSWorkspace.shared.open(Self.githubURL)
                    } label: {
                        Label("Open", systemImage: "arrow.up.forward.square")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: {
                settings.launchAtLogin
            },
            set: { newValue in
                do {
                    try LaunchAtLoginController.setEnabled(newValue)
                    settings.launchAtLogin = newValue
                    refreshLaunchAtLoginStatus()
                } catch {
                    settings.launchAtLogin = false
                    launchAtLoginError = "macOS could not update the login item. Move the app to Applications and try again."
                }
            }
        )
    }

    private func refreshLaunchAtLoginStatus() {
        switch LaunchAtLoginController.state {
        case .enabled:
            if !settings.launchAtLogin {
                settings.launchAtLogin = true
            }
            launchAtLoginError = nil
        case .requiresApproval:
            launchAtLoginError = settings.launchAtLogin
                ? "macOS is waiting for approval in System Settings > General > Login Items."
                : nil
        case .notRegistered:
            launchAtLoginError = settings.launchAtLogin
                ? "Launch at login is not registered yet. Turn it off and on again to retry."
                : nil
        case .notFound:
            launchAtLoginError = settings.launchAtLogin
                ? "macOS cannot find this app as a login item. Move Agent Light to Applications and turn this on again."
                : nil
        case .unknown:
            launchAtLoginError = settings.launchAtLogin
                ? "macOS reported an unknown login item state."
                : nil
        }
    }

    private var claudeDetectionSubtitle: String {
        if settings.claudeCodeStatusMode == .hooks, !claudeHooksInstalled {
            return "Hooks mode is selected, but hook entries are not installed yet."
        }
        return settings.claudeCodeStatusMode.description
    }

    private var copilotHookStatusTitle: String {
        switch copilotHookStatus {
        case .notInstalled: return "Hooks not installed"
        case .installed: return "Hooks configured"
        case .needsReinstall: return "Hooks need reinstalling"
        case .conflict: return "Hook file conflict"
        }
    }

    private var copilotHookStatusSubtitle: String {
        switch copilotHookStatus {
        case .notInstalled:
            return "Install the user hook to monitor local Copilot CLI sessions."
        case .installed:
            if let lastCopilotEvent {
                return "Last cached event: \(lastCopilotEvent.formatted(date: .abbreviated, time: .standard))."
            }
            return "No recent events received. Start a new CLI session; managed policy can disable user hooks."
        case .needsReinstall:
            return "The app path or required event entries changed. Reinstall the hook."
        case .conflict:
            return "Agent Light will not overwrite or remove a mixed or unrelated agent-light.json file."
        }
    }

    private var copilotHookStatusIcon: String {
        switch copilotHookStatus {
        case .installed: return "checkmark.seal"
        case .needsReinstall: return "arrow.clockwise.circle"
        case .conflict: return "exclamationmark.triangle"
        case .notInstalled: return "link.badge.plus"
        }
    }

    private var notificationPermissionSubtitle: String {
        switch notificationAuthorizationStatus {
        case .authorized:
            return "Allowed by macOS. Agent Light can show banners."
        case .denied:
            return "Blocked by macOS. Enable Agent Light in System Settings > Notifications."
        case .notDetermined:
            return "Not registered yet. Send a test notification to ask macOS for permission."
        case .provisional:
            return "Allowed quietly by macOS."
        case .ephemeral:
            return "Temporarily allowed by macOS."
        case .none:
            return "Checking macOS notification permission..."
        @unknown default:
            return "macOS returned an unknown permission state."
        }
    }

    private var notificationPermissionIcon: String {
        switch notificationAuthorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return "bell"
        case .denied:
            return "bell.slash"
        case .notDetermined, .none:
            return "questionmark.circle"
        @unknown default:
            return "exclamationmark.triangle"
        }
    }

    private func refreshNotificationAuthorizationStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            Task { @MainActor in
                notificationAuthorizationStatus = settings.authorizationStatus
            }
        }
    }

    /// Selecting "Hooks" auto-installs the hook if it isn't present yet, so the picker can never
    /// leave the app in hooks mode without the hook actually wired into Claude Code settings.
    /// Selecting "Transcript" only switches the mode; removal stays an explicit action.
    private var claudeModeBinding: Binding<ClaudeCodeStatusMode> {
        Binding(
            get: { settings.claudeCodeStatusMode },
            set: { newMode in
                switch newMode {
                case .hooks:
                    if claudeHooksInstalled {
                        settings.claudeCodeStatusMode = .hooks
                    } else {
                        installClaudeHooks()
                    }
                case .automatic:
                    settings.claudeCodeStatusMode = .automatic
                }
            }
        )
    }

    private func refreshClaudeHookStatus() {
        claudeHooksInstalled = ClaudeHookInstaller.isInstalled(hookBinaryURL: claudeHookBinaryURL)
        claudeHooksPresent = ClaudeHookInstaller.containsHooks()
    }

    private func installClaudeHooks() {
        do {
            try ClaudeHookInstaller.install(hookBinaryURL: claudeHookBinaryURL)
            settings.claudeCodeStatusMode = .hooks
            claudeHooksInstalled = true
            claudeHooksPresent = true
            claudeHookMessage = "Claude Code hooks are enabled. New Claude sessions will report precise permission, input, and completion events to Agent Light."
        } catch {
            settings.claudeCodeStatusMode = .automatic
            refreshClaudeHookStatus()
            claudeHookMessage = "Agent Light could not update \(ClaudeHookInstaller.defaultSettingsURL.path): \(error.localizedDescription)"
        }
    }

    private func removeClaudeHooks() {
        do {
            try ClaudeHookInstaller.remove()
            settings.claudeCodeStatusMode = .automatic
            claudeHooksInstalled = false
            claudeHooksPresent = false
            claudeHookMessage = "Claude Code hooks were removed. Agent Light is using default transcript detection."
        } catch {
            refreshClaudeHookStatus()
            claudeHookMessage = "Agent Light could not update \(ClaudeHookInstaller.defaultSettingsURL.path): \(error.localizedDescription)"
        }
    }

    private func refreshCopilotHookStatus() {
        copilotHookStatus = CopilotHookInstaller.status(hookBinaryURL: copilotHookBinaryURL)
    }

    private func installCopilotHooks() {
        do {
            try CopilotHookInstaller.install(hookBinaryURL: copilotHookBinaryURL)
            refreshCopilotHookStatus()
            copilotHookMessage = "Copilot CLI hooks are installed. Start a new Copilot CLI session to begin reporting status."
        } catch {
            refreshCopilotHookStatus()
            copilotHookMessage = error.localizedDescription
        }
    }

    private func removeCopilotHooks() {
        do {
            try CopilotHookInstaller.remove()
            refreshCopilotHookStatus()
            copilotHookMessage = "Copilot CLI hooks and Agent Light's cached Copilot status files were removed."
        } catch {
            refreshCopilotHookStatus()
            copilotHookMessage = error.localizedDescription
        }
    }

    private func sendTestNotification(title: String, sound: SessionAlertSound) {
        let center = UNUserNotificationCenter.current()

        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error {
                Task { @MainActor in
                    notificationTestMessage = "macOS could not request notification permission: \(error.localizedDescription)"
                    refreshNotificationAuthorizationStatus()
                }
                return
            }

            guard granted else {
                Task { @MainActor in
                    notificationTestMessage = "macOS denied notification permission. Open System Settings > Notifications and allow Agent Light."
                    refreshNotificationAuthorizationStatus()
                }
                return
            }

            Task { @MainActor in
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = "Agent Light test notification"
                do {
                    try await sound.send(content, identifier: "agent-light-test-\(UUID().uuidString)")
                    notificationTestMessage = "Test notification sent. If you don’t hear it, check Play sound for notification in System Settings > Notifications > Agent Light."
                } catch {
                    notificationTestMessage = "macOS could not send the test notification: \(error.localizedDescription)"
                }
                refreshNotificationAuthorizationStatus()
            }
        }
    }

    private var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String

        switch (version, build) {
        case let (.some(version), .some(build)):
            return "\(version) (\(build))"
        case let (.some(version), .none):
            return version
        default:
            return "Development build"
        }
    }

    private var claudeHookBinaryURL: URL {
        Bundle.main.bundleURL
            .appendingPathComponent("Contents/MacOS/AgentClaudeHook")
    }

    private var copilotHookBinaryURL: URL {
        Bundle.main.bundleURL
            .appendingPathComponent("Contents/MacOS/AgentCopilotHook")
    }

    private var isUsingDefaultStatusFile: Bool {
        settings.statusFilePath == AppSettings.defaultStatusFilePath
    }

    private func chooseStatusFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.json]
        panel.directoryURL = URL(fileURLWithPath: settings.statusFilePath).deletingLastPathComponent()

        if panel.runModal() == .OK, let url = panel.url {
            settings.statusFilePath = url.path
        }
    }

    private func revealStatusFile() {
        let url = URL(fileURLWithPath: settings.statusFilePath)
        let revealURL = FileManager.default.fileExists(atPath: url.path)
            ? url
            : url.deletingLastPathComponent()

        NSWorkspace.shared.activateFileViewerSelecting([revealURL])
    }
}

enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case agents
    case miniSignal
    case notifications
    case advanced
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general:
            return "General"
        case .agents:
            return "Agents"
        case .miniSignal:
            return "Mini Signal"
        case .notifications:
            return "Notification"
        case .advanced:
            return "Advanced"
        case .about:
            return "About"
        }
    }

    var systemImage: String {
        switch self {
        case .general:
            return "slider.horizontal.3"
        case .agents:
            return "person.2"
        case .miniSignal:
            return "lightbulb"
        case .notifications:
            return "bell"
        case .advanced:
            return "wrench.and.screwdriver"
        case .about:
            return "info.circle"
        }
    }
}

private struct SettingsTabButton: View {
    let tab: SettingsTab
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                MonochromeIcon(
                    systemImage: tab.systemImage,
                    size: 24,
                    imageSize: 15,
                    isSelected: isSelected
                )

                Text(tab.title)
                    .font(.system(size: 14, weight: .semibold))

                Spacer()
            }
            .foregroundStyle(isSelected ? .white : .primary)
            .padding(.horizontal, 9)
            .frame(height: 36)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
        .accessibilityIdentifier("settings-tab-\(tab.rawValue)")
    }
}

private struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(.leading, 20)

            VStack(spacing: 0) {
                content
            }
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.primary.opacity(0.05), lineWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .frame(maxWidth: 570, alignment: .leading)
    }
}

private struct SettingsRow<Trailing: View>: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let subtitleLineLimit: Int?
    @ViewBuilder let trailing: Trailing

    init(
        title: String,
        subtitle: String,
        systemImage: String,
        subtitleLineLimit: Int? = 2,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.subtitleLineLimit = subtitleLineLimit
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            MonochromeIcon(systemImage: systemImage, size: 28, imageSize: 16)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(subtitleLineLimit)
            }
            .layoutPriority(1)

            Spacer(minLength: 18)

            trailing
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 54)
    }
}

private struct SettingsToggleRow: View {
    let title: String
    let subtitle: String
    let systemImage: String
    @Binding var isOn: Bool

    var body: some View {
        SettingsRow(
            title: title,
            subtitle: subtitle,
            systemImage: systemImage
        ) {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}

private struct SettingsInfoBox: View {
    let title: String
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "info.circle")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.05), lineWidth: 1)
        }
        .frame(maxWidth: 570, alignment: .leading)
    }
}

private struct ClaudeModeComparisonTable: View {
    private let rows: [ClaudeModeComparisonRow] = [
        .init(
            status: "Green: working",
            defaultValue: "Detects active turns from transcripts",
            hooksValue: "Detects active turns from lifecycle events"
        ),
        .init(
            status: "Yellow: needs input",
            defaultValue: "Permission and input alerts require hooks",
            hooksValue: "More precise for permission and input"
        ),
        .init(
            status: "Red: failed",
            defaultValue: "Explicit failures require hooks",
            hooksValue: "Can show explicit stop failures"
        ),
        .init(
            status: "Idle",
            defaultValue: "Inferred after transcript settles",
            hooksValue: "Reported when Claude finishes"
        ),
        .init(
            status: "Completion alerts",
            defaultValue: "Unavailable without hooks",
            hooksValue: "Sent on confirmed turn completion"
        ),
        .init(
            status: "Privacy",
            defaultValue: "Local only",
            hooksValue: "Same; status metadata only"
        )
    ]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 9) {
            GridRow {
                header("Status")
                header("Transcript")
                header("Hooks")
            }

            Divider()
                .gridCellColumns(3)

            ForEach(rows) { row in
                GridRow(alignment: .top) {
                    Text(row.status)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                    value(row.defaultValue)
                    value(row.hooksValue)
                }
            }
        }
    }

    private func header(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
    }

    private func value(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ClaudeModeComparisonRow: Identifiable {
    let status: String
    let defaultValue: String
    let hooksValue: String

    var id: String { status }
}

private struct SettingsDivider: View {
    var body: some View {
        Divider()
            .padding(.leading, 58)
    }
}

private struct MonochromeIcon: View {
    let systemImage: String
    let size: CGFloat
    let imageSize: CGFloat
    var isSelected = false

    var body: some View {
        Group {
            if systemImage == "claude.code.brand" {
                Image(nsImage: ProviderIconRenderer.image(
                    provider: "claude-code",
                    size: NSSize(width: imageSize + 2, height: imageSize + 2),
                    tint: iconTint
                ))
                    .frame(width: imageSize + 2, height: imageSize + 2)
            } else if systemImage == "codex.brand" {
                Image(nsImage: ProviderIconRenderer.image(
                    provider: "codex",
                    size: NSSize(width: imageSize + 2, height: imageSize + 2),
                    tint: iconTint
                ))
                    .frame(width: imageSize + 2, height: imageSize + 2)
            } else {
                Image(systemName: systemImage)
                    .font(.system(size: imageSize, weight: .regular))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(isSelected ? .white : .secondary)
            }
        }
        .frame(width: size, height: size)
    }

    private var iconTint: NSColor {
        isSelected ? .white : .secondaryLabelColor
    }
}

private struct TrafficLightPreview: View {
    let orientation: TrafficLightOrientation

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.75))

            Image(nsImage: TrafficLightIconRenderer.image(status: .working, orientation: orientation))
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .padding(10)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
        }
        .frame(width: 48, height: 38)
    }
}
