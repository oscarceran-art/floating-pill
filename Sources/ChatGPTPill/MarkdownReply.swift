import AppKit
import SwiftUI

private extension NSAttributedString.Key {
    static let markdownBlock = Self("PillMarkdownBlock")
    static let markdownCodeBlock = Self("PillMarkdownCodeBlock")
}

enum ReplyMarkdown {
    private struct Block {
        var font: NSFont
        var color = NSColor(white: 0.88, alpha: 1)
        var background: NSColor?
        var prefix = ""
        var identity = 0
        var isCode = false
        let paragraph = NSMutableParagraphStyle()

        var attributes: [NSAttributedString.Key: Any] {
            var result: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: color, .paragraphStyle: paragraph,
                .markdownBlock: identity, .markdownCodeBlock: isCode
            ]
            if let background { result[.backgroundColor] = background }
            return result
        }
    }

    static func format(_ markdown: String, size: CGFloat) -> NSAttributedString {
        let base = font(size: size)
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        guard let parsed = try? AttributedString(markdown: markdown, options: options), !parsed.characters.isEmpty else {
            return NSAttributedString(string: markdown, attributes: Block(font: base).attributes)
        }

        let output = NSMutableAttributedString()
        var block = Block(font: base)
        var previousBlock: Int?
        var markedItems = Set<Int>()
        var tables: [Int: NSTextTable] = [:]

        for run in parsed.runs {
            let components = run.presentationIntent?.components ?? []
            let id = components.first?.identity ?? 0
            if previousBlock != id {
                if previousBlock != nil, !output.string.hasSuffix("\n") {
                    output.append(NSAttributedString(string: "\n", attributes: block.attributes))
                }
                block = makeBlock(components, size: size, markedItems: &markedItems, tables: &tables)
                block.identity = id
                output.append(NSAttributedString(string: block.prefix, attributes: block.attributes))
                previousBlock = id
            }
            var attributes = block.attributes
            if let style = run.inlinePresentationIntent {
                if style.contains(.code) {
                    attributes[.font] = NSFont.monospacedSystemFont(ofSize: size * 0.93, weight: .regular)
                    attributes[.backgroundColor] = NSColor.white.withAlphaComponent(0.09)
                } else {
                    var display = block.font
                    if style.contains(.stronglyEmphasized) {
                        display = NSFontManager.shared.convert(display, toHaveTrait: .boldFontMask)
                    }
                    if style.contains(.emphasized) {
                        display = NSFontManager.shared.convert(display, toHaveTrait: .italicFontMask)
                        if !display.fontDescriptor.symbolicTraits.contains(.italic) {
                            let weight: NSFont.Weight = style.contains(.stronglyEmphasized) ? .bold : .regular
                            display = NSFontManager.shared.convert(.systemFont(ofSize: display.pointSize, weight: weight),
                                                                   toHaveTrait: .italicFontMask)
                        }
                    }
                    attributes[.font] = display
                }
                if style.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            }
            if let link = run.link, let scheme = link.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) {
                attributes[.link] = link
                attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            output.append(NSAttributedString(string: String(parsed[run.range].characters), attributes: attributes))
        }

        if !block.paragraph.textBlocks.isEmpty, !output.string.hasSuffix("\n") {
            output.append(NSAttributedString(string: "\n", attributes: block.attributes))
        }
        return output
    }

    private static func makeBlock(_ components: [PresentationIntent.IntentType], size: CGFloat,
                                  markedItems: inout Set<Int>, tables: inout [Int: NSTextTable]) -> Block {
        var result = Block(font: font(size: size))
        result.paragraph.lineSpacing = size > 14 ? 1 : 2
        result.paragraph.paragraphSpacing = size * 0.5
        switch components.first?.kind {
        case .header(let level):
            result.font = font(size: size * (level == 1 ? 1.37 : level == 2 ? 1.22 : 1.10), bold: true)
            result.paragraph.paragraphSpacing = size * 0.35
        case .codeBlock:
            result.isCode = true
            result.font = .monospacedSystemFont(ofSize: size * 0.89, weight: .regular)
            result.background = NSColor.white.withAlphaComponent(0.09)
            result.paragraph.lineBreakMode = .byCharWrapping
            result.paragraph.paragraphSpacing = 0
        case .thematicBreak:
            result.color = NSColor(white: 0.56, alpha: 1)
        case .tableCell(let column):
            if let cell = tableCell(column: column, components: components, tables: &tables) {
                result.paragraph.textBlocks = [cell.block]
                result.paragraph.alignment = cell.alignment
                result.paragraph.paragraphSpacing = 0
                if cell.header { result.font = font(size: size, bold: true) }
            }
        default: break
        }

        let quoteDepth = components.filter { if case .blockQuote = $0.kind { return true }; return false }.count
        if quoteDepth > 0, result.paragraph.textBlocks.isEmpty {
            result.paragraph.firstLineHeadIndent = CGFloat(quoteDepth) * size * 0.68
            result.paragraph.headIndent = result.paragraph.firstLineHeadIndent
            result.color = NSColor(white: 0.72, alpha: 1)
            if case .paragraph = components.first?.kind { result.prefix = "│ " }
        }
        let items = components.enumerated().filter { if case .listItem = $0.element.kind { return true }; return false }
        if let item = items.first, case .listItem(let ordinal) = item.element.kind,
           let list = components.dropFirst(item.offset + 1).first {
            let indent = result.paragraph.firstLineHeadIndent + CGFloat(items.count - 1) * size * 1.2
            let marker: String
            switch list.kind {
            case .orderedList: marker = "\(ordinal)."
            default: marker = "•"
            }
            let width = max(size * 1.1, ceil((marker as NSString).size(withAttributes: [.font: result.font]).width) + size * 0.45)
            let showsMarker = markedItems.insert(item.element.identity).inserted
            result.paragraph.headIndent = indent + width
            result.paragraph.firstLineHeadIndent = showsMarker ? indent : indent + width
            result.paragraph.tabStops = [NSTextTab(textAlignment: .left, location: indent + width)]
            if showsMarker { result.prefix += marker + "\t" }
            result.paragraph.paragraphSpacing = 2
        }
        return result
    }

    private static func tableCell(column: Int, components: [PresentationIntent.IntentType], tables: inout [Int: NSTextTable])
        -> (block: NSTextTableBlock, alignment: NSTextAlignment, header: Bool)? {
        for (index, component) in components.enumerated() {
            guard case .table(let columns) = component.kind, columns.indices.contains(column), index > 0 else { continue }
            let row: Int
            switch components[index - 1].kind {
            case .tableHeaderRow: row = 0
            case .tableRow(let number): row = number
            default: return nil
            }
            let table = tables[component.identity] ?? NSTextTable()
            table.numberOfColumns = columns.count
            table.layoutAlgorithm = .fixedLayoutAlgorithm
            table.collapsesBorders = true
            tables[component.identity] = table
            let cell = NSTextTableBlock(table: table, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
            cell.setWidth(5, type: .absoluteValueType, for: .padding)
            cell.setWidth(0.5, type: .absoluteValueType, for: .border)
            cell.setBorderColor(NSColor.white.withAlphaComponent(0.18))
            if row == 0 { cell.backgroundColor = NSColor.white.withAlphaComponent(0.09) }
            let alignment: NSTextAlignment
            switch columns[column].alignment {
            case .center: alignment = .center
            case .right: alignment = .right
            default: alignment = .left
            }
            return (cell, alignment, row == 0)
        }
        return nil
    }

    private static func font(size: CGFloat, bold: Bool = false) -> NSFont {
        NSFont(name: bold ? "Inter-Bold" : "Inter-Regular", size: size)
            ?? .systemFont(ofSize: size, weight: bold ? .bold : .regular)
    }

    static func height(of text: NSAttributedString, at width: CGFloat) -> CGFloat {
        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        let container = NSTextContainer(containerSize: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        return ceil(layout.usedRect(for: container).maxY)
    }
}

struct MarkdownReplyView: View {
    let text: NSAttributedString
    let width: CGFloat

    private enum Content {
        case paragraph(NSAttributedString)
        case table([[NSAttributedString?]], columns: Int)
    }

    private var blocks: [Content] {
        var content: [Content] = []
        var currentTable: NSTextTable?
        var rows: [[NSAttributedString?]] = []
        func finishTable() {
            guard let table = currentTable else { return }
            content.append(.table(rows, columns: table.numberOfColumns))
            currentTable = nil
            rows = []
        }

        text.enumerateAttribute(.markdownBlock, in: NSRange(location: 0, length: text.length)) { _, range, _ in
            var range = range
            let source = text.string as NSString
            if range.length > 0 && source.character(at: NSMaxRange(range) - 1) == 10 { range.length -= 1 }
            let fragment = text.attributedSubstring(from: range)
            let style = text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
            if let cell = style?.textBlocks.first as? NSTextTableBlock {
                if currentTable !== cell.table {
                    finishTable()
                    currentTable = cell.table
                }
                let columns = cell.table.numberOfColumns
                guard cell.startingColumn < columns else { return }
                while rows.count <= cell.startingRow { rows.append(Array(repeating: nil, count: columns)) }
                rows[cell.startingRow][cell.startingColumn] = fragment
            } else {
                finishTable()
                content.append(.paragraph(fragment))
            }
        }
        finishTable()
        return content
    }

    var body: some View {
        let items = blocks
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items.indices, id: \.self) { index in
                switch items[index] {
                case .paragraph(let text):
                    paragraph(text, last: index == items.count - 1)
                case .table(let rows, let columns):
                    table(rows, columns: columns).padding(.bottom, index == items.count - 1 ? 0 : 6)
                }
            }
        }
        .frame(width: width, alignment: .leading)
        .textSelection(.enabled)
    }

    private func paragraph(_ text: NSAttributedString, last: Bool) -> some View {
        let attributes = text.length > 0 ? text.attributes(at: 0, effectiveRange: nil) : [:]
        let style = attributes[.paragraphStyle] as? NSParagraphStyle
        let indent = style?.firstLineHeadIndent ?? 0
        let code = attributes[.markdownCodeBlock] as? Bool ?? false
        let marker = (text.string as NSString).range(of: "\t")
        let hasMarker = !code && style?.tabStops.count == 1 && marker.location != NSNotFound
        let alignment: Alignment = style?.alignment == .right ? .trailing : style?.alignment == .center ? .center : .leading
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            if hasMarker {
                richText(text.attributedSubstring(from: NSRange(location: 0, length: marker.location)))
                    .fixedSize()
                    .frame(width: max(0, (style?.headIndent ?? 0) - indent), alignment: .leading)
            }
            let content = hasMarker
                ? text.attributedSubstring(from: NSRange(location: NSMaxRange(marker), length: text.length - NSMaxRange(marker)))
                : text
            richText(content, blockCode: code)
                .lineSpacing(style?.lineSpacing ?? 0)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: alignment)
        }
        .padding(.leading, indent + (code ? 6 : 0))
        .padding(.trailing, code ? 6 : 0)
        .padding(.vertical, code ? 3 : 0)
        .background {
            if code { RoundedRectangle(cornerRadius: 5).fill(.white.opacity(0.08)) }
        }
        .padding(.bottom, last ? 0 : style?.paragraphSpacing ?? 0)
    }

    private func table(_ rows: [[NSAttributedString?]], columns: Int) -> some View {
        let cellWidth = width / CGFloat(max(1, columns))
        return Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(rows.indices, id: \.self) { row in
                GridRow {
                    ForEach(0..<columns, id: \.self) { column in
                        let cell = rows[row][column] ?? NSAttributedString(string: "")
                        let style = cell.length > 0
                            ? cell.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
                            : nil
                        let alignment: Alignment = style?.alignment == .right ? .trailing : style?.alignment == .center ? .center : .leading
                        richText(cell)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(width: max(1, cellWidth - 10), alignment: alignment)
                            .padding(5)
                            .background(.white.opacity(row == 0 ? 0.09 : 0.025))
                            .overlay(Rectangle().strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
                    }
                }
            }
        }
    }

    private func richText(_ source: NSAttributedString, blockCode: Bool = false) -> Text {
        var text = AttributedString()
        source.enumerateAttributes(in: NSRange(location: 0, length: source.length)) { attributes, range, _ in
            var part = AttributedString((source.string as NSString).substring(with: range))
            if let font = attributes[.font] as? NSFont { part.font = Font(font) }
            if let color = attributes[.foregroundColor] as? NSColor { part.foregroundColor = Color(nsColor: color) }
            if let background = attributes[.backgroundColor] as? NSColor, !blockCode {
                part.backgroundColor = Color(nsColor: background)
            }
            if attributes[.strikethroughStyle] != nil { part.strikethroughStyle = .single }
            if let url = attributes[.link] as? URL {
                part.link = url
                part.foregroundColor = Color(red: 0.54, green: 0.76, blue: 1)
                part.underlineStyle = .single
            }
            text.append(part)
        }
        return Text(text)
    }
}
