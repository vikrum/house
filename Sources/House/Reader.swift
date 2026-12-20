import AppKit
import UniformTypeIdentifiers

private let welcome = """
# Welcome to House

A quiet place to read Markdown on your Mac.

**Drop a file here** or press **⌘O** to open one. You can select and copy anything you read. House never writes to your document.

## Find your way

Use the **Contents** menu in the toolbar to jump between headings. Try [jumping to the shortcuts](#keyboard-shortcuts) below.

Press **⌘F** to search within the page. Use **⌘G** to move to the next match.

## Keyboard shortcuts

- **⌘ +** and **⌘ −** adjust the type size.
- **⌘0** restores the original size.
- **⌘R** reloads the file from disk.

## Open from Terminal

Once House is in Applications, you can open a file from any project directory.

```sh
open -a House README.md
```
"""

private class Paper: NSTextView {
    var onDrop: ((URL) -> Void)?

    private func file(_ sender: NSDraggingInfo) -> URL? {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                        options: [.urlReadingFileURLsOnly: true])
        return urls?.first as? URL
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        file(sender) == nil ? [] : .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { file(sender) != nil }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let url = file(sender) else { return false }
        onDrop?(url)
        return true
    }
}

@MainActor
final class Reader: NSObject, NSApplicationDelegate, NSTextViewDelegate, NSToolbarDelegate, NSWindowDelegate {
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 740),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
    private let paper = Paper(frame: .zero)
    private var current: URL?
    private var sections: [Section] = []
    private var size: CGFloat = 17
    private var loading: Task<Void, Never>?
    private let contents = NSMenuToolbarItem(itemIdentifier: .init("Contents"))

    func applicationWillFinishLaunching(_ notification: Notification) {
        installMenus()
        window.title = "House"
        window.minSize = NSSize(width: 420, height: 320)
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("House")
        let toolbar = NSToolbar(identifier: "Reader")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unified

        let scroll = NSScrollView(frame: window.contentView!.bounds)
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        paper.isEditable = false
        paper.isSelectable = true
        paper.isVerticallyResizable = true
        paper.isHorizontallyResizable = false
        paper.autoresizingMask = [.width]
        paper.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        paper.minSize = NSSize(width: 0, height: 0)
        paper.textContainer?.containerSize = NSSize(width: scroll.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        paper.textContainer?.widthTracksTextView = true
        paper.layoutManager?.allowsNonContiguousLayout = true
        paper.setFrameSize(scroll.contentSize)
        paper.usesFindBar = true
        paper.delegate = self
        paper.onDrop = { [weak self] in self?.load($0) }
        paper.registerForDraggedTypes([.fileURL])
        scroll.documentView = paper
        window.contentView = scroll
        window.delegate = self
        updateMargins()
        window.makeFirstResponder(paper)
    }

    func windowDidResize(_ notification: Notification) { updateMargins() }

    private func updateMargins() {
        let width = paper.enclosingScrollView?.contentSize.width ?? 720
        let margin = max(28, floor((width - 720) / 2))
        if paper.textContainerInset.width != margin {
            paper.textContainerInset = NSSize(width: margin, height: 36)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if loading == nil {
            let path = CommandLine.arguments.dropFirst().first
            load(path.flatMap { $0.hasPrefix("-") ? nil : URL(fileURLWithPath: $0) })
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let url = urls.first { load(url) }
        window.makeKeyAndOrderFront(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    @objc private func openFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText] + ["md", "markdown", "mdown", "mkd"].compactMap { UTType(filenameExtension: $0) }
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK, let url = panel.url { self?.load(url) }
        }
    }

    @objc private func reload() { load(current, preserving: true) }
    @objc private func larger() { resize(min(34, size + 2)) }
    @objc private func smaller() { resize(max(11, size - 2)) }
    @objc private func resetSize() { resize(17) }

    private func resize(_ points: CGFloat) {
        if size != points { load(current, preserving: true, points: points) }
    }

    private func load(_ url: URL?, preserving: Bool = false, points: CGFloat? = nil, fragment: String? = nil) {
        loading?.cancel()
        let targetSize = points ?? size
        window.subtitle = "Loading…"
        let job = Task.detached(priority: .userInitiated) {
            let source = try url.map { try String(contentsOf: $0, encoding: .utf8) } ?? welcome
            return try Renderer(size: targetSize, file: url).render(source)
        }
        loading = Task {
            defer { if !Task.isCancelled { window.subtitle = "" } }
            do {
                let page = try await withTaskCancellationHandler {
                    try await job.value
                } onCancel: { job.cancel() }
                try Task.checkCancellation()
                let offset = preserving ? paper.characterIndexForInsertion(at: paper.visibleRect.origin) : 0
                current = url
                size = targetSize
                window.representedURL = url
                window.title = url?.lastPathComponent ?? "House"
                paper.textStorage?.setAttributedString(page.text)
                paper.setSelectedRange(NSRange(location: 0, length: 0))
                sections = page.sections
                updateContents()
                paper.scroll(.zero)
                if let fragment { jump(fragment) }
                else if offset > 0 { reveal(min(offset, page.text.length)) }
            } catch {
                guard !Task.isCancelled else { return }
                if current == nil && paper.string.isEmpty { load(nil) }
                await NSAlert(error: error).beginSheetModal(for: window)
            }
        }
    }

    private func reveal(_ offset: Int) {
        let range = NSRange(location: offset, length: 0)
        paper.scrollRangeToVisible(range)
        if offset < (paper.string as NSString).length, let layout = paper.layoutManager {
            let glyph = layout.glyphIndexForCharacter(at: offset)
            let line = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            paper.scroll(NSPoint(x: 0, y: line.minY))
        }
    }

    private func jump(_ fragment: String) {
        let slug = fragment.removingPercentEncoding ?? fragment
        if let section = sections.first(where: { Section.slug($0.title) == slug.lowercased() }) {
            reveal(section.offset)
        }
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard let url = link as? URL else { return true }
        if url.relativeString.hasPrefix("#") { jump(url.fragment ?? "") }
        else if url.isFileURL, ["md", "markdown", "mdown", "mkd", "txt"].contains(url.pathExtension.lowercased()) {
            load(URL(fileURLWithPath: url.path), fragment: url.fragment)
        } else if ["https", "http", "mailto"].contains(url.scheme?.lowercased() ?? "") {
            NSWorkspace.shared.open(url)
        }
        return true
    }

    private func updateContents() {
        let menu = NSMenu()
        for section in sections {
            let item = menu.addItem(withTitle: section.title, action: #selector(go), keyEquivalent: "")
            item.target = self
            item.tag = section.offset
            item.indentationLevel = section.level - 1
        }
        contents.menu = menu
        contents.isEnabled = !sections.isEmpty
    }

    @objc private func go(_ sender: NSMenuItem) { reveal(sender.tag) }
    @objc private func findText() {
        let item = NSMenuItem()
        item.tag = NSTextFinder.Action.showFindInterface.rawValue
        paper.performTextFinderAction(item)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.init("Open"), .init("Contents"), .flexibleSpace, .init("Smaller"), .init("Larger"), .init("Find")]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = id == contents.itemIdentifier ? contents : NSToolbarItem(itemIdentifier: id)
        let symbol: String
        switch id.rawValue {
        case "Open": symbol = "folder"; item.action = #selector(openFile)
        case "Contents": symbol = "list.bullet"; contents.showsIndicator = true
        case "Smaller": symbol = "textformat.size.smaller"; item.action = #selector(smaller)
        case "Larger": symbol = "textformat.size.larger"; item.action = #selector(larger)
        case "Find": symbol = "magnifyingglass"; item.action = #selector(findText)
        default: return nil
        }
        item.target = self
        item.label = id.rawValue
        item.toolTip = item.label
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: item.label)
        return item
    }

    private func installMenus() {
        let bar = NSMenu()
        NSApp.mainMenu = bar
        func menu(_ title: String) -> NSMenu {
            let sub = NSMenu(title: title)
            bar.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = sub
            return sub
        }
        let app = menu("House")
        app.addItem(withTitle: "About House", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide House", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit House", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = menu("File")
        file.addItem(withTitle: "Open…", action: #selector(openFile), keyEquivalent: "o").target = self
        file.addItem(withTitle: "Reload", action: #selector(reload), keyEquivalent: "r").target = self
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = menu("Edit")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Find…", action: #selector(findText), keyEquivalent: "f").target = self
        for (name, action) in [("Find Next", NSTextFinder.Action.nextMatch), ("Find Previous", .previousMatch)] {
            let item = edit.addItem(withTitle: name, action: #selector(NSTextView.performTextFinderAction(_:)), keyEquivalent: "g")
            item.tag = action.rawValue
            if action == .previousMatch { item.keyEquivalentModifierMask = [.command, .shift] }
        }
        let view = menu("View")
        view.addItem(withTitle: "Larger Text", action: #selector(larger), keyEquivalent: "+").target = self
        view.addItem(withTitle: "Smaller Text", action: #selector(smaller), keyEquivalent: "-").target = self
        view.addItem(withTitle: "Actual Size", action: #selector(resetSize), keyEquivalent: "0").target = self
    }
}
