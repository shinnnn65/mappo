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
        let select: (String) -> Void

        init(select: @escaping (String) -> Void) { self.select = select }

        func update(_ view: NSOutlineView, roots: [String], version: Int, changed: Set<String>) {
            guard self.version != version || roots != paths else { return }
            if roots == paths && version == self.version + 1 {
                self.version = version
                for node in nodes where changed.contains(node.file.path) {
                    node.children = nil
                    node.message = nil
                    node.loading = false
                    node.request?.cancel()
                    view.reloadItem(node, reloadChildren: true)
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
            for node in entries where expanded.contains(node.file.path) {
                view.expandItem(node)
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
            guard let view = notification.object as? NSOutlineView,
                  let node = view.item(atRow: view.selectedRow) as? Node, !node.file.directory else { return }
            select(node.file.path)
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
            context.coordinator.update(view, roots: roots, version: version, changed: changedRoots)
        }
    }
}

struct CodeTable: NSViewRepresentable {
    let document: Preview
    let version: Int

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var version = -1
        var lines: [String] = []
        var diff = false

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
            if id.rawValue == "number" {
                cell.stringValue = "\(row + 1)  "
                cell.alignment = .right
                cell.textColor = .tertiaryLabelColor
            } else {
                cell.stringValue = text
                cell.textColor = .labelColor
                cell.drawsBackground = false
                if diff {
                    let color: NSColor?
                    switch text.first {
                    case "+": color = .systemGreen
                    case "-": color = .systemRed
                    case "@": color = .systemBlue
                    default: color = nil
                    }
                    if let color {
                        cell.drawsBackground = true
                        cell.backgroundColor = color.withAlphaComponent(0.12)
                    }
                }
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
        for key in ["number", "text"] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(key))
            column.width = key == "number" ? 58 : 900
            table.addTableColumn(column)
        }
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        return scrollView(table, rowHeight: 20)
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let owner = context.coordinator
        guard let table = scroll.documentView as? NSTableView, owner.version != version else { return }
        owner.version = version
        owner.lines = document.lines
        owner.diff = document.diff
        let maxBytes = document.lines.map { $0.utf8.count }.max() ?? 0
        table.tableColumns[1].width = max(840, CGFloat(maxBytes) * 8)
        table.reloadData()
        table.scroll(.zero)
    }
}
