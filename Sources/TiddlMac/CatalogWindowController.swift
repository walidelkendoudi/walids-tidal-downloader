import SwiftUI
import AppKit
import Combine

@MainActor
final class CatalogDownloadState: ObservableObject {
    @Published private(set) var allowed = false

    func setAllowed(_ value: Bool) {
        guard allowed != value else { return }
        allowed = value
    }
}

@MainActor
final class CatalogWindowController: NSObject,
    ObservableObject, NSWindowDelegate {

    let downloadState = CatalogDownloadState()

    private var window: NSWindow?
    private var closeHandler: (() -> Void)?

    func present(
        initialQuery: String,
        initialCollection: String?,
        request: @escaping CatalogViewModel.RequestHandler,
        onDownload: @escaping ([CatalogItem]) -> Void,
        onClose: @escaping () -> Void
    ) {
        if let window {
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
            return
        }

        closeHandler = onClose

        let view = CatalogSearchView(
            onClose: { [weak self] in
                self?.close()
            },
            initialQuery: initialQuery,
            initialCollection: initialCollection,
            request: request,
            onDownload: onDownload,
            downloadState: downloadState
        )

        let hosting = NSHostingController(rootView: view)

        let newWindow = NSWindow(
            contentRect: NSRect(
                x: 0, y: 0,
                width: 768, height: 638
            ),
            styleMask: [
                .titled,
                .closable,
                .miniaturizable,
                .resizable,
                .fullSizeContentView
            ],
            backing: .buffered,
            defer: false
        )

        newWindow.title = "Music Search"
        newWindow.titleVisibility = .hidden
        newWindow.titlebarAppearsTransparent = true
        newWindow.titlebarSeparatorStyle = .none
        newWindow.contentViewController = hosting
        newWindow.contentMinSize = NSSize(
            width: 700, height: 520
        )
        newWindow.setContentSize(
            NSSize(width: 768, height: 638)
        )
        newWindow.appearance = NSAppearance(named: .darkAqua)
        newWindow.collectionBehavior = [.fullScreenPrimary]
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self
        newWindow.center()

        window = newWindow

        newWindow.makeKeyAndOrderFront(nil)
    }

    // SEARCH_WINDOW_FOCUS_V1
    @discardableResult
    func bringToFront() -> Bool {
        guard let window else {
            return false
        }

        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)

        return true
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        window = nil

        let handler = closeHandler
        closeHandler = nil
        handler?()
    }
}
