import SwiftUI

@main
struct XenaApp: App {
    @State private var navigationCoordinator = NavigationCoordinator()
    @State private var showOnboarding: Bool = !OnboardingViewModel.hasCompletedOnboarding()

    init() {
        // Install crash reporter as early as possible
        CrashReporter.shared.install()
        CrashReporter.shared.logInfo("XenaApp initializing")
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            _ = NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: nil) { _ in
                KeychainService.shared.clearConnections()
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            if showOnboarding {
                OnboardingView { showOnboarding = false }
            } else {
                ContentView(navigationCoordinator: navigationCoordinator)
            }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1000, height: 720)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Xena") {
                    NSApplication.shared.orderFrontStandardAboutPanel()
                }
            }

            CommandGroup(after: .sidebar) {
                Button(navigationCoordinator.sidebarVisible ? "Hide Sidebar" : "Show Sidebar") {
                    navigationCoordinator.sidebarVisible.toggle()
                }
                .keyboardShortcut("s", modifiers: [.control, .command])
                .disabled(showOnboarding)
            }

            CommandGroup(replacing: .newItem) {
                Button("New Meeting") {
                    navigationCoordinator.selectedItem = .meetings
                    navigationCoordinator.preparation = MeetingPreparation()
                }
                .keyboardShortcut("n", modifiers: .command)
            }
        }

        MenuBarExtra("Xena", systemImage: "phone.circle.fill") {
            Button("Show Xena") {
                activateApp()
            }
            Divider()
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
        }
        .menuBarExtraStyle(.menu)
    }

    private func activateApp() {
        NSApplication.shared.activate(ignoringOtherApps: true)
        for window in NSApplication.shared.windows {
            window.makeKeyAndOrderFront(nil)
        }
    }
}

@MainActor
struct ContentView: View {
    @Bindable var navigationCoordinator: NavigationCoordinator
    @AppStorage(CallActivity.preference) private var detectCalls = true
    @AppStorage("calendarAutoStartEnabled") private var reminders = true
    @AppStorage("calendarAutoStartOnlyVideo") private var videoOnly = true
    @AppStorage("calendarAutoStartLeadTime") private var lead = 60.0
    @AppStorage("calendarSyncInterval") private var syncInterval = 300.0
    @State private var events: [UnifiedCalendarEvent] = []
    private struct IslandMeeting: Identifiable {
        let plan: MeetingPlan
        let event: UnifiedCalendarEvent?
        var id: String { plan.eventId }
    }
    @State private var islandMeeting: IslandMeeting?
    @State private var promptIsland = CameraIsland()
    @State private var detection = MeetingDetection()

    var body: some View {
        HStack(spacing: 0) {
            if navigationCoordinator.sidebarVisible {
                SidebarView(selectedItem: $navigationCoordinator.selectedItem)
                Divider()
            }
            PlaceholderView(item: navigationCoordinator.selectedItem ?? .meetings,
                            selectedChatId: navigationCoordinator.selectedChatId)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 800, minHeight: 600)
        .environment(navigationCoordinator)
        .onAppear {
            setupKeyboardShortcuts()
        }
        .task(id: reminders ? syncInterval : 0) {
            events = []
            while reminders && !Task.isCancelled {
                let now = Date()
                let snapshot = await CalendarSyncService.snapshot(from: now, to: now.addingTimeInterval(3600))
                guard !Task.isCancelled else { return }
                events = snapshot
                try? await Task.sleep(for: .seconds(max(60, syncInterval)))
            }
        }
        .task(id: [detectCalls, reminders, videoOnly]) {
            promptIsland.hide()
            while !Task.isCancelled && (detectCalls || reminders) {
                let client = detectCalls ? await Task.detached(priority: .utility) { CallActivity.activeClient() }.value : nil
                guard !Task.isCancelled else { return }
                checkMeeting(client: client)
                try? await Task.sleep(for: .seconds(detectCalls ? 3 : 10))
            }
        }
        .sheet(item: $islandMeeting, onDismiss: { navigationCoordinator.meetingRevision += 1 }) { meeting in
            MeetingContainerView(plan: meeting.plan, event: meeting.event, startOnOpen: true) { islandMeeting = nil }
        }
        .onDisappear { promptIsland.hide() }
    }

    private func checkMeeting(client: String?) {
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet && !($0 is NSPanel) }) else { return }
        let busy = islandMeeting != nil || window.attachedSheet != nil || navigationCoordinator.preparation != nil
        if busy { promptIsland.hide() }
        guard !promptIsland.visible,
              let prompt = detection.evaluate(events: reminders ? events : [], client: client, now: Date(),
                                              lead: lead, videoOnly: videoOnly, busy: busy) else { return }
        promptIsland.prompt(prompt) { plan in
            guard window.attachedSheet == nil, islandMeeting == nil else { return }
            islandMeeting = IslandMeeting(plan: plan, event: prompt.event)
        } prepare: { selection in
            guard window.attachedSheet == nil else { return }
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            navigationCoordinator.selectedItem = .meetings
            navigationCoordinator.preparation = MeetingPreparation(event: prompt.event, selection: selection)
        } expired: {
            detection.expire(prompt)
        }
    }

    private func setupKeyboardShortcuts() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.modifierFlags.contains(.command) {
                switch event.charactersIgnoringModifiers {
                case "1":
                    navigationCoordinator.selectedItem = .meetings
                    return nil
                case "2":
                    navigationCoordinator.selectedItem = .documents
                    return nil
                case "3":
                    navigationCoordinator.selectedItem = .chat
                    return nil
                case "4":
                    navigationCoordinator.selectedItem = .models
                    return nil
                case "5":
                    navigationCoordinator.selectedItem = .settings
                    return nil
                case ",":
                    navigationCoordinator.selectedItem = .settings
                    return nil
                default:
                    break
                }
            }
            return event
        }
    }
}

#Preview {
    @Previewable @State var coordinator = NavigationCoordinator()
    ContentView(navigationCoordinator: coordinator)
}
