import SwiftUI

enum SidebarItem: String, CaseIterable, Identifiable {
    case meetings = "Meetings"
    case documents = "Documents"
    case chat = "Chat"
    case models = "Models"
    case settings = "Settings"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .meetings:
            return "calendar"
        case .documents:
            return "doc.text"
        case .chat:
            return "bubble.left.and.bubble.right"
        case .models:
            return "cpu"
        case .settings:
            return "gearshape"
        }
    }
}

@MainActor
struct SidebarView: View {
    @Binding var selectedItem: SidebarItem?
    @State private var hovered: SidebarItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            XenaBrand()
            section("Workspace", items: [.meetings, .documents, .chat]).padding(.top, 36)
            Spacer(minLength: 0)
            XenaWave()
            section("Preferences", items: [.models, .settings])
                .padding(.bottom, 22)
        }
        .xenaSidebar()
    }

    private func section(_ title: String, items: [SidebarItem]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased()).font(.caption.weight(.semibold)).tracking(1.3)
                .foregroundStyle(.secondary).padding(.leading, 14).padding(.bottom, 9)
            ForEach(items) { item in
                let active = item == selectedItem
                Button { selectedItem = item } label: {
                    HStack(spacing: 12) {
                        Image(systemName: item.icon).font(.system(size: 16, weight: .medium))
                            .foregroundStyle(active ? Color.accentColor : .secondary)
                            .frame(width: 23)
                        Text(item.rawValue).fontWeight(active ? .semibold : .regular)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).frame(height: 42)
                    .background(active ? Color.accentColor.opacity(0.12) :
                                    hovered == item ? Color.primary.opacity(0.055) : .clear,
                                in: .rect(cornerRadius: 10))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 ? item : nil }
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(.horizontal, 14)
    }
}
