import AppKit
import SwiftUI

enum Block {
    case heading(Int, String)
    case paragraph(String)
    case list([(level: Int, marker: String, text: String)])
    case quote(String)
    case code(String, String)
    case diagram(LessonDiagram)
    case table([[String]])
    case rule
}

struct DiagramStep: Decodable, Identifiable {
    let title: String
    let detail: String
    var id: String { title }
}

struct DiagramScenario: Decodable {
    let label: String
    let steps: [DiagramStep]
    let result: String

    var isValid: Bool {
        (2...5).contains(steps.count) &&
            (1...48).contains(label.count) &&
            (1...240).contains(result.count) &&
            steps.allSatisfy { (1...60).contains($0.title.count) && (1...240).contains($0.detail.count) }
    }
}

struct LessonDiagram: Decodable {
    let title: String
    let normal: DiagramScenario
    let whatIf: DiagramScenario

    static func parse(_ json: String) -> LessonDiagram? {
        guard json.utf8.count <= 12_000,
              let diagram = try? JSONDecoder().decode(LessonDiagram.self, from: Data(json.utf8)),
              (1...80).contains(diagram.title.count),
              diagram.normal.isValid, diagram.whatIf.isValid else { return nil }
        return diagram
    }
}

enum Markdown {
    @MainActor private static var cache: [String: [Block]] = [:]

    @MainActor static func blocks(_ text: String) -> [Block] {
        if let hit = cache[text] { return hit }
        let parsed = parse(text)
        if cache.count > 400 { cache.removeAll() }
        cache[text] = parsed
        return parsed
    }

    static func parse(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var para: [String] = [], quote: [String] = [], table: [String] = []
        var list: [(level: Int, marker: String, text: String)] = []
        var code: [String]?
        var language = ""
        func flush() {
            if !para.isEmpty { blocks.append(.paragraph(para.joined(separator: "\n"))); para = [] }
            if !quote.isEmpty { blocks.append(.quote(quote.joined(separator: "\n"))); quote = [] }
            if !list.isEmpty { blocks.append(.list(list)); list = [] }
            if !table.isEmpty { blocks.append(.table(cells(table))); table = [] }
        }
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if code != nil {
                if line.hasPrefix("```") {
                    let contents = code!.joined(separator: "\n")
                    if language == "twin-diagram", let diagram = LessonDiagram.parse(contents) {
                        blocks.append(.diagram(diagram))
                    } else {
                        blocks.append(.code(language, contents))
                    }
                    code = nil
                }
                else { code!.append(raw) }
                continue
            }
            if line.hasPrefix("```") { flush(); code = []; language = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces); continue }
            if line.isEmpty { flush(); continue }
            let hashes = line.prefix { $0 == "#" }.count
            if (1...6).contains(hashes), line.dropFirst(hashes).first == " " {
                flush(); blocks.append(.heading(hashes, String(line.dropFirst(hashes + 1)))); continue
            }
            if line.count >= 3, Set(line.replacingOccurrences(of: " ", with: "")).count == 1, "-*_".contains(line.first!) {
                flush(); blocks.append(.rule); continue
            }
            if line.hasPrefix(">") {
                if quote.isEmpty { flush() }
                quote.append(String(line.dropFirst()).trimmingCharacters(in: .whitespaces)); continue
            }
            if line.hasPrefix("|") {
                if table.isEmpty { flush() }
                table.append(line); continue
            }
            if let item = listItem(raw) {
                if list.isEmpty { flush() }
                list.append(item); continue
            }
            if !list.isEmpty, raw.hasPrefix("  ") {
                list[list.count - 1].text += " " + line; continue
            }
            if !list.isEmpty || !quote.isEmpty || !table.isEmpty { flush() }
            para.append(line)
        }
        if let code { blocks.append(.code(language, code.joined(separator: "\n"))) }
        flush()
        return blocks
    }

    private static func listItem(_ raw: String) -> (level: Int, marker: String, text: String)? {
        let indent = raw.prefix { $0 == " " }.count
        let rest = raw.dropFirst(indent)
        if let first = rest.first, "-*+".contains(first), rest.dropFirst().first == " " {
            return (indent / 2, "•", String(rest.dropFirst(2)))
        }
        let digits = rest.prefix { $0.isNumber }
        if !digits.isEmpty, digits.count < 4 {
            let after = rest.dropFirst(digits.count)
            if let dot = after.first, ".)".contains(dot), after.dropFirst().first == " " {
                return (indent / 2, digits + ".", String(after.dropFirst(2)))
            }
        }
        return nil
    }

    private static func cells(_ rows: [String]) -> [[String]] {
        rows.compactMap { row in
            var body = row.trimmingCharacters(in: .whitespaces)
            if body.hasPrefix("|") { body.removeFirst() }
            if body.hasSuffix("|") { body.removeLast() }
            let parts = body.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            let separator = parts.allSatisfy { !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } }
            return separator ? nil : parts
        }
    }

    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}

struct MarkdownView: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(Markdown.blocks(text).enumerated()), id: \.offset) { _, block in
                render(block)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func render(_ block: Block) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(Markdown.inline(text))
                .font(level == 1 ? .title3.bold() : level == 2 ? .headline : .subheadline.bold())
                .padding(.top, 2)
        case .paragraph(let text):
            Text(Markdown.inline(text)).fixedSize(horizontal: false, vertical: true).lineSpacing(2)
        case .list(let items):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(item.marker).foregroundStyle(.secondary).monospacedDigit()
                            .frame(minWidth: item.marker == "•" ? 8 : 18, alignment: .trailing)
                        Text(Markdown.inline(item.text)).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, CGFloat(item.level) * 16)
                }
            }
        case .quote(let text):
            Text(Markdown.inline(text)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 11)
                .overlay(alignment: .leading) { Capsule().fill(.quaternary).frame(width: 3) }
        case .code(let language, let code):
            CodeBlock(language: language, code: code)
        case .diagram(let diagram):
            DiagramView(diagram: diagram)
        case .table(let rows):
            TableBlock(rows: rows)
        case .rule:
            Divider()
        }
    }
}

struct DiagramView: View {
    let diagram: LessonDiagram
    @State private var showingWhatIf = false
    @State private var selectedStep = 0

    private var scenario: DiagramScenario { showingWhatIf ? diagram.whatIf : diagram.normal }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "point.3.connected.trianglepath.dotted").foregroundStyle(.teal)
                Text(diagram.title).font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
            }
            Picker("Flow scenario", selection: $showingWhatIf) {
                Text(diagram.normal.label).tag(false)
                Text(diagram.whatIf.label).tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .onChange(of: showingWhatIf) { _, _ in selectedStep = 0 }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .center, spacing: 7) {
                    ForEach(Array(scenario.steps.enumerated()), id: \.offset) { index, step in
                        DiagramStepButton(step: step, index: index, selectedStep: $selectedStep)
                        if index < scenario.steps.count - 1 {
                            Image(systemName: "arrow.right")
                                .font(.caption2.weight(.bold)).foregroundStyle(.teal.opacity(0.7))
                                .accessibilityHidden(true)
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            Text(scenario.steps[min(selectedStep, scenario.steps.count - 1)].detail)
                .font(.callout).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.04)))

            Label(scenario.result, systemImage: showingWhatIf ? "arrow.uturn.backward.circle" : "checkmark.circle")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.teal.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.teal.opacity(0.16)))
    }

}

private struct DiagramStepButton: View {
    let step: DiagramStep
    let index: Int
    @Binding var selectedStep: Int

    private var selected: Bool { selectedStep == index }
    private var fill: Color { Color.teal.opacity(selected ? 0.13 : 0.055) }
    private var border: Color { Color.teal.opacity(selected ? 0.48 : 0.16) }

    var body: some View {
        Button { selectedStep = index } label: {
            VStack(alignment: .leading, spacing: 7) {
                Text("STEP \(index + 1)").font(.caption2.bold()).foregroundStyle(.teal)
                Text(step.title).font(.caption.weight(.semibold))
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(9)
            .frame(width: 132, alignment: .topLeading)
            .frame(minHeight: 76, alignment: .topLeading)
            .background(fill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(border) }
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Step \(index + 1): \(step.title)")
        .accessibilityHint(step.detail)
    }
}

struct CodeBlock: View {
    let language: String
    let code: String
    @State private var copied = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "code" : language).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    withAnimation { copied = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { withAnimation { copied = false } }
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc").font(.caption)
                }
                .buttonStyle(.borderless).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            Divider().opacity(0.6)
            ScrollView(.horizontal, showsIndicators: false) {
                highlighted.font(.system(size: 12, design: .monospaced)).lineSpacing(2)
                    .padding(10).fixedSize(horizontal: true, vertical: true)
            }
        }
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.08)))
    }

    private var highlighted: Text {
        guard language == "diff" || language == "patch" else { return Text(code) }
        var styled = AttributedString()
        for (index, line) in code.components(separatedBy: "\n").enumerated() {
            var part = AttributedString(index == 0 ? line : "\n" + line)
            part.foregroundColor = line.hasPrefix("+") ? .green : line.hasPrefix("-") ? .red : line.hasPrefix("@@") ? .purple : .primary
            styled += part
        }
        return Text(styled)
    }
}

struct TableBlock: View {
    let rows: [[String]]
    var body: some View {
        let width = rows.map(\.count).max() ?? 0
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 7) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    GridRow {
                        ForEach(0..<width, id: \.self) { column in
                            Text(Markdown.inline(column < row.count ? row[column] : ""))
                                .fontWeight(index == 0 ? .semibold : .regular)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: 260, alignment: .leading)
                        }
                    }
                    if index == 0 { Divider().gridCellUnsizedAxes(.horizontal) }
                }
            }
            .padding(10)
        }
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.08)))
    }
}
