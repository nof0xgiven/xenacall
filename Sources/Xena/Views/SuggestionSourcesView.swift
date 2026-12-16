import SwiftUI

struct SuggestionSourcesView: View {
    let suggestion: ChatMessageRecord
    let repository: ChatMessageRepository
    var onOpen: () -> Void = {}
    @State private var showing = false

    var body: some View {
        if let sources = suggestion.sources, let first = sources.first {
            Button {
                onOpen()
                showing = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: first.calculation == nil ? "text.book.closed" : "function")
                    Text(first.calculation == nil ? "Context" : "Calculated").fontWeight(.semibold)
                    Text(first.title).lineLimit(1).truncationMode(.middle)
                    if sources.count > 1 { Text("+\(sources.count - 1)").monospacedDigit() }
                    Image(systemName: "chevron.down").imageScale(.small)
                }.font(.caption).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Inspect the original passages used for this answer")
            .popover(isPresented: $showing, arrowEdge: .bottom) {
                SourceReader(sources: sources, answer: suggestion.content, repository: repository)
            }
        }
    }
}

private struct SourceReader: View {
    let sources: [SuggestionSource]
    let answer: String
    let repository: ChatMessageRepository
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var passage: String?
    private var source: SuggestionSource { sources[index] }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(source.calculation == nil ? "Retrieved context" : "Calculation source").font(.headline)
                Spacer()
                if sources.count > 1 {
                    Button("Previous", systemImage: "chevron.left") { index -= 1 }.disabled(index == 0)
                    Text("\(index + 1) / \(sources.count)").monospacedDigit().foregroundStyle(.secondary)
                    Button("Next", systemImage: "chevron.right") { index += 1 }.disabled(index == sources.count - 1)
                }
                Button("Close", systemImage: "xmark.circle.fill") { dismiss() }
            }.buttonStyle(.plain).labelStyle(.iconOnly)
            Text(source.title).fontWeight(.medium).textSelection(.enabled)
            if let calculation = source.calculation {
                Text(calculation).font(.callout.monospacedDigit()).textSelection(.enabled)
            } else {
                Text("Highlighted numbers also appear in the answer. Check their meaning against the passage.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            if let passage {
                excerpt(passage).id(index)
            } else {
                SwiftUI.ProgressView().controlSize(.small)
            }
        }
        .padding(18).frame(width: 414)
        .task(id: index) {
            passage = nil
            let text = try? await repository.passage(for: source)
            if !Task.isCancelled { passage = text ?? "This passage is no longer available." }
        }
    }

    private func excerpt(_ text: String) -> some View {
        let values = answer + " " + (source.calculation ?? "")
        let ranges = SuggestionSource.matchingFigures(in: text, answer: values)
        let start = ranges.first.map { text[..<$0.lowerBound].lastIndex(of: "\n").map { text.index(after: $0) } ?? text.startIndex } ?? text.startIndex
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if start != text.startIndex { Text(String(text[..<start])) }
                    Text(highlighted(String(text[start...]), values: values)).id("match")
                }
                .font(.system(.callout, design: .monospaced)).lineSpacing(3).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 220)
            .onAppear { proxy.scrollTo("match", anchor: .top) }
        }
    }

    private func highlighted(_ text: String, values: String) -> AttributedString {
        var result = AttributedString(text)
        for match in SuggestionSource.matchingFigures(in: text, answer: values) {
            if let range = Range(match, in: result) {
                result[range].backgroundColor = Color.yellow.opacity(0.35)
            }
        }
        return result
    }
}
