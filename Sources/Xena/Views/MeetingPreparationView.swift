import SwiftUI

struct MeetingPreparationView: View {
    let calendar: CalendarMeetingsViewModel
    let event: UnifiedCalendarEvent?
    var initialSelection: MeetingContextSelection?
    let onDismiss: () -> Void

    @State private var draft = MeetingPlan(eventId: UUID().uuidString)
    @State private var selection = MeetingContextSelection()
    @State private var ready: MeetingPlan?
    @State private var related: Set<String> = []
    @State private var removed: Set<String> = []
    @State private var selectedDocuments: Set<String> = []
    @State private var folderDocuments: [String: Set<String>] = [:]
    @State private var documents: [DocumentRecord] = []
    @State private var title = ""
    @State private var search = ""
    @State private var error: String?
    @State private var busy = true
    @State private var loaded = false

    private var folder: String { selection.folder }
    private var folders: [String] { MeetingPlan.folders(plans: calendar.plans, documents: folderDocuments) }
    private var canSave: Bool { loaded && !busy && selection.isValid }

    var body: some View {
        if let ready {
            MeetingContainerView(plan: ready, event: event, startOnOpen: true,
                                 title: title.trimmingCharacters(in: .whitespacesAndNewlines), onDismiss: onDismiss)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.title).foregroundStyle(.indigo)
                        .frame(width: 48, height: 48)
                        .background(.indigo.opacity(0.12), in: .rect(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 4) {
                        if let event {
                            Text(event.title).font(.title2.bold()).lineLimit(1)
                        } else {
                            TextField("New meeting · Add a title", text: $title).textFieldStyle(.plain).font(.title2.bold())
                        }
                        Text([event?.startDate.formatted(), MeetingPreferences.audioLabel].compactMap { $0 }.joined(separator: "  ·  "))
                            .foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 7) {
                    Label("What should Xena listen for?", systemImage: "scope").font(.headline)
                    TextField("Help me handle pricing objections and agree on a next step…", text: $draft.focus, axis: .vertical)
                        .lineLimit(2...4).textFieldStyle(.plain).padding(10)
                        .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 9))
                    Text("Optional. This focus takes priority over your About me preferences.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                MeetingContextPicker(selection: $selection, folders: folders)
                    .disabled(!loaded)
                if !folder.isEmpty { sources }
                if let error { Text(error).foregroundStyle(.red).font(.callout) }
                Divider()
                HStack {
                    Button("Cancel", action: onDismiss).keyboardShortcut(.cancelAction)
                    Spacer()
                    if busy { SwiftUI.ProgressView().controlSize(.small) }
                    if event != nil {
                        Button("Save for later") { save(openMeeting: false) }.disabled(!canSave)
                    }
                    Button("Start recording") { save(openMeeting: true) }
                        .buttonStyle(.borderedProminent).disabled(!canSave)
                }.controlSize(.large)
            }
            .padding(22).frame(width: 550)
            .disabled(busy)
            .interactiveDismissDisabled(busy)
            .onChange(of: folder) { _, name in
                selectedDocuments = folderDocuments[name] ?? []
                related.removeAll()
                removed.removeAll()
            }
            .task {
                defer { busy = false }
                do {
                    calendar.plans = try await calendar.planRepository.plans()
                    if let event { draft = calendar.plans[event.planKey] ?? MeetingPlan(eventId: event.planKey) }
                    selection = initialSelection ?? MeetingContextSelection(folder: draft.folder)
                    documents = try await calendar.documentRepository.listAll()
                    folderDocuments = try await calendar.planRepository.folderDocuments()
                    selectedDocuments = folderDocuments[folder] ?? []
                    loaded = true
                } catch { self.error = error.localizedDescription }
            }
        }
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Find meetings or documents", text: $search).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 7) {
                    Text("Related meetings").font(.subheadline.bold()).foregroundStyle(.secondary)
                    ForEach(calendar.calendarEvents) { entry in
                        meetingRow(key: entry.planKey, title: entry.title, date: entry.startDate)
                    }
                    ForEach(calendar.meetings) { meeting in
                        if !calendar.calendarEvents.contains(where: { $0.planKey == meeting.planKey }) {
                            meetingRow(key: meeting.planKey, title: meeting.title, date: meeting.startedAt)
                        }
                    }
                    Divider()
                    Text("Folder documents").font(.subheadline.bold()).foregroundStyle(.secondary)
                    if documents.isEmpty { Text("Add files in Documents first.").foregroundStyle(.secondary) }
                    ForEach(documents) { doc in
                        if matches(doc.name) {
                            Toggle(doc.name, isOn: membership(doc.id, in: $selectedDocuments))
                        }
                    }
                }.padding(10)
            }.frame(height: 124).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 9))
        }
    }

    private func matches(_ name: String) -> Bool { search.isEmpty || name.localizedCaseInsensitiveContains(search) }

    @ViewBuilder private func meetingRow(key: String, title: String, date: Date) -> some View {
        if key != draft.eventId && matches(title) {
            let existing = calendar.plans[key]?.folder ?? ""
            let included = existing == folder
            HStack {
                Toggle(title, isOn: included ? membership(key, in: $removed, inverted: true) : membership(key, in: $related))
                    .lineLimit(1)
                Spacer()
                if !existing.isEmpty && !included { Text("Move from \(existing)").foregroundStyle(.orange) }
                Text(date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
            }.font(.callout)
        }
    }

    private func membership(_ key: String, in selection: Binding<Set<String>>, inverted: Bool = false) -> Binding<Bool> {
        Binding(get: { selection.wrappedValue.contains(key) != inverted }, set: { selected in
            if selected != inverted { selection.wrappedValue.insert(key) } else { selection.wrappedValue.remove(key) }
        })
    }

    private func save(openMeeting: Bool) {
        guard canSave else { return }
        busy = true
        let plan = MeetingPlan(eventId: draft.eventId, folder: folder,
                               focus: draft.focus.trimmingCharacters(in: .whitespacesAndNewlines))
        Task {
            defer { busy = false }
            do {
                try await calendar.planRepository.save(plan, related: related, removed: removed, documents: selectedDocuments)
                calendar.plans = try await calendar.planRepository.plans()
                if openMeeting { ready = plan } else { onDismiss() }
            } catch { self.error = error.localizedDescription }
        }
    }
}
