import SwiftUI
import AppKit
import Darwin

private enum SingleInstanceLock {

    static func acquire() -> Int32? {

        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(
                "Library/Application Support/WalidsMusicDownloader"
            )

        do {
            try FileManager.default.createDirectory(
                at: root,
                withIntermediateDirectories: true
            )
        } catch {
            return nil
        }

        let path = root.appendingPathComponent("application.lock").path

        let fd = Darwin.open(
            path,
            O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW,
            mode_t(0o600)
        )

        guard fd >= 0 else { return nil }

        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            Darwin.close(fd)
            return nil
        }

        return fd
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {

    func applicationShouldTerminateAfterLastWindowClosed(
        _ sender: NSApplication
    ) -> Bool {
        return true
    }

    func applicationDidFinishLaunching(
        _ notification: Notification
    ) {
        NSApp.activate(ignoringOtherApps: true)
    }
}

@main
struct TiddlMacApp: App {

    private let instanceLock: Int32

    @NSApplicationDelegateAdaptor(AppDelegate.self)
    var appDelegate

    init() {

        guard let fd = SingleInstanceLock.acquire() else {

            if let identifier = Bundle.main.bundleIdentifier {
                let currentPID = ProcessInfo.processInfo.processIdentifier

                if let existing = NSRunningApplication
                    .runningApplications(withBundleIdentifier: identifier)
                    .first(where: {
                        $0.processIdentifier != currentPID &&
                        !$0.isTerminated
                    }) {
                    existing.activate(options: [.activateAllWindows])
                }
            }

            Darwin.exit(0)
        }

        instanceLock = fd

        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {

        Window("Walid's Tidal Downloader", id: "main") {

            ContentView()
                .preferredColorScheme(.dark)
                .frame(minWidth: 860, minHeight: 740)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 920, height: 760)
    }
}
