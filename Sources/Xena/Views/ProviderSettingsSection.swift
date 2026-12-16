import SwiftUI

extension ProviderCapability {
    var displayLabel: String {
        switch self {
        case .textGeneration: "Chat & suggestions"
        case .embedding: "Context search"
        case .speechToText: "Transcription"
        case .vision: "Document vision"
        case .textToSpeech: "Speech synthesis"
        }
    }

    var shortLabel: String {
        switch self {
        case .textGeneration: "Chat"
        case .embedding: "Search"
        case .vision: "Vision"
        case .speechToText, .textToSpeech: displayLabel
        }
    }

    var icon: String {
        switch self {
        case .textGeneration: "sparkles"
        case .embedding: "text.magnifyingglass"
        case .speechToText: "waveform"
        case .vision: "doc.viewfinder"
        case .textToSpeech: "speaker.wave.2"
        }
    }

    static let editable: [Self] = [.textGeneration, .speechToText, .embedding, .vision]
}

@MainActor
struct ProviderSettingsSection: View {
    let viewModel: SettingsViewModel
    @State private var editing: ProviderConfiguration?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Active models").font(.headline)
                Spacer()
                Button("Add provider", systemImage: "plus") { editing = .custom() }
                    .buttonStyle(.borderedProminent)
            }
            WorkspaceCard {
                ForEach(ProviderCapability.editable, id: \.self) { capability in
                    if capability != .textGeneration { Divider().padding(.leading, 50) }
                    ActiveModelRow(viewModel: viewModel, capability: capability)
                }
            }
            Text("Cloud models receive the content used for that task. Changes apply to new sessions.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text("Connections").font(.headline).padding(.top, 6)
            WorkspaceCard {
                ForEach(viewModel.providers) { config in
                    if config.id != viewModel.providers.first?.id { Divider().padding(.leading, 60) }
                    Button { editing = config } label: {
                        HStack(spacing: 12) {
                            FeatureIcon(icon: config.isCustom ? "server.rack" : "cloud", tint: config.isCustom ? .teal : .indigo)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(config.name).fontWeight(.medium).lineLimit(1)
                                Text(config.isCustom ? config.baseURL.host ?? config.api.rawValue : ProviderCapability.editable.filter { config.supportedCapabilities.contains($0) }.map(\.shortLabel).joined(separator: " · "))
                                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            if viewModel.isProviderConfigured(config.id) {
                                Label("Saved", systemImage: "checkmark.circle.fill").foregroundStyle(.teal)
                            } else { Text("Set up").foregroundStyle(.secondary) }
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 11).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
        .sheet(item: $editing) { config in
            ProviderDetailSheet(config: config, viewModel: viewModel)
        }
    }
}

private struct ActiveModelRow: View {
    let viewModel: SettingsViewModel
    let capability: ProviderCapability
    @State private var choosing = false
    @State private var search = ""

    var body: some View {
        let provider = viewModel.selectedProvider(for: capability)
        let modelID = viewModel.selectedModelIdFor(capability)
        let model = provider?.availableModels.first { $0.capability == capability && $0.id == modelID }
        let cloud = viewModel.isCloudProvider(for: capability)
        Button { search = ""; choosing = true } label: {
            HStack(spacing: 10) {
                Image(systemName: capability.icon).foregroundStyle(.indigo).frame(width: 24)
                Text(capability.displayLabel).fixedSize()
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(provider?.name ?? (cloud ? "Choose provider" : "On this Mac"))
                        .foregroundStyle(cloud ? Color.accentColor : .secondary)
                    if let provider {
                        Text(viewModel.isProviderConfigured(provider.id) ? model?.name ?? modelID : "API key needed")
                            .font(.caption).foregroundStyle(.secondary).truncationMode(.middle)
                    }
                }.lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.caption.bold()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $choosing, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                WorkspaceSearch(prompt: "Search providers and models", text: $search)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        choice("On this Mac", providerID: "local", modelID: "")
                        ForEach(viewModel.providers.filter { viewModel.isProviderConfigured($0.id) }) { config in
                            let models = config.availableModels.filter { $0.capability == capability && ($0.matches(search) || config.name.localizedCaseInsensitiveContains(search)) }
                            if !models.isEmpty {
                                Text(config.name).font(.headline).foregroundStyle(.secondary).padding(.top, 8)
                                ForEach(models) { model in
                                    choice(model.name, providerID: config.id, modelID: model.id)
                                }
                            }
                        }
                    }
                }
                Text("Set up a connection below to use its models.").font(.callout).foregroundStyle(.secondary)
            }.padding(14).frame(width: 360, height: 300)
        }
    }

    private func choice(_ label: String, providerID: String, modelID: String) -> some View {
        let selected = viewModel.selectedProviderIdFor(capability) == providerID && viewModel.selectedModelIdFor(capability) == modelID
        return Button {
            viewModel.selectCloudProvider(for: capability, providerId: providerID, modelId: modelID)
            choosing = false
        } label: {
            HStack {
                Text(label).lineLimit(1).truncationMode(.middle)
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
            }.padding(7).background(Color.accentColor.opacity(selected ? 0.1 : 0), in: .rect(cornerRadius: 7)).contentShape(Rectangle())
        }.buttonStyle(.plain).help(modelID.isEmpty ? label : modelID)
    }
}

private extension CloudModelDefinition {
    func matches(_ search: String) -> Bool {
        search.isEmpty || name.localizedCaseInsensitiveContains(search) || id.localizedCaseInsensitiveContains(search)
    }
}

struct ProviderDetailSheet: View {
    let config: ProviderConfiguration
    let viewModel: SettingsViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var address: String
    @State private var api: ProviderAPI
    @State private var key = ""
    @State private var models: [CloudModelDefinition]
    @State private var search = ""
    @State private var selection: String?
    @State private var fetchTask: Task<Void, Never>?
    @State private var error: String?
    @State private var fetched = false
    @State private var confirmRemoval = false

    init(config: ProviderConfiguration, viewModel: SettingsViewModel) {
        self.config = config
        self.viewModel = viewModel
        _name = State(initialValue: config.name)
        _address = State(initialValue: config.name.isEmpty ? "" : config.baseURL.absoluteString)
        _api = State(initialValue: config.api)
        let textModels = config.availableModels.filter { $0.capability == .textGeneration }
        _models = State(initialValue: textModels)
        if viewModel.selectedProviderIdFor(.textGeneration) == config.id {
            let active = viewModel.selectedModelIdFor(.textGeneration)
            _selection = State(initialValue: textModels.first { $0.id == active }?.id)
        }
    }

    private var saved: Bool { viewModel.isProviderConfigured(config.id) }
    private var url: URL? { ProviderConfiguration.validatedBaseURL(address) }
    private var cleanKey: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canReuse: Bool { saved && url == config.baseURL }
    private var hasKey: Bool { canReuse || !cleanKey.isEmpty }
    private var needsSelection: Bool {
        viewModel.selectedProviderIdFor(.textGeneration) == config.id && selection == nil &&
            !models.contains { $0.id == viewModel.selectedModelIdFor(.textGeneration) }
    }
    private var busy: Bool { fetchTask != nil }
    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var modelID: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canAdd: Bool {
        !modelID.isEmpty && !modelID.contains(where: \.isWhitespace) && !models.contains { $0.id == modelID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                FeatureIcon(icon: config.isCustom ? "server.rack" : "cloud", tint: .indigo)
                VStack(alignment: .leading, spacing: 2) {
                    Text(config.name.isEmpty ? "Add provider" : config.name).font(.title2.bold()).lineLimit(1)
                    Text(config.isCustom ? "Chat & live suggestions" : api.rawValue + "  ·  " + (url?.host ?? ""))
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close", systemImage: "xmark.circle.fill") { dismiss() }
                    .buttonStyle(.plain).labelStyle(.iconOnly).font(.title2).foregroundStyle(.secondary)
            }
            connectionFields.disabled(busy)
            HStack {
                Text("Text models").font(.headline)
                Text("\(models.count)").foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                if busy { SwiftUI.ProgressView().controlSize(.small) }
                if fetched { Label("Fetched", systemImage: "checkmark.circle.fill").foregroundStyle(.teal).font(.callout) }
                Button("Fetch models", systemImage: "arrow.clockwise") { fetch() }
                    .disabled(busy || url == nil || (!hasKey && config.id != ProviderCatalog.openRouter.id))
            }
            HStack {
                WorkspaceSearch(prompt: "Search or enter an exact model ID", text: $search)
                Button("Add ID") {
                    models.insert(.init(id: modelID, name: modelID, capability: .textGeneration), at: 0)
                    selection = modelID
                    search = ""
                }.disabled(!canAdd || busy)
            }
            modelList
            if let error {
                Label(error, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.red)
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
            if let selection {
                Text("Use for chat & suggestions: \(selection)").lineLimit(1).truncationMode(.middle).help(selection)
            } else if needsSelection {
                Text("Choose a replacement for the active model before saving.").foregroundStyle(.secondary)
            } else {
                Label("Keys stay in Keychain. Select a model to make it active.", systemImage: "lock").foregroundStyle(.secondary).font(.callout)
            }
            HStack {
                if saved || (config.isCustom && !config.name.isEmpty) {
                    Button(config.isCustom ? "Delete provider" : "Remove key", role: .destructive) { confirmRemoval = true }
                        .disabled(busy)
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(selection == nil ? "Save" : "Save & use") { save() }.buttonStyle(.borderedProminent)
                    .disabled(busy || cleanName.isEmpty || url == nil || !hasKey || models.isEmpty || needsSelection)
            }.controlSize(.large)
        }
        .padding(22).frame(width: 550, height: config.isCustom ? 548 : 500)
        .background(Color(nsColor: .windowBackgroundColor))
        .onDisappear { fetchTask?.cancel() }
        .onChange(of: address) { old, new in
            if ProviderConfiguration.validatedBaseURL(old) != ProviderConfiguration.validatedBaseURL(new) {
                key = ""
                resetEndpoint()
            }
        }
        .onChange(of: api) { resetEndpoint() }
        .onChange(of: key) { error = nil; fetched = false }
        .alert("Remove this connection?", isPresented: $confirmRemoval) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) {
                do { try viewModel.removeProvider(config.id); dismiss() }
                catch { self.error = error.localizedDescription }
            }
        } message: { Text("The key will be deleted and tasks using this provider will switch back to this Mac.") }
    }

    private var connectionFields: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
            if config.isCustom {
                GridRow {
                    Text("Name")
                    TextField("My provider", text: $name)
                }
                GridRow {
                    Text("Base URL")
                    TextField("https://api.example.com/v1", text: $address).textContentType(.URL)
                }
                GridRow {
                    Text("API format")
                    Picker("API format", selection: $api) {
                        ForEach(ProviderAPI.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.labelsHidden()
                }
            }
            GridRow {
                Text("API key")
                SecureField(canReuse ? "Saved in Keychain · type to replace" : "Enter API key", text: $key)
            }
            if config.isCustom {
                GridRow {
                    Color.clear.frame(width: 1, height: 1)
                    Text(url == nil && !address.isEmpty ? "Use HTTPS or local HTTP. Omit keys, queries and endpoint names." : "\(url?.path ?? "/v1")/models   ·   \(url?.path ?? "/v1")/\(api.endpoint)")
                        .lineLimit(1).truncationMode(.middle).font(.caption).foregroundStyle(.secondary)
                }
            }
        }.textFieldStyle(.roundedBorder).padding(14).cardSurface()
    }

    private var modelList: some View {
        let filtered = models.filter { $0.matches(search) }
        return ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(filtered) { model in
                    let selected = selection == model.id
                    Button { selection = selected ? nil : model.id } label: {
                        HStack {
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected ? Color.accentColor : Color.secondary.opacity(0.45))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.name).fontWeight(.medium)
                                if model.name != model.id { Text(model.id).font(.caption).foregroundStyle(.secondary) }
                            }.lineLimit(1).truncationMode(.middle)
                            Spacer()
                            if let input = model.inputPricePer1MTokens, let output = model.outputPricePer1MTokens {
                                Text(String(format: "$%.2f in · $%.2f out / 1M", input, output)).font(.caption).foregroundStyle(.secondary)
                            }
                        }.padding(.horizontal, 9).padding(.vertical, 7)
                            .background(Color.accentColor.opacity(selected ? 0.1 : 0), in: .rect(cornerRadius: 8)).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(model.id)
                }
                if filtered.isEmpty {
                    Text(models.isEmpty ? "Fetch models or add a model ID to get started." : "No matching models.")
                        .foregroundStyle(.secondary).padding(.vertical, 16)
                }
            }.padding(6)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).cardSurface().disabled(busy)
    }

    private func resetEndpoint() {
        error = nil
        fetched = false
        selection = nil
        models = url == config.baseURL && api == config.api ? config.availableModels.filter { $0.capability == .textGeneration } : []
    }

    private func draft(_ url: URL) -> ProviderConfiguration {
        let others = config.availableModels.filter { $0.capability != .textGeneration }
        return ProviderConfiguration(id: config.id, name: cleanName, baseURL: url, api: api, availableModels: models + others)
    }

    private func fetch() {
        guard let url else { return }
        error = nil
        fetched = false
        fetchTask = Task {
            defer { fetchTask = nil }
            do {
                let result = try await viewModel.fetchModels(for: draft(url), key: cleanKey)
                try Task.checkCancellation()
                models = result
                if !models.contains(where: { $0.id == selection }) { selection = nil }
                search = ""
                fetched = true
            } catch { self.error = error.localizedDescription }
        }
    }

    private func save() {
        guard let url else { return }
        do {
            try viewModel.saveProvider(draft(url), key: cleanKey)
            if let selection { viewModel.selectCloudProvider(for: .textGeneration, providerId: config.id, modelId: selection) }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
