import SwiftUI

struct MeetingContextPicker: View {
    @Binding var selection: MeetingContextSelection
    let folders: [String]
    var island = false
    var prepare: (() -> Void)?

    private var accent: Color { island ? .mint : .indigo }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                ForEach(MeetingScope.allCases, id: \.self) { scope in
                    let active = selection.scope == scope
                    Button { selection.scope = scope } label: {
                        HStack(spacing: 7) {
                            Image(systemName: scope.icon)
                            Text(scope.rawValue).fontWeight(.medium)
                            Spacer(minLength: 0)
                            if active { Image(systemName: "checkmark.circle.fill") }
                        }
                        .foregroundStyle(active ? accent : .primary)
                        .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 36)
                        .background(active ? accent.opacity(0.13) : Color.primary.opacity(0.055), in: .rect(cornerRadius: 10))
                        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(active ? accent.opacity(0.45) : .clear) }
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            if selection.scope == .all {
                Text("Search all indexed meetings and documents.")
                    .font(.callout).foregroundStyle(.secondary).frame(height: 26)
            } else if island && folders.isEmpty {
                Button("Create a folder in Xena…") { prepare?() }.buttonStyle(.link).frame(height: 26)
            } else if !island && (selection.creating || folders.isEmpty) {
                HStack {
                    TextField("New folder name", text: $selection.name).textFieldStyle(.roundedBorder)
                    if !folders.isEmpty {
                        Button("Choose existing") { selection.creating = false; selection.name = "" }.buttonStyle(.link)
                    }
                }
            } else {
                HStack(spacing: 12) {
                    Picker("Context folder", selection: $selection.name) {
                        Text("Choose a folder…").tag("")
                        ForEach(folders, id: \.self) { Text($0).tag($0) }
                    }.pickerStyle(.menu).lineLimit(1)
                    Spacer(minLength: 0)
                    Button("New folder", systemImage: "plus") {
                        if let prepare { prepare() }
                        else { selection.creating = true; selection.name = "" }
                    }.buttonStyle(.link)
                }.frame(height: 26)
            }
        }
    }
}
