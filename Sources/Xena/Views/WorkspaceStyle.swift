import SwiftUI

enum Workspace {
    static let inset: CGFloat = 28
    static let radius: CGFloat = 14
    static let spectrum: [Color] = [.mint, .cyan, .indigo, .purple]
}

extension View {
    func xenaSidebar() -> some View {
        self.frame(width: 196)
            .background(.regularMaterial)
            .background(LinearGradient(colors: [.mint.opacity(0.14), .clear, .indigo.opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    func cardSurface() -> some View {
        background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: Workspace.radius))
            .overlay { RoundedRectangle(cornerRadius: Workspace.radius).strokeBorder(.quaternary) }
    }
}

struct XenaBrand: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 46, height: 46)
            Text("Xena").font(.system(size: 24, weight: .bold, design: .rounded))
        }
        .padding(.leading, 20).padding(.top, 36)
    }
}

struct XenaWave: View {
    var body: some View {
        Canvas { context, size in
            let gradient = Gradient(colors: Workspace.spectrum)
            for i in 0..<12 {
                var wave = Path()
                let phase = Double(i) / 12
                for x in stride(from: 0.0, through: size.width + 2, by: 2) {
                    let t = x / size.width
                    let y = size.height * (0.50 + 0.22 * sin(t * 5 + phase * 3) + 0.12 * cos(t * 9 - phase))
                    let point = CGPoint(x: x, y: y)
                    if x == 0 { wave.move(to: point) } else { wave.addLine(to: point) }
                }
                context.stroke(wave, with: .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)), lineWidth: 1)
            }
        }
        .opacity(0.42).frame(height: 124).accessibilityHidden(true)
    }
}

struct WorkspaceCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }.cardSurface()
    }
}

struct FeatureIcon: View {
    let icon: String
    let tint: Color

    var body: some View {
        Image(systemName: icon).font(.system(size: 16, weight: .medium)).foregroundStyle(tint)
            .frame(width: 34, height: 34)
            .background(tint.opacity(0.12), in: .rect(cornerRadius: 9))
            .accessibilityHidden(true)
    }
}

struct WorkspaceHeader<Actions: View>: View {
    let title: String
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(.largeTitle.bold()).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            actions.controlSize(.large)
        }
        .padding(.horizontal, Workspace.inset)
        .padding(.top, Workspace.inset)
        .padding(.bottom, 20)
    }
}

struct WorkspaceSearch: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text).textFieldStyle(.plain)
            if !text.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10).frame(height: 32)
        .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.quaternary) }
    }
}
