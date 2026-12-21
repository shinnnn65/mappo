import AppKit
import SwiftUI

@MainActor
private func scrollView(_ table: NSTableView, rowHeight: CGFloat) -> NSScrollView {
    let scroll = NSScrollView()
    scroll.hasVerticalScroller = true
    scroll.hasHorizontalScroller = true
    scroll.autohidesScrollers = true
    table.headerView = nil
    table.rowHeight = rowHeight
    table.intercellSpacing = .zero
    table.usesAutomaticRowHeights = false
    table.backgroundColor = .clear
    scroll.drawsBackground = false
    scroll.documentView = table
    return scroll
}

struct FileOutline: NSViewRepresentable {
    let roots: [String]
    let version: Int
    let changedRoots: Set<String>
    let selectedPath: String?
    let onSelect: (String) -> Void

    final class Node: NSObject {
        let file: FileEntry
        var children: [Node]?
        var request: Operation?
        var loading = false
        var message: String?

        init(_ file: FileEntry) { self.file = file }
    }

    @MainActor
    final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
        private let reads = ReadQueue(2)
        private var nodes: [Node] = []
        private var expanded = Set<String>()
        private var paths: [String] = []
        private var version = -1
        private var target: String?
        private var restoring = false
        let select: (String) -> Void

        init(select: @escaping (String) -> Void) { self.select = select }

        func update(_ view: NSOutlineView, roots: [String], version: Int, changed: Set<String>, selected: String?) {
            if target != selected {
                target = selected
                restore(view, nodes)
            }
            guard self.version != version || roots != paths else { return }
            if roots == paths && version == self.version + 1 {
                self.version = version
                for node in nodes where changed.contains(node.file.path) {
                    node.children = nil
                    node.message = nil
                    node.loading = false
                    node.request?.cancel()
                    view.reloadItem(node, reloadChildren: true)
                    if view.isItemExpanded(node) { _ = outlineView(view, numberOfChildrenOfItem: node) }
                }
                return
            }
            reads.cancel()
            expanded = roots.count == 1 ? Set(roots) : []
            paths = roots
            self.version = version
            nodes = roots.map { Node(FileEntry(path: $0, directory: true)) }
            view.reloadData()
            restore(view, nodes)
        }

        private func restore(_ view: NSOutlineView, _ entries: [Node]) {
            for node in entries {
                if node.file.path == target {
                    let index = view.row(forItem: node)
                    if index >= 0 {
                        restoring = true
                        view.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
                        restoring = false
                        view.scrollRowToVisible(index)
                    }
                } else if target?.hasPrefix(node.file.path + "/") == true || expanded.contains(node.file.path) {
                    view.expandItem(node)
                    if let children = node.children { restore(view, children) }
                }
            }
        }

        func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
            guard let node = item as? Node else { return nodes.count }
            if node.children == nil && !node.loading {
                let entry = node.file
                node.loading = true
                node.request = reads.submit({ try entry.children($0) }) { [weak self, weak outlineView, weak node] result in
                    guard let self, let view = outlineView, let node else { return }
                    node.loading = false
                    switch result {
                    case .success(let files):
                        node.children = files.map(Node.init)
                        node.message = files.isEmpty ? "空" : nil
                    case .failure:
                        node.children = []
                        node.message = "不可用"
                    }
                    view.reloadItem(node, reloadChildren: true)
                    self.restore(view, node.children ?? [])
                }
            }
            return node.children?.count ?? 0
        }

        func outlineView(_ view: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
            if let node = item as? Node { return node.children![index] }
            return nodes[index]
        }

        func outlineView(_ view: NSOutlineView, isItemExpandable item: Any) -> Bool {
            (item as? Node)?.file.directory == true
        }

        func outlineViewItemDidExpand(_ notification: Notification) {
            if let node = notification.userInfo?["NSObject"] as? Node {
                expanded.insert(node.file.path)
            }
        }

        func outlineViewItemDidCollapse(_ notification: Notification) {
            if let node = notification.userInfo?["NSObject"] as? Node {
                expanded.remove(node.file.path)
            }
        }

        func outlineViewSelectionDidChange(_ notification: Notification) {
            guard !restoring, let view = notification.object as? NSOutlineView, view.selectedRow >= 0,
                  let node = view.item(atRow: view.selectedRow) as? Node, !node.file.directory else { return }
            if target != node.file.path { select(node.file.path) }
        }

        func outlineView(_ view: NSOutlineView, viewFor column: NSTableColumn?, item: Any) -> NSView? {
            guard let node = item as? Node else { return nil }
            let id = NSUserInterfaceItemIdentifier("entry")
            let cell = view.makeView(withIdentifier: id, owner: nil) as? NSTableCellView ?? NSTableCellView()
            if cell.identifier == nil {
                cell.identifier = id
                let icon = NSImageView()
                let title = NSTextField(labelWithString: "")
                title.lineBreakMode = .byTruncatingMiddle
                title.font = .systemFont(ofSize: 13)
                for part in [icon, title] as [NSView] {
                    part.translatesAutoresizingMaskIntoConstraints = false
                    cell.addSubview(part)
                }
                cell.imageView = icon
                cell.textField = title
                NSLayoutConstraint.activate([
                    icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 3),
                    icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                    icon.widthAnchor.constraint(equalToConstant: 16),
                    title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
                    title.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
                    title.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
                ])
            }
            let file = node.file
            cell.toolTip = file.path
            cell.textField?.stringValue = file.name + (node.message.map { " · " + $0 } ?? "")
            cell.imageView?.image = NSImage(systemSymbolName: file.directory ? "folder.fill" : "doc",
                                             accessibilityDescription: nil)
            cell.imageView?.contentTintColor = file.directory ? .systemBlue : .secondaryLabelColor
            return cell
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(select: onSelect) }

    func makeNSView(context: Context) -> NSScrollView {
        let view = NSOutlineView()
        view.style = .sourceList
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("file"))
        view.addTableColumn(column)
        view.outlineTableColumn = column
        view.delegate = context.coordinator
        view.dataSource = context.coordinator
        view.indentationPerLevel = 13
        return scrollView(view, rowHeight: 27)
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        if let view = scroll.documentView as? NSOutlineView {
            context.coordinator.update(view, roots: roots, version: version, changed: changedRoots, selected: selectedPath)
        }
    }
}

struct CodeTable: NSViewRepresentable {
    let document: Preview
    let version: Int
    let key: Selection
    let positions: ScrollPositions

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var version = -1
        var lines: [String] = []
        var rows: [PatchRow] = []
        var diff = false
        var key: Selection?
        weak var positions: ScrollPositions?

        private static let tokens = try? NSRegularExpression(
            pattern: #"//.*|"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|\b(?:import|from|return|func|function|export|struct|var|const|let|if|else|class|async|await|def|true|false|nil|null|self|private|public|try|case|switch|guard)\b|\b\d+\b|\b\w+(?=\()"#
        )

        private func highlight(_ text: String) -> NSAttributedString {
            let result = NSMutableAttributedString(string: text, attributes: [
                .foregroundColor: NSColor.labelColor,
                .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
            ])
            let source = text as NSString
            Self.tokens?.enumerateMatches(in: text, range: NSRange(location: 0, length: source.length)) { hit, _, _ in
                guard let range = hit?.range else { return }
                let token = source.substring(with: range)
                let color: NSColor
                if token.hasPrefix("//") { color = .secondaryLabelColor }
                else if token.hasPrefix("\"") || token.hasPrefix("'") { color = .systemRed }
                else if NSMaxRange(range) < source.length && source.character(at: NSMaxRange(range)) == 40 {
                    color = .systemBlue
                } else { color = .systemPurple }
                result.addAttribute(.foregroundColor, value: color, range: range)
            }
            return result
        }

        func remember(_ scroll: NSScrollView) {
            guard let key, let positions else { return }
            if positions.offsets.count >= 150 { positions.offsets.removeAll() }
            positions.offsets[key] = scroll.contentView.bounds.origin
        }

        func numberOfRows(in tableView: NSTableView) -> Int { lines.count }

        func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
            guard let column else { return nil }
            let id = column.identifier
            let cell = tableView.makeView(withIdentifier: id, owner: nil) as? NSTextField
                ?? NSTextField(labelWithString: "")
            cell.identifier = id
            cell.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            cell.lineBreakMode = .byClipping
            let text = lines[row]
            let info = rows[row]
            let background: NSColor?
            let foreground: NSColor
            switch info.kind {
            case .addition: (background, foreground) = (Palette.plus, Palette.green)
            case .deletion: (background, foreground) = (Palette.minus, Palette.red)
            case .header: (background, foreground) = (Palette.hunk, .secondaryLabelColor)
            case .context: (background, foreground) = (nil, .secondaryLabelColor)
            }
            cell.drawsBackground = background != nil
            cell.backgroundColor = background ?? .clear
            cell.textColor = foreground
            switch id.rawValue {
            case "text":
                let hasPrefix = info.kind == .addition || info.kind == .deletion || (diff && info.kind == .context)
                if info.kind == .header {
                    cell.stringValue = "  " + text
                } else {
                    cell.attributedStringValue = highlight("  " + (hasPrefix ? String(text.dropFirst()) : text))
                }
            case "sign":
                cell.stringValue = info.kind == .addition ? "+" : info.kind == .deletion ? "−" : ""
                cell.alignment = .center
            default:
                let number = id.rawValue == "old" ? info.before : info.after
                cell.stringValue = number.map { "\($0)  " } ?? ""
                cell.alignment = .right
            }
            return cell
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let table = NSTableView()
        table.style = .plain
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.allowsColumnReordering = false
        table.allowsMultipleSelection = true
        for key in ["old", "new", "sign", "text"] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(key))
            column.width = key == "text" ? 900 : key == "sign" ? 26 : 52
            table.addTableColumn(column)
        }
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        return scrollView(table, rowHeight: 25)
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let owner = context.coordinator
        guard let table = scroll.documentView as? NSTableView, owner.version != version else { return }
        owner.remember(scroll)
        owner.positions = positions
        owner.key = key
        owner.version = version
        owner.lines = document.lines
        owner.rows = document.rows
        owner.diff = document.diff
        table.tableColumns[2].isHidden = !document.diff
        table.tableColumns[0].isHidden = !document.diff
        let maxBytes = document.lines.map { $0.utf8.count }.max() ?? 0
        table.tableColumns[3].width = max(900, CGFloat(maxBytes + 6) * 8)
        table.reloadData()
        table.scroll(positions.offsets[key] ?? .zero)
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        coordinator.remember(scroll)
    }
}
