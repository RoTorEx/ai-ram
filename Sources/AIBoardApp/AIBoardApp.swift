import AIBoardCore
import AppKit
import SwiftUI

@main
struct AIBoardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings { BoardSettings(model: delegate.model) }
            .closedAtLaunch()
            .commands {
                CommandGroup(replacing: .newItem) {
                    Button("New Task") { delegate.showWindow(); delegate.model.edit(.task) }.keyboardShortcut("n")
                    Button("New Project") { delegate.showWindow(); delegate.model.edit(.project) }.keyboardShortcut("n", modifiers: [.command, .shift])
                }
                CommandGroup(replacing: .textEditing) {
                    Button("Search") { delegate.showWindow(); delegate.model.beginSearch() }.keyboardShortcut("f")
                }
                CommandGroup(replacing: .help) {}
            }
    }
}

private extension Scene {
    /// The settings are the only SwiftUI scene, and recent systems would open it by themselves.
    func closedAtLaunch() -> some Scene {
        if #available(macOS 15.0, *) { return defaultLaunchBehavior(.suppressed).restorationBehavior(.disabled) } else { return self }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = BoardModel()
    private var board: BoardWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // macOS does not always activate an app that another program opened. Without this the window shows,
        // but its controls look inactive and shortcuts go to the app in front.
        showWindow(activate: !AIBoardPaths.opensInBackground())
        hideUnusedMenus()
        NotificationCenter.default.addObserver(self, selector: #selector(hideUnusedMenus), name: NSMenu.didBeginTrackingNotification, object: nil)
        BoardNotifier.shared.prepare(enabled: !model.hasExplicitDatabase)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        hideUnusedMenus()
        if NSApp.keyWindow == nil, let board, board.isVisible { board.makeKeyAndOrderFront(nil) }
    }

    /// The system adds menus with nothing in them for this app: full screen, writing tools and form filling.
    @objc private func hideUnusedMenus() {
        for menu in NSApp.mainMenu?.items ?? [] {
            if ["View", "Help"].contains(menu.title) { menu.isHidden = true }
            if menu.title == "Edit" { menu.submenu?.items.filter(\.hasSubmenu).forEach { $0.isHidden = true } }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    func showWindow(activate: Bool = true) {
        if board == nil { board = BoardWindow(model: model) }
        let opening = board?.isVisible == false
        if board?.isMiniaturized == true { board?.deminiaturize(nil) }
        if activate {
            NSApp.activate(ignoringOtherApps: true)
            board?.makeKeyAndOrderFront(nil)
            board?.orderFrontRegardless()
        } else {
            board?.orderBack(nil)
        }
        // With keyboard navigation on, the first button would open with a ring around it.
        if opening { DispatchQueue.main.async { self.board?.makeFirstResponder(nil) } }
    }
}

/// The first click in a window behind another app already does what it points at.
private final class BoardHost: NSHostingView<BoardRoot> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// A list of 320 points. An open task makes the window 740 points wide, to the right when there is room.
@MainActor
final class BoardWindow: NSWindow {
    static let listWidth: CGFloat = 320
    static let drawerWidth: CGFloat = 420
    private static let minHeight: CGFloat = 360
    private var movedLeftBy: CGFloat = 0
    private let model: BoardModel

    init(model: BoardModel) {
        self.model = model
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.listWidth, height: 500),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        title = "AI Board"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        // An empty compact toolbar centres the window buttons in the 46-point header.
        toolbar = NSToolbar()
        toolbarStyle = .unifiedCompact
        titlebarSeparatorStyle = .none
        collectionBehavior = [.fullScreenNone, .moveToActiveSpace]
        isReleasedWhenClosed = false
        tabbingMode = .disallowed
        let host = BoardHost(rootView: BoardRoot(model: model))
        host.sizingOptions = []
        contentView = host
        center()
        if !model.hasExplicitDatabase { setFrameAutosaveName("AI Board") }
        setWidth(Self.listWidth, animated: false)
        model.undo = undoManager
        model.onDrawer = { [weak self] open in self?.setWidth(open ? Self.listWidth + Self.drawerWidth : Self.listWidth, animated: true) }
    }

    /// Command-A selects the listed tasks, unless a text field takes it first.
    override func selectAll(_ sender: Any?) { model.selectAll() }

    private func setWidth(_ width: CGFloat, animated: Bool) {
        contentMinSize = NSSize(width: Self.listWidth, height: Self.minHeight)
        contentMaxSize = NSSize(width: Self.listWidth + Self.drawerWidth, height: 10_000)
        var target = frame
        target.size.width = width
        if width > Self.listWidth, let visible = screen?.visibleFrame {
            movedLeftBy = max(0, min(target.maxX - visible.maxX, target.minX - visible.minX))
            target.origin.x -= movedLeftBy
        } else {
            target.origin.x += movedLeftBy
            movedLeftBy = 0
        }
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            setFrame(target, display: true)
            return settle(at: width)
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.24
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.3, 1)
            animator().setFrame(target, display: true)
        } completionHandler: { [weak self] in Task { @MainActor in self?.settle(at: width) } }
    }

    /// Between animations only the height can be dragged.
    private func settle(at width: CGFloat) {
        guard frame.width == width else { return }
        contentMinSize.width = width
        contentMaxSize.width = width
    }
}
