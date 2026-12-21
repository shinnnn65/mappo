import SwiftUI

extension Selection {
    var isMarkdown: Bool {
        guard case .file(let path) = self else { return false }
        return ["md", "markdown", "mdown", "mkd"].contains((path as NSString).pathExtension.lowercased())
    }
}

/// Foundation supplies the Markdown structure. Convert it on the existing read
/// queues so view updates, scrolling and appearance changes reuse the same runs.
struct MarkdownDocument {
    struct Block: Identifiable {
        let id: Int
        var text: AttributedString
        var heading = 0
        var quoted = false
        var depth = 0
        var marker: String?
        var code = false
        var rule = false
        var table: [[AttributedString]] = []
    }

    private(set) var blocks: [Block] = []

    init(_ source: String) {
        guard !source.isEmpty else { return }
        guard let parsed = try? AttributedString(markdown: source) else {
            blocks = [Block(id: 0, text: AttributedString(source))]
            return
        }
        var listItems = Set<Int>()
        var lastTable: Int?
        var lastRow: Int?
        for (intent, range) in parsed.runs[\.presentationIntent] {
            let components = intent?.components ?? []
            let content = Self.inline(parsed[range])
            var block = Block(id: blocks.count, text: content)
            var ordinal: Int?
            var column: Int?
            var tableID: Int?
            var rowID: Int?
            for component in components {
                switch component.kind {
                case .header(let level): block.heading = level
                case .blockQuote: block.quoted = true
                case .thematicBreak: block.rule = true
                case .codeBlock: block.code = true
                case .listItem(let number):
                    block.depth += 1
                    if block.depth == 1 && listItems.insert(component.identity).inserted { ordinal = number }
                case .orderedList:
                    if block.depth == 1, let ordinal { block.marker = "\(ordinal)." }
                case .unorderedList:
                    if block.depth == 1 && ordinal != nil { block.marker = "•" }
                case .table: tableID = component.identity
                case .tableHeaderRow, .tableRow: rowID = component.identity
                case .tableCell(let index): column = index
                default: break
                }
            }
            if let column, let tableID, let rowID {
                if tableID != lastTable {
                    lastTable = tableID
                    block.text = ""
                    blocks.append(block)
                }
                let index = blocks.count - 1
                if lastRow != rowID {
                    lastRow = rowID
                    blocks[index].table.append([])
                }
                let row = blocks[index].table.count - 1
                while blocks[index].table[row].count < column { blocks[index].table[row].append("") }
                blocks[index].table[row].append(content)
            } else {
                blocks.append(block)
            }
        }
        if blocks.isEmpty { blocks = [Block(id: 0, text: AttributedString(source))] }
    }

    private static func inline(_ slice: AttributedSubstring) -> AttributedString {
        var result = AttributedString()
        for run in slice.runs {
            // Rebuild only supported attributes. Images stay as alt text, with no resource loading.
            let intent = run.inlinePresentationIntent ?? []
            let value = intent.contains(.softBreak) ? "\n" : String(slice[run.range].characters)
            var span = AttributedString(value)
            span.inlinePresentationIntent = intent.intersection([.emphasized, .stronglyEmphasized])
            if intent.contains(.strikethrough) { span.strikethroughStyle = .single }
            if intent.contains(.code) {
                span.font = .system(size: 13, design: .monospaced)
                span.backgroundColor = Color.secondary.opacity(0.13)
            }
            if let link = run.link, ["https", "http"].contains(link.scheme?.lowercased() ?? "") {
                span.link = link
            }
            result.append(span)
        }
        return result
    }
}

struct MarkdownBlock: View {
    let block: MarkdownDocument.Block
    var fontSize: CGFloat = 14

    var body: some View {
        Group {
            if block.depth > 0 {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(block.marker ?? "").monospacedDigit().foregroundStyle(.secondary)
                        .frame(minWidth: 18, alignment: .trailing)
                    content
                }
            } else {
                content
            }
        }
        .padding(.leading, CGFloat(max(0, block.depth - 1)) * 16 + (block.quoted ? 14 : 0))
        .overlay(alignment: .leading) {
            if block.quoted { Capsule().fill(.secondary.opacity(0.45)).frame(width: 3) }
        }
        .padding(.top, block.heading > 0 && block.id > 0 ? 8 : 0)
    }

    @ViewBuilder private var content: some View {
        if block.rule {
            Divider().padding(.vertical, 5)
        } else if !block.table.isEmpty {
            MarkdownTable(rows: block.table, fontSize: fontSize)
        } else if block.code {
            ScrollView(.horizontal) {
                Text(block.text).font(.system(size: max(12, fontSize - 1), design: .monospaced))
                    .fixedSize().padding(12)
            }.background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
        } else if block.heading > 0 {
            Text(block.text).font(.system(size: max(15, 27 - 3 * CGFloat(block.heading)), weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(block.text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct MarkdownTable: View {
    let rows: [[AttributedString]]
    var fontSize: CGFloat = 14

    private let horizontalPadding: CGFloat = 11
    private let verticalPadding: CGFloat = 8
    private let minColumnWidth: CGFloat = 72
    private var maxColumnWidth: CGFloat { fontSize <= 14 ? 264 : 300 }

    private var columnCount: Int {
        rows.map(\.count).max() ?? 0
    }

    private var columnWidths: [CGFloat] {
        let count = columnCount
        guard count > 0 else { return [] }
        var widths = [CGFloat](repeating: minColumnWidth, count: count)
        for (rowIndex, row) in rows.enumerated() {
            let weight: NSFont.Weight = rowIndex == 0 ? .semibold : .regular
            for col in 0..<min(count, row.count) {
                let measured = Self.measureWidth(of: row[col], fontSize: fontSize, weight: weight)
                let padded = ceil(measured) + horizontalPadding * 2 + 4
                widths[col] = min(maxColumnWidth, max(widths[col], padded))
            }
        }
        return widths
    }

    private static func measureWidth(
        of text: AttributedString,
        fontSize: CGFloat,
        weight: NSFont.Weight
    ) -> CGFloat {
        let baseFont = NSFont.systemFont(ofSize: fontSize, weight: weight)
        let boldFont = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let monoFont = NSFont.monospacedSystemFont(ofSize: max(12, fontSize - 1), weight: weight)
        let result = NSMutableAttributedString()
        for run in text.runs {
            let chunk = String(text[run.range].characters)
            guard !chunk.isEmpty else { continue }
            let intent = run.inlinePresentationIntent ?? []
            let font: NSFont
            if run.font != nil || intent.contains(.code) {
                font = monoFont
            } else if intent.contains(.stronglyEmphasized) {
                font = boldFont
            } else {
                font = baseFont
            }
            result.append(NSAttributedString(string: chunk, attributes: [.font: font]))
        }
        guard result.length > 0 else { return 0 }
        let full = result.string as NSString
        var maxLineWidth: CGFloat = 0
        var location = 0
        while location < full.length {
            let lineRange = full.lineRange(for: NSRange(location: location, length: 0))
            let slice = result.attributedSubstring(from: lineRange)
            let w = slice.boundingRect(
                with: NSSize(width: CGFloat.greatestFiniteMagnitude, height: 1000),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            ).width
            maxLineWidth = max(maxLineWidth, w)
            location = NSMaxRange(lineRange)
        }
        return maxLineWidth
    }

    var body: some View {
        let widths = columnWidths
        let totalWidth = widths.reduce(0, +)
        ScrollView(.horizontal, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows.indices, id: \.self) { rowIndex in
                    if rowIndex > 0 {
                        Rectangle()
                            .fill(Color.primary.opacity(0.10))
                            .frame(width: totalWidth, height: 1)
                    }
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(widths.indices, id: \.self) { col in
                            let cell = col < rows[rowIndex].count ? rows[rowIndex][col] : AttributedString()
                            Text(cell)
                                .font(.system(size: fontSize, weight: rowIndex == 0 ? .semibold : .regular))
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, horizontalPadding)
                                .padding(.vertical, verticalPadding)
                                .frame(width: widths[col], alignment: .leading)
                        }
                    }
                    .frame(width: totalWidth, alignment: .leading)
                    .background(rowIndex == 0 ? Color.secondary.opacity(0.12) : .clear)
                }
            }
            .frame(width: totalWidth, alignment: .leading)
            .overlay(alignment: .topLeading) {
                // Draw vertical separators without participating in row height or adding cumulative width drift.
                HStack(spacing: 0) {
                    ForEach(0..<max(0, widths.count - 1), id: \.self) { col in
                        Color.clear
                            .frame(width: widths[col])
                            .overlay(alignment: .trailing) {
                                Rectangle()
                                    .fill(Color.primary.opacity(0.08))
                                    .frame(width: 1)
                            }
                    }
                    Spacer(minLength: 0)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.14), lineWidth: 1))
        }
    }
}

struct MarkdownMessage: View {
    let document: MarkdownDocument
    var fontSize: CGFloat = 14

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(document.blocks) { MarkdownBlock(block: $0, fontSize: fontSize) }
        }.font(.system(size: fontSize)).lineSpacing(4)
    }
}

struct MarkdownFile: View {
    let document: MarkdownDocument

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 11) {
                ForEach(document.blocks) { MarkdownBlock(block: $0, fontSize: 15) }
            }
            .font(.system(size: 15)).lineSpacing(4).textSelection(.enabled)
            .frame(maxWidth: 860).padding(24).frame(maxWidth: .infinity)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
