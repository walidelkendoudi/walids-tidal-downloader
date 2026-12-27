import Darwin
import Foundation
import Combine
import AppKit


struct EngineUpdateRecord: Codable, Identifiable {
    var id = UUID()
    let engine: String
    let previous: String
    let target: String
    let date: Date
    let duration: Double
    let success: Bool
    let detail: String
}

enum UpdateState: Identifiable {
    case combined(message: String, available: Bool)

    case upToDate(String)
    case updateAvailable(current: String, latest: String)
    case error(String)

    var id: String {
        switch self {

        case .combined(let message, let available):
            return "combined-\(available)-\(message)"
        case .upToDate(let v): return "upToDate-\(v)"
        case .updateAvailable(let c, let l): return "update-\(c)-\(l)"
        case .error(let m): return "error-\(m)"
        }
    }
}

struct QualityOption: Identifiable, Hashable {
    let id: String
    let label: String
    let detail: String
}

final class DownloadViewModel: ObservableObject {

    // SHARED_QUEUE_ACCESS_V1

    @MainActor
    var downloadQueue: DownloadQueueController {
        DownloadQueueController.shared
    }

    @Published var url: String = ""

    // CATALOG_MAIN_INTEGRATION_V1
    @Published var showCatalog = false
    @Published var catalogQuery = ""
    @Published var catalogResource: String?
    @Published var catalogInputError: String?

    // SMART_DOWNLOAD_LABEL_V1
    var inputActionTitle: String {
        switch CatalogInput.parse(url) {
        case .track:
            return "Download Track"

        case .collection(let resource):
            if resource.hasPrefix("album/") {
                return "Download Album"
            }

            if resource.hasPrefix("playlist/") {
                return "Download Playlist"
            }

            if resource.hasPrefix("artist/") {
                return "Browse Artist"
            }

            return "Browse Collection"

        case .search:
            return "Search Music"

        case .invalid:
            return "Search Music"
        }
    }

    // OPEN_EMPTY_SEARCH_V1
    func openMusicSearch() {
        guard enginesReady,
              isAuthenticated,
              !isDownloading,
              !isAuthenticating,
              !isLoggingOut,
              !isUpdating,
              !isCheckingForUpdates,
              !isValidatingEngines,
              !showCatalog else {
            return
        }

        catalogQuery = ""
        catalogResource = nil

        if case .search(let query) = CatalogInput.parse(url) {
            catalogQuery = query
        }

        showCatalog = true
    }

    func submitInput() {
        guard enginesReady,
              isAuthenticated,
              !isDownloading,
              !isAuthenticating,
              !isLoggingOut,
              !isUpdating,
              !isCheckingForUpdates,
              !isValidatingEngines,
              !showCatalog else {
            return
        }

        switch CatalogInput.parse(url) {
        case .search(let query):
            catalogQuery = query
            catalogResource = nil
            showCatalog = true

        case .collection(let resource):
            catalogQuery = ""
            catalogResource = resource
            showCatalog = true

        case .track(let resource):
            startDownload(resources: [resource])

        case .invalid(let message):
            catalogInputError = message
        }
    }

    nonisolated static func requestCatalog(
        _ query: String
    ) async throws -> Data {

        guard let custom = Bundle.main.resourceURL?
            .appendingPathComponent("custom"),
              FileManager.default.fileExists(
                atPath: custom
                    .appendingPathComponent("catalog_search.py")
                    .path
              )
        else {
            throw CatalogEngineError.missingBackend
        }

        let code = "import sys, runpy; sys.path.insert(0, sys.argv.pop(1)); runpy.run_module('catalog_search', run_name='__main__')"

        return try await CatalogEngine.request(
            executable: embeddedTiddlPython(),
            arguments: tiddlPythonArguments(
                code: code,
                arguments: [custom.path]
            ),
            query: query
        )
    }

    @Published var quality: String = "high" {
        didSet { UserDefaults.standard.set(quality, forKey: "tiddl_quality") }
    }
    @Published var outputFolder: String = "" {
        didSet { UserDefaults.standard.set(outputFolder, forKey: "tiddl_output_folder") }
    }
    @Published var openFolderWhenDone: Bool = true {
        didSet { UserDefaults.standard.set(openFolderWhenDone, forKey: "tiddl_open_when_done") }
    }

    @Published var logText: String = ""
    @Published var isDownloading: Bool = false
    @Published var isAuthenticating: Bool = false
    @Published var isLoggingOut: Bool = false
    @Published var isAuthenticated: Bool = false
    // LIVE_DOWNLOAD_SPEED_V1
    @Published private(set) var speedBPS: Double = 0
    @Published private(set) var currentTrackTitle: String = ""
    private var speedTime = Date.distantPast
    private var speedBuffer = ""

    var downloadSpeedText: String {
        guard isDownloading,
              Date().timeIntervalSince(speedTime) < 3 else {
            return "0 KB/s"
        }

        if speedBPS >= 1_000_000 {
            return String(format: "%.1f MB/s", speedBPS / 1_000_000)
        }

        return String(format: "%.0f KB/s", speedBPS / 1000)
    }

    // STRUCTURED_PROGRESS_HANDLER_V1
    // EXPECTED_QUEUE_TOTAL_V1
    private var expectedQueueTotal = 0
    @Published private(set) var queueProgress: QueueProgress?

    @Published var progress: Double = 0.0
    @Published var progressStage: String = "Ready"
    @Published var showLogs: Bool = false
    @Published var showUpdateHistory = false

    @Published private(set) var updateHistory: [EngineUpdateRecord] = {
        guard let data = UserDefaults.standard.data(
            forKey: "engineUpdateHistory"
        ) else { return [] }

        return (try? JSONDecoder().decode(
            [EngineUpdateRecord].self,
            from: data
        )) ?? []
    }()

    @MainActor
    private func recordEngineUpdate(
        engine: String,
        previous: String,
        target: String,
        started: Date,
        success: Bool,
        detail: String
    ) {
        let record = EngineUpdateRecord(
            engine: engine,
            previous: previous,
            target: target,
            date: Date(),
            duration: Date().timeIntervalSince(started),
            success: success,
            detail: detail
        )

        updateHistory.insert(record, at: 0)

        if let data = try? JSONEncoder().encode(updateHistory) {
            UserDefaults.standard.set(
                data,
                forKey: "engineUpdateHistory"
            )
        }
    }

    func openUpdateLogs() {
        let folder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(
                "Library/Application Support/WalidsMusicDownloader"
            )

        try? FileManager.default.createDirectory(
            at: folder,
            withIntermediateDirectories: true
        )

        NSWorkspace.shared.open(folder)
    }

    @Published var showHelpSheet: Bool = false
    @Published var updateState: UpdateState?
    @Published var isCheckingForUpdates: Bool = false
    @Published var isUpdating: Bool = false
    @Published private(set) var isValidatingEngines = true
    @Published private(set) var enginesReady = false
    private var startupValidationStarted = false

    @Published var updateEngine: String = ""
    @Published var updateStage: String = "Preparing…"
    @Published var updateStep: Int = -1
    @Published var updateStartedAt: Date = Date()

    @MainActor
    private func reportFFmpegStage(_ step: Int, _ message: String) {
        updateStep = step
        updateStage = message
    }




    let qualities: [QualityOption] = [
        QualityOption(id: "master", label: "Max", detail: "Highest available quality"),
        QualityOption(id: "high", label: "High", detail: "High quality"),
        QualityOption(id: "normal", label: "Normal", detail: "Standard quality"),
        QualityOption(id: "low", label: "Low", detail: "Reduced data usage")
    ]

    var selectedQuality: QualityOption {
        qualities.first(where: { $0.id == quality }) ?? qualities[1]
    }

    // SAFE_CANCELLATION_STATE_V1
    @Published private(set) var isStopping = false
    private var process: Process?
    private var authProcess: Process?
    private var authStdinPipe: Pipe?
    private var progressTimer: Timer?
    private var receivedExplicitProgress = false
    private var openedAuthURLs: Set<String> = []
    private var sentAuthNewline = false
    private var cachedPathFlag: String?

    init() {
        let defaultFolder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Music/tiddl", isDirectory: true).path

        if let savedFolder = UserDefaults.standard.string(forKey: "tiddl_output_folder"),
           !savedFolder.isEmpty {
            self.outputFolder = savedFolder
        } else {
            self.outputFolder = defaultFolder
        }

        if let savedQuality = UserDefaults.standard.string(forKey: "tiddl_quality"),
           qualities.contains(where: { $0.id == savedQuality }) {
            self.quality = savedQuality
        }

        if UserDefaults.standard.object(forKey: "tiddl_open_when_done") != nil {
            self.openFolderWhenDone = UserDefaults.standard.bool(forKey: "tiddl_open_when_done")
        }

        checkAuthStatus()
    }

    // MARK: - Folder helpers

    var abbreviatedOutputFolder: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if outputFolder.hasPrefix(home) {
            return "~" + outputFolder.dropFirst(home.count)
        }
        return outputFolder
    }

    func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Select Folder"
        panel.message = "Choose where downloaded music is saved"

        if FileManager.default.fileExists(atPath: outputFolder) {
            panel.directoryURL = URL(fileURLWithPath: outputFolder)
        }

        if panel.runModal() == .OK, let url = panel.url {
            outputFolder = url.path
        }
    }

    func resetOutputFolder() {
        let defaultFolder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Music/tiddl", isDirectory: true).path
        outputFolder = defaultFolder
    }

    func openDownloadsFolder() {
        let dir = URL(fileURLWithPath: outputFolder)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    // MARK: - Auth detection

    func checkAuthStatus() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let files = [
            home.appendingPathComponent(".tiddl/auth.json"),
            home.appendingPathComponent(".tiddl/token.json"),
            home.appendingPathComponent(".tiddl/credentials.json"),
            home.appendingPathComponent(".config/tiddl/auth.json"),
            home.appendingPathComponent(".config/tiddl/token.json"),
            home.appendingPathComponent("Library/Application Support/tiddl/auth.json"),
            home.appendingPathComponent("Library/Application Support/tiddl/token.json"),
            home.appendingPathComponent("Library/Application Support/tiddl/credentials.json")
        ]

        for file in files {
            if let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
               let size = attrs[.size] as? NSNumber, size.intValue > 10 {
                isAuthenticated = true
                return
            }
        }

        let configs = [
            home.appendingPathComponent(".tiddl/config.toml"),
            home.appendingPathComponent(".config/tiddl/config.toml"),
            home.appendingPathComponent("Library/Application Support/tiddl/config.toml")
        ]

        for config in configs {
            if let content = try? String(contentsOf: config, encoding: .utf8) {
                let pattern = #"(?i)(access_token|refresh_token|token)\s*=\s*["'][^"']+["']"#
                if content.range(of: pattern, options: .regularExpression) != nil {
                    isAuthenticated = true
                    return
                }
            }
        }

        isAuthenticated = false
    }

    // MARK: - Tidal Login

    func loginToTidal() {
        guard enginesReady, !isValidatingEngines else { return }
        guard !isAuthenticating, !isLoggingOut, !isDownloading else { return }

        isAuthenticating = true
        sentAuthNewline = false
        openedAuthURLs.removeAll()
        receivedExplicitProgress = false
        progress = 0.15
        progressStage = "Authenticating with Tidal..."
        showLogs = true
        logText = "Starting Tidal authentication...\n\n"
        startProgressSimulation(maxProgress: 0.85)


        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let proc = Process()
            Self.configureTiddlProcess(
                proc,
                arguments: ["auth", "login"]
            )

            var env = proc.environment ?? ProcessInfo.processInfo.environment
            env["PYTHONUNBUFFERED"] = "1"
            env["BROWSER"] = "/usr/bin/true"
            proc.environment = env

            let stdinPipe = Pipe()
            proc.standardInput = stdinPipe
            self?.authStdinPipe = stdinPipe

            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe

            self?.authProcess = proc

            pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                if data.isEmpty { return }
                if let chunk = String(data: data, encoding: .utf8) {
                    DispatchQueue.main.async {
                        self?.handleAuthOutput(chunk)
                    }
                }
            }

            proc.terminationHandler = { [weak self] p in
                pipe.fileHandleForReading.readabilityHandler = nil
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.progressTimer?.invalidate()
                    self.progressTimer = nil
                    self.isAuthenticating = false
                    self.authProcess = nil
                    try? self.authStdinPipe?.fileHandleForWriting.close()
                    self.authStdinPipe = nil

                    if p.terminationStatus == 0 {
                        self.progress = 1.0
                        self.progressStage = "Tidal Connected"
                        self.checkAuthStatus()
                        self.isAuthenticated = true
                        self.logText += "\n--- Tidal authentication complete ---\n"
                    } else if p.terminationStatus == 15 || p.terminationStatus == 9 {
                        self.progressStage = "Authentication Cancelled"
                        self.logText += "\n--- authentication cancelled ---\n"
                    } else {
                        self.checkAuthStatus()
                        self.progressStage = "Authentication Failed"
                        self.logText += "\n--- authentication failed (exit \(p.terminationStatus)) ---\n"
                    }
                }
            }

            do {
                try proc.run()
                proc.waitUntilExit()
            } catch {
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.progressTimer?.invalidate()
                    self.progressTimer = nil
                    self.isAuthenticating = false
                    self.authProcess = nil
                    self.progressStage = "Auth Launch Failed"
                    self.logText += "ERROR: failed to launch tiddl auth login: \(error.localizedDescription)\n"
                }
            }
        }
    }

    // MARK: - Tidal Logout

    func logoutTidal() {
        guard !isDownloading, !isAuthenticating, !isLoggingOut else { return }

        isLoggingOut = true
        receivedExplicitProgress = false
        progress = 0.2
        progressStage = "Logging out from Tidal..."
        showLogs = true
        logText = "Logging out from Tidal...\n\n"
        startProgressSimulation(maxProgress: 0.9)


        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let proc = Process()
            Self.configureTiddlProcess(
                proc,
                arguments: ["auth", "logout"]
            )

            var env = proc.environment ?? ProcessInfo.processInfo.environment
            env["PYTHONUNBUFFERED"] = "1"
            proc.environment = env

            let stdinPipe = Pipe()
            proc.standardInput = stdinPipe

            DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) {
                if proc.isRunning, let data = "y\n".data(using: .utf8) {
                    stdinPipe.fileHandleForWriting.write(data)
                }
            }

            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe

            pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                if data.isEmpty { return }
                if let chunk = String(data: data, encoding: .utf8) {
                    DispatchQueue.main.async {
                        self?.logText += Self.stripANSI(chunk)
                    }
                }
            }

            proc.terminationHandler = { [weak self] p in
                pipe.fileHandleForReading.readabilityHandler = nil
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.progressTimer?.invalidate()
                    self.progressTimer = nil
                    self.isLoggingOut = false
                    try? stdinPipe.fileHandleForWriting.close()

                    if p.terminationStatus == 0 {
                        self.removeLocalAuthFiles()
                        self.isAuthenticated = false
                        self.progress = 1.0
                        self.progressStage = "Logged Out"
                        self.logText += "\n--- logged out from Tidal ---\n"
                    } else {
                        self.checkAuthStatus()
                        self.progressStage = "Logout Failed"
                        self.logText += "\n--- logout failed (exit \(p.terminationStatus)) ---\n"
                    }
                }
            }

            do {
                try proc.run()
                proc.waitUntilExit()
            } catch {
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.progressTimer?.invalidate()
                    self.progressTimer = nil
                    self.isLoggingOut = false
                    self.progressStage = "Logout Launch Failed"
                    self.logText += "ERROR: \(error.localizedDescription)\n"
                }
            }
        }
    }

    private func removeLocalAuthFiles() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let files = [
            home.appendingPathComponent(".tiddl/auth.json"),
            home.appendingPathComponent(".tiddl/token.json"),
            home.appendingPathComponent(".tiddl/credentials.json"),
            home.appendingPathComponent(".config/tiddl/auth.json"),
            home.appendingPathComponent(".config/tiddl/token.json"),
            home.appendingPathComponent("Library/Application Support/tiddl/auth.json"),
            home.appendingPathComponent("Library/Application Support/tiddl/token.json")
        ]
        for file in files {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func handleAuthOutput(_ chunk: String) {
        let clean = Self.stripANSI(chunk)
        logText += clean

        // Single authentication browser tab
        guard isAuthenticating,
              openedAuthURLs.isEmpty else { return }

        let output = String(logText.suffix(8192))

        guard let regex = try? NSRegularExpression(
            pattern: #"https://link\.tidal\.com/[A-Za-z0-9_-]+(?=['"\s])"#
        ) else { return }

        let ns = output as NSString

        guard let match = regex.firstMatch(
            in: output,
            range: NSRange(location: 0, length: ns.length)
        ) else { return }

        let urlStr = ns.substring(with: match.range)

        guard let url = URL(string: urlStr),
              url.scheme == "https",
              url.host == "link.tidal.com" else { return }

        openedAuthURLs.insert(urlStr)

        if NSWorkspace.shared.open(url) {
            logText += "\n--- Authentication page opened ---\n"
        } else {
            logText += "\n--- Open the authentication link manually ---\n"
        }

        if !sentAuthNewline, let pipe = authStdinPipe {
            sentAuthNewline = true
            if let data = "\n".data(using: .utf8) {
                pipe.fileHandleForWriting.write(data)
            }
        }
    }

    // MARK: - Download

    func pasteFromClipboard() {
        if let str = NSPasteboard.general.string(forType: .string), !str.isEmpty {
            url = str.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }


    nonisolated private static func embeddedTiddlPython() -> URL {
        Bundle.main.bundleURL
            .appendingPathComponent(
                "Contents/Resources/python/bin/python3.13"
            )
    }

    nonisolated private static func tiddlRoot() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(
                "Library/Application Support/WalidsMusicDownloader/tiddl"
            )
    }

    @MainActor
    func initializeEngines() async {
        guard !startupValidationStarted else { return }

        startupValidationStarted = true
        isValidatingEngines = true
        enginesReady = false

        defer { isValidatingEngines = false }

        let started = Date()

        let metadataURL = Bundle.main.bundleURL
            .appendingPathComponent(
                "Contents/Resources/FactoryEngineVersions.plist"
            )

        guard let data = try? Data(contentsOf: metadataURL),
              let versions = try? PropertyListDecoder().decode(
                  [String: String].self,
                  from: data
              ),
              let tiddl = versions["tiddl"],
              let ffmpeg = versions["ffmpeg"],
              versions["ffprobe"] == ffmpeg else {
            updateState = .error(
                "Factory engine metadata is missing or invalid."
            )
            return
        }

        let results = await Task.detached(priority: .utility) {
            let root = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(
                    "Library/Application Support/WalidsMusicDownloader"
                )

            return [
                Self.recoverEngineAtStartup(
                    engine: "tiddl",
                    root: root.appendingPathComponent("tiddl"),
                    factoryVersion: tiddl
                ),
                Self.recoverEngineAtStartup(
                    engine: "FFmpeg",
                    root: root.appendingPathComponent("ffmpeg"),
                    factoryVersion: ffmpeg
                )
            ]
        }.value

        for result in results {
            if result.changed || !result.success {
                recordEngineUpdate(
                    engine: result.engine,
                    previous: result.previous,
                    target: result.selected,
                    started: started,
                    success: result.success,
                    detail: "Startup recovery: " + result.detail
                )

                logText += "[Recovery] \(result.engine): \(result.detail)\n"
            }
        }

        guard results.allSatisfy({ $0.success }) else {
            updateState = .error(
                results.filter { !$0.success }
                    .map { "\($0.engine): \($0.detail)" }
                    .joined(separator: "\n")
            )
            return
        }

        await refreshTiddlVersion()
        await refreshFFmpegVersion()

        enginesReady = true
    }

    @Published private(set) var repairAvailable = false

    nonisolated private static func repairMarker(
        _ engine: String
    ) -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(
                "Library/Application Support/WalidsMusicDownloader"
            )
            .appendingPathComponent(engine.lowercased())
            .appendingPathComponent("repair-required")
    }

    nonisolated private static func engineNeedsRepair(
        _ engine: String
    ) -> Bool {
        FileManager.default.fileExists(
            atPath: repairMarker(engine).path
        )
    }

    nonisolated private static func clearEngineRepair(
        _ engine: String
    ) throws {
        let marker = repairMarker(engine)

        if FileManager.default.fileExists(atPath: marker.path) {
            try FileManager.default.removeItem(at: marker)
        }
    }

    private struct EngineRecoveryResult: Sendable {
        let engine: String
        let previous: String
        let selected: String
        let success: Bool
        let changed: Bool
        let detail: String
    }

    nonisolated private static func recoverEngineAtStartup(
        engine: String,
        root: URL,
        factoryVersion: String
    ) -> EngineRecoveryResult {
        let fm = FileManager.default
        let active = root.appendingPathComponent("active-version")
        let previous = root.appendingPathComponent("previous-version")

        func readPointer(_ url: URL) -> String? {
            guard let raw = try? String(
                contentsOf: url, encoding: .utf8
            ) else { return nil }

            return raw.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
        }

        let original = readPointer(active)
        let oldVersion = original ?? "Embedded"
        var tested = Set<String>()
        var failedVersions = Set<String>()

        func quarantineFailedEngines() -> String {
            var messages: [String] = []

            if !failedVersions.isEmpty {
                do {
                    try failedVersions.sorted()
                        .joined(separator: "\n")
                        .write(
                            to: repairMarker(engine),
                            atomically: true,
                            encoding: .utf8
                        )
                } catch {
                    return " Unable to persist repair requirement: \(error.localizedDescription)"
                }
            }

            for version in failedVersions.sorted() {
                let source = root
                    .appendingPathComponent("versions")
                    .appendingPathComponent(version)

                guard fm.fileExists(atPath: source.path) else {
                    continue
                }

                do {
                    let quarantine = root
                        .appendingPathComponent("quarantine")

                    try fm.createDirectory(
                        at: quarantine,
                        withIntermediateDirectories: true
                    )

                    let destination = quarantine
                        .appendingPathComponent(
                            "\(version)-\(UUID().uuidString)"
                        )

                    try fm.moveItem(
                        at: source,
                        to: destination
                    )

                    messages.append(
                        "Quarantined unhealthy version \(version)."
                    )
                } catch {
                    messages.append(
                        "Quarantine failed for \(version): \(error.localizedDescription)"
                    )
                }
            }

            return messages.isEmpty
                ? ""
                : " " + messages.joined(separator: " ")
        }


        func result(
            _ selected: String,
            _ success: Bool,
            _ changed: Bool,
            _ detail: String
        ) -> EngineRecoveryResult {
            EngineRecoveryResult(
                engine: engine,
                previous: oldVersion,
                selected: selected,
                success: success,
                changed: changed,
                detail: detail
            )
        }

        for pointer in [active, previous] {
            guard let version = readPointer(pointer),
                  version.range(
                      of: #"^[0-9]+(\.[0-9]+)+$"#,
                      options: .regularExpression
                  ) != nil,
                  tested.insert(version).inserted else {
                continue
            }

            let directory = root
                .appendingPathComponent("versions")
                .appendingPathComponent(version)

            func checkHealth() -> Bool {
                let healthy: Bool

            if engine == "tiddl" {
                let packages = directory
                    .appendingPathComponent("packages")

                healthy = readPointer(
                    directory.appendingPathComponent("version.txt")
                ) == version &&
                fm.fileExists(atPath: packages.appendingPathComponent(
                    "tiddl/cli/app.py"
                ).path) &&
                fm.fileExists(atPath: packages.appendingPathComponent(
                    "tiddl-\(version).dist-info/METADATA"
                ).path) &&
                validateTiddlEngine(
                    packages: packages,
                    expectedVersion: version
                )
            } else {
                healthy = validateFFmpegEngine(
                    bin: directory.appendingPathComponent("bin"),
                    expectedVersion: version
                )
            }

                return healthy
            }

            if !checkHealth() {
                Thread.sleep(forTimeInterval: 0.5)

                if !checkHealth() {
                    failedVersions.insert(version)
                    continue
                }
            }



            if pointer == active {
                return result(
                    version, true, false,
                    "Active engine healthy."
                )
            }

            do {
                try (version + "\n").write(
                    to: active,
                    atomically: true,
                    encoding: .utf8
                )

                return result(
                    version, true, true,
                    "Recovered automatically using previous engine." + quarantineFailedEngines()
                )
            } catch {
                return result(
                    version, false, true,
                    "Unable to activate recovery engine: \(error.localizedDescription)"
                )
            }
        }

        let factoryHealthy: Bool

        if engine == "tiddl" {
            factoryHealthy = validateTiddlEngine(
                packages: nil,
                expectedVersion: factoryVersion
            )
        } else {
            factoryHealthy = validateFFmpegEngine(
                bin: Bundle.main.bundleURL.appendingPathComponent(
                    "Contents/Resources/bin"
                ),
                expectedVersion: factoryVersion
            )
        }

        guard factoryHealthy else {
            return result(
                "Unavailable", false, true,
                "No healthy engine installation found."
            )
        }

        do {
            let pointers = [active, previous].filter {
                fm.fileExists(atPath: $0.path)
            }

            if !pointers.isEmpty {
                let archive = root
                    .appendingPathComponent("recovery-backups")
                    .appendingPathComponent(UUID().uuidString)

                try fm.createDirectory(
                    at: archive,
                    withIntermediateDirectories: true
                )

                for pointer in pointers {
                    try fm.copyItem(
                        at: pointer,
                        to: archive.appendingPathComponent(
                            pointer.lastPathComponent
                        )
                    )
                }

                for pointer in pointers {
                    try fm.removeItem(at: pointer)
                }
            }

            return result(
                factoryVersion, true, !pointers.isEmpty,
                "Recovered using embedded factory engine." + quarantineFailedEngines()
            )
        } catch {
            return result(
                factoryVersion, false, true,
                "Factory recovery failed: \(error.localizedDescription)"
            )
        }
    }

    // MARK: - Engine Health Checks

    nonisolated private static func runEngineHealthCheck(
        executable: URL,
        arguments: [String],
        timeout: TimeInterval = 10
    ) -> Bool {
        let proc = Process()
        proc.executableURL = executable
        proc.arguments = arguments

        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        proc.standardInput = FileHandle.nullDevice

        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        proc.environment = env

        let finished = DispatchSemaphore(value: 0)

        proc.terminationHandler = { _ in
            finished.signal()
        }

        do {
            try proc.run()
        } catch {
            return false
        }

        if finished.wait(timeout: .now() + timeout) == .timedOut {
            if proc.isRunning {
                proc.terminate()
            }

            if finished.wait(timeout: .now() + 1) == .timedOut {
                if proc.isRunning {
                    Darwin.kill(proc.processIdentifier, SIGKILL)
                }
            }

            return false
        }

        return proc.terminationReason == .exit &&
               proc.terminationStatus == 0
    }

    nonisolated private static func validateTiddlEngine(
        packages: URL?,
        expectedVersion: String
    ) -> Bool {
        let code = """
        import sys
        import importlib.metadata as metadata
        import ssl
        import tiddl, aiohttp, pydantic, typer, requests
        from tiddl.cli.app import app
        assert metadata.version('tiddl') == sys.argv[1]
        assert callable(app)

        if sys.flags.no_site:
            from pathlib import Path
            target = Path(sys.path[0]).resolve()
            for module in [tiddl, aiohttp, pydantic, typer, requests]:
                assert Path(module.__file__).resolve().is_relative_to(target)

        """

        var arguments = ["-I", "-B"]

        if let packages = packages {
            arguments += [
                "-S", "-c",
                "import sys; sys.path.insert(0, sys.argv.pop(1)); " + code,
                packages.path,
                expectedVersion
            ]
        } else {
            arguments += ["-c", code, expectedVersion]
        }

        return runEngineHealthCheck(
            executable: embeddedTiddlPython(),
            arguments: arguments
        )
    }

    nonisolated private static func validateFFmpegEngine(
        bin: URL,
        expectedVersion: String
    ) -> Bool {
        for name in ["ffmpeg", "ffprobe"] {
            let binary = bin.appendingPathComponent(name)

            guard FileManager.default.isExecutableFile(
                atPath: binary.path
            ) else { return false }

            let code = """
            import subprocess
            import sys

            binary, expected = sys.argv[1:3]

            result = subprocess.run(
                [binary, '-version'],
                capture_output=True,
                text=True,
                timeout=5,
                check=True
            )

            parts = result.stdout.splitlines()[0].split()
            assert len(parts) >= 3
            assert parts[2] == expected, (parts[2], expected)
            """

            let valid = runEngineHealthCheck(
                executable: embeddedTiddlPython(),
                arguments: [
                    "-I", "-B", "-S", "-c",
                    code, binary.path, expectedVersion
                ]
            )

            guard valid else { return false }
        }

        return true
    }

    nonisolated private static func activeTiddlPackages() -> URL? {
        let root = tiddlRoot()
        let fm = FileManager.default

        for pointer in ["active-version", "previous-version"] {
            let file = root.appendingPathComponent(pointer)

            guard let raw = try? String(
                contentsOf: file,
                encoding: .utf8
            ) else { continue }

            let version = raw.trimmingCharacters(
                in: .whitespacesAndNewlines
            )

            guard version.range(
                of: #"^[0-9]+(\.[0-9]+)+$"#,
                options: .regularExpression
            ) != nil else { continue }

            let directory = root
                .appendingPathComponent("versions")
                .appendingPathComponent(version)

            let packages = directory
                .appendingPathComponent("packages")

            guard let marker = try? String(
                contentsOf: directory.appendingPathComponent("version.txt"),
                encoding: .utf8
            ),
            marker.trimmingCharacters(in: .whitespacesAndNewlines) == version,
            fm.fileExists(atPath: packages.appendingPathComponent(
                "tiddl/cli/app.py"
            ).path),
            fm.fileExists(atPath: packages.appendingPathComponent(
                "tiddl-\(version).dist-info/METADATA"
            ).path) else { continue }

            return packages
        }

        return nil
    }

    nonisolated private static func tiddlPythonArguments(
        code: String,
        arguments: [String] = []
    ) -> [String] {
        if let packages = activeTiddlPackages() {
            return [
                "-I", "-B", "-S", "-u", "-c",
                "import sys; sys.path.insert(0, sys.argv.pop(1)); " + code,
                packages.path
            ] + arguments
        }

        return ["-I", "-B", "-u", "-c", code] + arguments
    }

    nonisolated private static func configureTiddlProcess(
        _ proc: Process,
        arguments: [String]
    ) {
        proc.executableURL = embeddedTiddlPython()

        // EMBEDDED_AUDIO_METADATA_V1
        var code = arguments == ["auth", "login"]
            ? "import typer; typer.launch = lambda *a, **k: 0; import tiddl; print('[Engine] ' + str(tiddl.__file__), file=__import__('sys').stderr); from tiddl.cli.app import app; app()"
            : "import tiddl; print('[Engine] ' + str(tiddl.__file__), file=__import__('sys').stderr); from tiddl.cli.app import app; app()"

        if arguments.first == "download" {
            code = "from tiddl.cli.config import CONFIG; CONFIG.metadata.enable = True; CONFIG.metadata.cover = True; CONFIG.metadata.lyrics = True; CONFIG.cover.size = 1280; CONFIG.cover.save = False; CONFIG.download.write_lrc_file = False; CONFIG.download.skip_existing = True; CONFIG.download.rewrite_metadata = False; CONFIG.download.match_existing_path_case = False; CONFIG.m3u.save = False; " + code
        }

        // CUSTOM_HOOK_ARGUMENT_V3
        var launchArguments = arguments

        if arguments.first == "download" {
            if let customPath = Bundle.main.resourceURL?
                .appendingPathComponent("custom").path {
                launchArguments.insert(customPath, at: 0)

                let hookCode = "import sys; sys.path.insert(0, sys.argv.pop(1)); from runtime_hooks import install_hooks; install_hooks(); "

                code = code.replacingOccurrences(
                    of: "import tiddl; print(",
                    with: hookCode + "import tiddl; print("
                )
            }
        }

        proc.arguments = tiddlPythonArguments(
            code: code,
            arguments: launchArguments
        )
        var env = ProcessInfo.processInfo.environment

        env["PATH"] = "\(activeFFmpegBin().path):/usr/bin:/bin:/usr/sbin:/sbin"

        proc.environment = env
    }

    private func resolvePathFlag() -> String {
        if let cached = cachedPathFlag { return cached }
        let proc = Process()
        Self.configureTiddlProcess(
            proc,
            arguments: ["download", "--help"]
        )
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
        } catch {
            return "--path"
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        let help = String(data: data, encoding: .utf8) ?? ""

        let flag: String
        if help.contains("--path") { flag = "--path" }
        else if help.contains("--output") { flag = "--output" }
        else if help.contains("-o,") || help.contains("-o ") { flag = "-o" }
        else if help.contains("-p,") || help.contains("-p ") { flag = "-p" }
        else { flag = "--path" }

        cachedPathFlag = flag
        return flag
    }

    // CATALOG_METADATA_QUEUE_V1
    private var queueTaskIDsByResource: [String: UUID] = [:]

    @MainActor
    func startDownload(items: [CatalogItem]) {
        guard enginesReady, !isValidatingEngines,
              !isUpdating, !isCheckingForUpdates,
              isAuthenticated,
              !isDownloading, !isAuthenticating,
              !isLoggingOut else {
            return
        }

        let queue = DownloadQueueController.shared
        guard queue.isReady else {
            progressStage = "Queue storage unavailable"
            return
        }

        var seen = Set<String>()

        let tracks = items.filter { track in
            guard track.isTrack, track.available else {
                return false
            }

            guard case .track = CatalogInput.parse(track.id) else {
                return false
            }

            return seen.insert(track.id).inserted
        }

        guard !tracks.isEmpty,
              tracks.count == items.count else {
            progressStage = "Invalid download selection"
            return
        }

        let queueItems = tracks.map { track in
            DownloadQueueItem(
                resource: track.id,
                title: track.displayTitle,
                artist: track.artist,
                album: track.album ?? ""
            )
        }

        guard queue.append(queueItems) else {
            progressStage = "Queue registration failed"
            return
        }

        queueTaskIDsByResource = Dictionary(
            uniqueKeysWithValues: zip(
                tracks.map { $0.id },
                queueItems.map { $0.id }
            )
        )

        startDownload(resources: tracks.map { $0.id })
    }

    func startDownload(resources: [String]) {
        guard enginesReady, !isValidatingEngines else { return }
        guard !isUpdating, !isCheckingForUpdates else { return }

        let requested = resources.filter {
            if case .track = CatalogInput.parse($0) {
                return true
            }
            return false
        }

        var seen = Set<String>()
        let uniqueTracks = requested.filter {
            seen.insert($0).inserted
        }

        guard !uniqueTracks.isEmpty,
              uniqueTracks.count <= resources.count,
              requested.count == resources.count,
              isAuthenticated,
              !isDownloading,
              !isAuthenticating,
              !isLoggingOut else {
            return
        }

        let folderURL = URL(fileURLWithPath: outputFolder)
        try? FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)

        isDownloading = true
        receivedExplicitProgress = false
        progress = 0.0
        speedBPS = 0
        speedTime = .distantPast
        speedBuffer = ""
        isStopping = false
        expectedQueueTotal = uniqueTracks.count
        queueProgress = nil
        progressStage = "Connecting to Tidal..."
        // QUEUE_DIAGNOSTICS_V1
        logText = """
        Requested tracks: \(resources.count)
        Valid track resources: \(requested.count)
        Unique queued tracks: \(uniqueTracks.count)

        """ + "\n"


        // HONEST_DOWNLOAD_PROGRESS_V1
        progressTimer?.invalidate()
        progressTimer = nil


        // SAFE_PROCESS_LIFECYCLE_V1
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            guard !self.isStopping else {
                self.isStopping = false
                self.isDownloading = false
                self.progressStage = "Stopped"
                return
            }

            let proc = Process()
            Self.configureTiddlProcess(
                proc,
                arguments: [
                    // TIDDL_DOWNLOAD_CLI_V3
                    "download",
                    // CONTROLLED_DOWNLOAD_WORKERS_V1
                    "--threads-count",
                    "4",
                    "--track-quality",
                    self.quality == "master" ? "max" : self.quality,
                    "--path",
                    self.outputFolder,
                    // FLAT_AUDIO_OUTPUT_V1
                    "--scan-path",
                    self.outputFolder,
                    "--output",
                    "{item.artist} - {item.title_version}",
                    "--videos",
                    "none",
                    "url"
                ] + uniqueTracks
            )

            proc.currentDirectoryURL = folderURL

            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe

            self.process = proc

            // ASYNC_OUTPUT_DRAIN_V1
            let finish: (Process) -> Void = { [weak self] p in
                DispatchQueue.main.async {
                    guard let self = self,
                          self.process === p else { return }

                    let wasStopping = self.isStopping
                    self.isStopping = false
                    self.progressTimer?.invalidate()
                    self.progressTimer = nil
                    self.isDownloading = false
                    self.process = nil

                    self.logText += "\nEngine exit status: \(p.terminationStatus)\n"
                    self.logText += "Termination reason: \(p.terminationReason.rawValue)\n"
                    // VERIFIED_COMPLETION_V1
                    if wasStopping {
                        self.progressStage = "Stopped"
                        self.logText += "\n--- cancellation confirmed ---\n"
                    } else if p.terminationReason == .exit &&
                              p.terminationStatus == 0 {
                        if let queue = self.queueProgress {
                            self.progress = queue.fraction

                            if queue.processed != queue.total {
                                self.progressStage = "Incomplete"
                            } else if queue.failed > 0 {
                                self.progressStage = "Completed with errors"
                            } else {
                                self.progressStage = "Completed"

                                // GLASS_COMPLETION_SOUND_V1
                                if let sound = NSSound(named: NSSound.Name("Glass")) {
                                    sound.volume = 0.4
                                    sound.play()
                                }


                                if self.openFolderWhenDone {
                                    self.openDownloadsFolder()
                                }
                            }

                            self.logText += "\nProcessed: \(queue.processed)/\(queue.total)"
                            self.logText += "\nSuccessful: \(queue.completed)"
                            self.logText += "\nFailed: \(queue.failed)\n"
                        } else {
                            let taskIDs = Set(self.queueTaskIDsByResource.values)
                            let tasks = DownloadQueueController.shared.items.filter {
                                taskIDs.contains($0.id)
                            }
                            let completed = tasks.filter {
                                $0.status == .completed
                            }.count
                            let failed = tasks.filter {
                                $0.status == .failed
                            }.count

                            if tasks.count == self.expectedQueueTotal &&
                               completed == self.expectedQueueTotal {
                                self.progress = 1.0
                                self.progressStage = "Completed"
                                self.logText += "\nVerified: all tracks completed successfully.\n"
                            } else if tasks.count == self.expectedQueueTotal &&
                                      completed + failed == self.expectedQueueTotal {
                                self.progressStage = "Completed with errors"
                                self.logText += "\nSuccessful: \(completed)\nFailed: \(failed)\n"
                            } else {
                                self.progressStage = "Results unverified"
                                self.logText += "\nEngine exited without verified queue totals.\n"
                            }
                        }
                    } else if p.terminationReason == .uncaughtSignal {
                        self.progressStage = "Stopped"
                    } else {
                        self.progressStage = "Exit code \(p.terminationStatus)"
                        self.logText += "\n--- finished with exit code \(p.terminationStatus) ---\n"
                    }
                }
            }

            do {
                try proc.run()
                try? pipe.fileHandleForWriting.close()

                DispatchQueue.global(qos: .userInitiated).async {
                    var decoder = ProcessOutputDecoder()
                    let reader = pipe.fileHandleForReading

                    while true {
                        let data = reader.availableData
                        if data.isEmpty { break }

                        let lines = decoder.append(data)
                        if !lines.isEmpty {
                            let chunk = lines.joined(separator: "\n") + "\n"

                            DispatchQueue.main.async {
                                guard self.process === proc else { return }
                                self.handleOutput(chunk)
                            }
                        }
                    }

                    let finalLines = decoder.finish()

                    if !finalLines.isEmpty {
                        let chunk = finalLines.joined(separator: "\n") + "\n"

                        DispatchQueue.main.async {
                            guard self.process === proc else { return }
                            self.handleOutput(chunk)
                        }
                    }

                    try? reader.close()
                    proc.waitUntilExit()
                    finish(proc)
                }
            } catch {
                DispatchQueue.main.async {
                    self.progressTimer?.invalidate()
                    self.progressTimer = nil
                    self.isDownloading = false
                    self.process = nil
                    self.isStopping = false
                    self.progressStage = "Launch Failed"
                    self.logText = "ERROR: failed to launch tiddl: \(error.localizedDescription)\n\nThe embedded audio engine could not start. Check the application installation.\n"
                }
            }
        }
    }

    func stopCurrentTask() {
        if isDownloading {
            guard !isStopping else { return }

            isStopping = true
            progressStage = "Stopping..."
            logText += "\n--- cancellation requested ---\n"

            progressTimer?.invalidate()
            progressTimer = nil

            // CANCELLATION_FALLBACK_V1
            if let process = process, process.isRunning {
                process.terminate()

                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                    guard let self = self,
                          self.isStopping,
                          self.process === process,
                          process.isRunning else { return }

                    self.logText += "\n--- forcing process termination ---\n"
                    _ = Darwin.kill(process.processIdentifier, SIGKILL)
                }
            }
        }

        if isAuthenticating {
            authProcess?.terminate()
            progressTimer?.invalidate()
            progressTimer = nil
            isAuthenticating = false
            progressStage = "Authentication Cancelled"
            logText += "\n--- authentication cancelled by user ---\n"
            try? authStdinPipe?.fileHandleForWriting.close()
            authStdinPipe = nil
            authProcess = nil
        }
    }

    private func startProgressSimulation(maxProgress: Double) {
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self = self, self.isDownloading || self.isAuthenticating || self.isLoggingOut else { return }
            if !self.receivedExplicitProgress && self.progress < maxProgress {
                self.progress += (maxProgress - self.progress) * 0.035
            }
        }
    }

    @MainActor
    private func handleOutput(_ chunk: String) {
        var clean = Self.stripANSI(chunk)

        if isDownloading {
            speedBuffer += clean
            var output = ""

            while let newline = speedBuffer.firstIndex(of: "\n") {
                let raw = String(speedBuffer[..<newline])
                speedBuffer.removeSubrange(...newline)
                let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)

                if line.hasPrefix("WALID_PROGRESS:") {
                    if let event = QueueProgress.parse(line),
                       event.total == expectedQueueTotal,
                       queueProgress.map({
                           $0.total == event.total &&
                           event.processed >= $0.processed &&
                           event.completed >= $0.completed &&
                           event.failed >= $0.failed
                       }) ?? true {
                        queueProgress = event
                        progress = event.fraction
                        receivedExplicitProgress = true
                        if !isStopping {
                            progressStage = event.summary
                        }
                    }
                } else if line.hasPrefix("WALID_TASK:") {
                    let json = String(line.dropFirst("WALID_TASK:".count))
                    if let data = json.data(using: .utf8),
                       let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let resource = event["resource"] as? String,
                       let rawStatus = event["status"] as? String,
                       let status = DownloadTaskStatus(rawValue: rawStatus),
                       let taskID = queueTaskIDsByResource[resource] {

                        if status == .downloading,
                           let title = event["title"] as? String {
                            currentTrackTitle = title
                            progressStage = "Downloading: " + title
                        }
                        let path = event["path"] as? String
                        let error = event["error"] as? String

                        DownloadQueueController.shared.updateTask(
                            id: taskID,
                            status: status,
                            progress: status == .completed ? 1.0 : 0.0,
                            errorMessage: error,
                            outputPath: path,
                            retryable: status == .failed
                        )
                    }
                } else if line.hasPrefix("WALID_SPEED:"),
                   let speed = Double(line.dropFirst(12)),
                   speed.isFinite, speed >= 0 {
                    speedBPS = speed
                    speedTime = Date()
                } else {
                    output += raw + "\n"
                }
            }

            if speedBuffer.count > 65536 {
                output += speedBuffer
                speedBuffer = ""
            }

            clean = output
        }

        // BOUNDED_DOWNLOAD_LOG_V1
        if !clean.isEmpty {
            if isDownloading {
                let combined = logText + clean
                let limit = 64_000

                if combined.count > limit {
                    let tail = String(combined.suffix(limit))
                    logText = "[Older log entries trimmed]\n" + tail
                } else {
                    logText = combined
                }
            } else {
                logText += clean
            }
        }

        if !isDownloading, let regex = try? NSRegularExpression(pattern: #"(\d{1,3})%"#) {
            let ns = clean as NSString
            let matches = regex.matches(in: clean, range: NSRange(location: 0, length: ns.length))
            for m in matches {
                if let r = Range(m.range(at: 1), in: clean), let pct = Double(clean[r]) {
                    receivedExplicitProgress = true
                    let normalized = min(max(pct / 100.0, 0.0), 0.99)
                    progress = max(progress, normalized)
                    progressStage = "Downloading audio · \(Int(pct))%"
                }
            }
        }

        let lines = clean.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if let last = lines.last, !receivedExplicitProgress, !isStopping {
            let lower = last.lowercased()
            if lower.contains("download") || lower.contains("track") || lower.contains("album") || lower.contains("fetch") {
                let clipped = last.count > 42 ? String(last.prefix(42)) + "…" : last
                progressStage = clipped
            }
        }
    }

    private static func stripANSI(_ text: String) -> String {
        return text.replacingOccurrences(of: "\u{001B}\\[[0-9;]*[a-zA-Z]", with: "", options: .regularExpression)
    }

    private static func shellQuote(_ s: String) -> String {
        return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }



    @Published var tiddlVersion: String = "Detecting..."

    @MainActor
    func refreshTiddlVersion() async {
        do {
            let version = try await fetchCurrentTiddlVersion()
            tiddlVersion = "v" + version
        } catch {
            tiddlVersion = "Unavailable"
        }
    }



    nonisolated private static func activeFFmpegBin() -> URL {
        let fm = FileManager.default

        let root = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support")
            .appendingPathComponent("WalidsMusicDownloader/ffmpeg")

        for pointer in ["active-version", "previous-version"] {
            guard let raw = try? String(
                contentsOf: root.appendingPathComponent(pointer),
                encoding: .utf8
            ) else { continue }

            let version = raw.trimmingCharacters(
                in: .whitespacesAndNewlines
            )

            guard version.range(
                of: #"^[0-9]+(\.[0-9]+)+$"#,
                options: .regularExpression
            ) != nil else { continue }

            let bin = root
                .appendingPathComponent("versions")
                .appendingPathComponent(version)
                .appendingPathComponent("bin")

            if fm.isExecutableFile(
                atPath: bin.appendingPathComponent("ffmpeg").path
            ),
               fm.isExecutableFile(
                atPath: bin.appendingPathComponent("ffprobe").path
            ) {
                return bin
            }
        }

        return Bundle.main.bundleURL
            .appendingPathComponent("Contents/Resources/bin")
    }

    @Published var ffmpegVersion: String = "Detecting..."

    @MainActor
    func refreshFFmpegVersion() async {
        let version = await Task.detached {
            let binary = Self.activeFFmpegBin()
                .appendingPathComponent("ffmpeg")

            let proc = Process()
            proc.executableURL = binary
            proc.arguments = ["-version"]

            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe

            do {
                try proc.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()

                guard proc.terminationStatus == 0,
                      let output = String(data: data, encoding: .utf8),
                      let line = output.split(separator: "\n").first else {
                    return "Unavailable"
                }

                let parts = line.split(separator: " ")
                guard parts.count >= 3 else {
                    return "Unavailable"
                }

                return "v" + String(parts[2])
            } catch {
                return "Unavailable"
            }
        }.value

        ffmpegVersion = version
    }

    // MARK: - Update Checker


    private var pendingTiddlTag: String?
    private var pendingFFmpegVersion: String?

    private func fetchLatestFFmpegVersion() async throws -> String {
        let url = URL(string: "https://ffmpeg.org/download.html")!
        var request = URLRequest(url: url)
        request.timeoutInterval = 20

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              let html = String(data: data, encoding: .utf8) else {
            throw NSError(domain: "FFmpegUpdate", code: 1,
                userInfo: [NSLocalizedDescriptionKey:
                    "Unable to retrieve FFmpeg releases."])
        }

        let regex = try NSRegularExpression(
            pattern: #"ffmpeg-([0-9]+(?:\.[0-9]+)+)\.tar\.xz"#
        )

        let matches = regex.matches(
            in: html,
            range: NSRange(html.startIndex..., in: html)
        )

        let versions = matches.compactMap { match -> String? in
            guard let range = Range(match.range(at: 1), in: html)
            else { return nil }
            return String(html[range])
        }

        guard let latest = versions.max(by: {
            $0.compare($1, options: .numeric) == .orderedAscending
        }) else {
            throw NSError(domain: "FFmpegUpdate", code: 2,
                userInfo: [NSLocalizedDescriptionKey:
                    "No stable FFmpeg release found."])
        }

        return latest
    }


    private let updateInterval: TimeInterval = 30 * 24 * 60 * 60
    private let lastUpdateCheckKey = "lastSuccessfulEngineUpdateCheck"
    private var lastAutomaticAttempt: Date?

    @MainActor
    func checkMonthlyUpdatesIfNeeded() {
        guard enginesReady, !isValidatingEngines else { return }
        guard !isCheckingForUpdates,
              !isUpdating,
              !isDownloading,
              !isAuthenticating,
              !isLoggingOut,
              updateState == nil else { return }

        let now = Date()

        if let last = UserDefaults.standard.object(
            forKey: lastUpdateCheckKey
        ) as? Date,
           now.timeIntervalSince(last) < updateInterval {
            return
        }

        // Avoid repeatedly contacting servers after a failed check.
        if let attempt = lastAutomaticAttempt,
           now.timeIntervalSince(attempt) < 3600 {
            return
        }

        lastAutomaticAttempt = now
        // AUTOMATIC_UPDATES_DISABLED_V1
        return
    }

    @MainActor
    func checkForUpdates(manual: Bool) {
        // CATALOG_UPDATE_PROTECTION_V1
        guard !showCatalog else {
            return
        }

        guard enginesReady, !isValidatingEngines else { return }
        guard !isCheckingForUpdates,
              !isUpdating,
              !isDownloading,
              !isAuthenticating,
              !isLoggingOut else { return }

        isCheckingForUpdates = true
        repairAvailable = false
        pendingTiddlTag = nil
        pendingFFmpegVersion = nil

        Task {
            defer { isCheckingForUpdates = false }

            await refreshTiddlVersion()
            await refreshFFmpegVersion()

            var tiddlInfo = "tiddl\nInstalled: \(tiddlVersion)"
            var ffmpegInfo = "FFmpeg\nInstalled: \(ffmpegVersion)"
            var failed = false

            do {
                let current = try await fetchCurrentTiddlVersion()
                let tag = try await fetchLatestReleaseTag()
                let latest = normalizeVersion(tag)

                tiddlInfo += "\nLatest: v\(latest)"

                if compareVersions(latest, current) {
                    pendingTiddlTag = tag
                    tiddlInfo += "\nUpdate available"
                } else if latest == current &&
                          Self.engineNeedsRepair("tiddl") {
                    pendingTiddlTag = tag
                    repairAvailable = true
                    tiddlInfo += "\nRepair available"
                } else {
                    tiddlInfo += "\nUp to date"
                }
            } catch {
                failed = true
                tiddlInfo += "\nLatest: Unavailable\nCheck failed"
            }

            do {
                let current = normalizeVersion(ffmpegVersion)
                let latest = try await fetchLatestFFmpegVersion()

                ffmpegInfo += "\nLatest: v\(latest)"

                guard current.range(
                    of: #"^[0-9]+(\.[0-9]+)+$"#,
                    options: .regularExpression
                ) != nil else {
                    throw NSError(domain: "FFmpegUpdate", code: 3)
                }

                if compareVersions(latest, current) {
                    pendingFFmpegVersion = latest
                    ffmpegInfo += "\nUpdate available"
                } else if latest == current &&
                          Self.engineNeedsRepair("ffmpeg") {
                    pendingFFmpegVersion = latest
                    repairAvailable = true
                    ffmpegInfo += "\nRepair available"
                } else {
                    ffmpegInfo += "\nUp to date"
                }
            } catch {
                failed = true
                ffmpegInfo += "\nCheck failed"
            }


            if !failed {
                UserDefaults.standard.set(
                    Date(),
                    forKey: lastUpdateCheckKey
                )
            }

            let available = pendingTiddlTag != nil ||
                            pendingFFmpegVersion != nil

            var message = tiddlInfo + "\n\n" + ffmpegInfo

            if available {
                message += repairAvailable
                    ? "\n\nInstall available updates and repairs?"
                    : "\n\nInstall available updates?"
            } else if failed {
                message += "\n\nSome checks could not be completed."
            }

            if manual || available {
                updateState = .combined(
                    message: message,
                    available: available
                )
            }
        }
    }



    @MainActor
    func performCombinedUpdate() {
        guard enginesReady, !isValidatingEngines else { return }
        guard !isUpdating,
              !isCheckingForUpdates,
              !isDownloading,
              !isAuthenticating,
              !isLoggingOut else { return }

        let tiddlTag = pendingTiddlTag
        let ffmpegTarget = pendingFFmpegVersion

        guard tiddlTag != nil || ffmpegTarget != nil
        else { return }

        updateStartedAt = Date()
        updateStep = -1
        updateEngine = ""
        updateStage = "Preparing updates…"
        isUpdating = true
        updateState = nil

        Task {
            var completed: [String] = []
            var currentEngine = ""
            var previousVersion = ""
            var targetVersion = ""
            var engineStarted = Date()

            do {
                if let version = ffmpegTarget {
                    currentEngine = "FFmpeg"
                    updateEngine = "FFmpeg"
                    updateStep = -1
                    previousVersion = ffmpegVersion
                    targetVersion = "v" + version
                    engineStarted = Date()
                    updateStage = "Installing FFmpeg v\(version)…"
                    try await installFFmpegUpdate(version)
                    completed.append("FFmpeg v\(version)")
                    await refreshFFmpegVersion()

                    let wasRepair = Self.engineNeedsRepair("ffmpeg")
                    try Self.clearEngineRepair("ffmpeg")

                    recordEngineUpdate(
                        engine: currentEngine,
                        previous: previousVersion,
                        target: targetVersion,
                        started: engineStarted,
                        success: true,
                        detail: wasRepair ? "Repaired, verified and activated" : "Verified and activated"
                    )

                    currentEngine = ""
                }

                if let tag = tiddlTag {
                    let latest = normalizeVersion(tag)

                    currentEngine = "tiddl"
                    updateEngine = "tiddl"
                    updateStep = -1
                    previousVersion = tiddlVersion
                    targetVersion = "v" + latest
                    engineStarted = Date()
                    updateStage = "Installing tiddl v\(latest)…"
                    updateStep = -1
                    try await installTiddlUpdate(latest)

                    let installed = try await fetchCurrentTiddlVersion()

                    guard installed == latest else {
                        throw NSError(
                            domain: "UpdateChecker",
                            code: 10,
                            userInfo: [NSLocalizedDescriptionKey:
                                "tiddl version verification failed."]
                        )
                    }

                    completed.append("tiddl v\(installed)")
                    await refreshTiddlVersion()

                    let wasRepair = Self.engineNeedsRepair("tiddl")
                    try Self.clearEngineRepair("tiddl")

                    recordEngineUpdate(
                        engine: currentEngine,
                        previous: previousVersion,
                        target: targetVersion,
                        started: engineStarted,
                        success: true,
                        detail: wasRepair ? "Repaired and version verified" : "Installed and version verified"
                    )

                    currentEngine = ""
                }

                pendingTiddlTag = nil
                pendingFFmpegVersion = nil
                updateStage = "Update completed. Restarting…"

                try? await Task.sleep(nanoseconds: 900_000_000)

                restartApp()
                isUpdating = false

            } catch {
                if !currentEngine.isEmpty {
                    recordEngineUpdate(
                        engine: currentEngine,
                        previous: previousVersion,
                        target: targetVersion,
                        started: engineStarted,
                        success: false,
                        detail: String(
                            error.localizedDescription.prefix(2000)
                        )
                    )
                }

                isUpdating = false

                await refreshTiddlVersion()
                await refreshFFmpegVersion()

                let installed = completed.isEmpty
                    ? ""
                    : "\n\nSuccessfully installed: " +
                      completed.joined(separator: ", ")

                updateState = .error(
                    error.localizedDescription + installed
                )
            }
        }
    }

    @MainActor
    private func installFFmpegUpdate(_ version: String) async throws {
        guard version.range(
            of: #"^[0-9]+(\.[0-9]+)+$"#,
            options: .regularExpression
        ) != nil else {
            throw NSError(domain: "FFmpegUpdate", code: 10)
        }

        let script = Bundle.main.bundleURL
            .appendingPathComponent(
                "Contents/Resources/updater/update-ffmpeg.sh"
            )


        let report: @MainActor @Sendable (Int, String) -> Void = {
            [weak self] step, message in
            self?.reportFFmpegStage(step, message)
        }

        try await Task.detached(priority: .utility) {

            let fm = FileManager.default

            let root = fm.homeDirectoryForCurrentUser
                .appendingPathComponent(
                    "Library/Application Support/WalidsMusicDownloader/ffmpeg"
                )

            let destination = root
                .appendingPathComponent("versions")
                .appendingPathComponent(version)

            let bin = destination.appendingPathComponent("bin")

            if !fm.fileExists(atPath: destination.path) {
                let proc = Process()
                proc.executableURL = Self.embeddedTiddlPython()
                proc.arguments = [
                    "-I", "-B",
                    script.deletingLastPathComponent()
                        .appendingPathComponent("installer-lock.py").path,
                    "ffmpeg",
                    "/bin/bash", script.path, version
                ]

                let pipe = Pipe()
                proc.standardOutput = pipe
                proc.standardError = pipe


                let logDirectory = root.appendingPathComponent("logs")

                try fm.createDirectory(
                    at: logDirectory,
                    withIntermediateDirectories: true
                )

                let logURL = logDirectory.appendingPathComponent(
                    "ffmpeg-\(version)-\(Int(Date().timeIntervalSince1970)).log"
                )

                try Data().write(to: logURL)
                let log = try FileHandle(forWritingTo: logURL)
                defer { try? log.close() }

                let stages: [(String, Int, String)] = [
                    ("=== Downloading", 0, "Downloading official release…"),
                    ("=== Verifying official signature", 1, "Verifying digital signature…"),
                    ("=== Extracting", 2, "Extracting verified source…"),
                    ("=== Configuring", 3, "Configuring Apple Silicon build…"),
                    ("=== Compiling", 4, "Compiling FFmpeg…"),
                    ("=== Verifying installed version", 5, "Verifying compiled binaries…"),
                    ("=== Verifying dependencies", 5, "Checking dependencies…"),
                    ("=== Testing HTTPS", 5, "Testing HTTPS support…"),
                    ("=== Testing audio", 5, "Testing audio conversion…"),
                    ("=== Signing", 6, "Signing binaries…"),
                    ("=== Staging", 6, "Installing verified binaries…")
                ]

                await report(0, "Starting FFmpeg installer…")

                try proc.run()

                var pending = Data()
                var data = Data()

                while true {
                    let chunk = pipe.fileHandleForReading.availableData

                    if chunk.isEmpty { break }

                    try? log.write(contentsOf: chunk)

                    data.append(chunk)

                    if data.count > 32768 {
                        data = Data(data.suffix(32768))
                    }

                    pending.append(chunk)

                    while let newline = pending.firstIndex(of: 10) {
                        let line = String(
                            decoding: pending[..<newline],
                            as: UTF8.self
                        )

                        pending.removeSubrange(...newline)

                        for (prefix, step, message) in stages {
                            if line.hasPrefix(prefix) {
                                await report(step, message)
                                break
                            }
                        }
                    }

                    if pending.count > 65536 {
                        pending = Data(pending.suffix(65536))
                    }
                }

                proc.waitUntilExit()


                guard proc.terminationStatus == 0 else {
                    let output = String(data: data, encoding: .utf8) ?? ""
                    throw NSError(
                        domain: "FFmpegUpdate",
                        code: Int(proc.terminationStatus),
                        userInfo: [NSLocalizedDescriptionKey:
                            String(output.suffix(2500))]
                    )
                }
            }


            await report(7, "Validating and activating FFmpeg…")

            let marker = try String(
                contentsOf: destination.appendingPathComponent("version.txt"),
                encoding: .utf8
            ).trimmingCharacters(in: .whitespacesAndNewlines)

            guard marker == version,
                  Self.validateFFmpegEngine(
                    bin: bin,
                    expectedVersion: version
                  ) else {
                throw NSError(
                    domain: "FFmpegUpdate",
                    code: 11,
                    userInfo: [NSLocalizedDescriptionKey:
                        "FFmpeg health verification failed or timed out."]
                )
            }

            // Preserve the previous installation before activation.
            let activePointer = root.appendingPathComponent(
                "active-version"
            )

            if let raw = try? String(
                contentsOf: activePointer,
                encoding: .utf8
            ) {
                let previous = raw.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

                if previous != version,
                   previous.range(
                       of: #"^[0-9]+(\.[0-9]+)+$"#,
                       options: .regularExpression
                   ) != nil {

                    let previousBin = root
                        .appendingPathComponent("versions")
                        .appendingPathComponent(previous)
                        .appendingPathComponent("bin")

                    if fm.isExecutableFile(
                        atPath: previousBin
                            .appendingPathComponent("ffmpeg").path
                    ),
                       fm.isExecutableFile(
                        atPath: previousBin
                            .appendingPathComponent("ffprobe").path
                    ) {
                        try (previous + "\n").write(
                            to: root.appendingPathComponent(
                                "previous-version"
                            ),
                            atomically: true,
                            encoding: .utf8
                        )
                    }
                }
            }

            // Activate only after both binaries pass verification.
            try (version + "\n").write(
                to: root.appendingPathComponent("active-version"),
                atomically: true,
                encoding: .utf8
            )

            await report(8, "FFmpeg successfully activated.")
        }.value
    }

    @MainActor
    private func installTiddlUpdate(_ version: String) async throws {
        guard version.range(
            of: #"^[0-9]+(\.[0-9]+)+$"#,
            options: .regularExpression
        ) != nil else {
            throw NSError(domain: "TiddlUpdate", code: 10)
        }

        let script = Bundle.main.bundleURL
            .appendingPathComponent(
                "Contents/Resources/updater/update-tiddl.sh"
            )

        let python = Self.embeddedTiddlPython()

        let report: @MainActor @Sendable (Int, String) -> Void = {
            [weak self] step, message in
            self?.updateStep = step
            self?.updateStage = message
        }

        try await Task.detached(priority: .utility) {
            let fm = FileManager.default
            let root = Self.tiddlRoot()

            let destination = root
                .appendingPathComponent("versions")
                .appendingPathComponent(version)

            let packages = destination
                .appendingPathComponent("packages")

            let logs = root.appendingPathComponent("logs")

            try fm.createDirectory(
                at: logs,
                withIntermediateDirectories: true
            )

            let logURL = logs.appendingPathComponent(
                "tiddl-\(version)-\(UUID().uuidString).log"
            )

            try Data().write(to: logURL)

            let log = try FileHandle(forWritingTo: logURL)
            defer { try? log.close() }

            if !fm.fileExists(atPath: destination.path) {
                let proc = Process()
                proc.executableURL = python
                proc.arguments = [
                    "-I", "-B",
                    script.deletingLastPathComponent()
                        .appendingPathComponent("installer-lock.py").path,
                    "tiddl",
                    "/bin/bash", script.path, version, python.path
                ]

                let pipe = Pipe()
                proc.standardOutput = pipe
                proc.standardError = pipe

                let stages: [(String, Int, String)] = [
                    ("=== Installing", 0, "Downloading and installing tiddl…"),
                    ("=== Verifying isolated", 3, "Verifying isolated dependencies…"),
                    ("=== Testing CLI", 5, "Testing tiddl commands…"),
                    ("=== Verifying native", 6, "Verifying native libraries…"),
                    ("=== Staging", 6, "Staging verified engine…")
                ]

                await report(0, "Starting tiddl installer…")

                try proc.run()

                var pending = Data()
                var tail = Data()

                while true {
                    let chunk = pipe.fileHandleForReading.availableData

                    if chunk.isEmpty { break }

                    try? log.write(contentsOf: chunk)

                    tail.append(chunk)

                    if tail.count > 32768 {
                        tail = Data(tail.suffix(32768))
                    }

                    pending.append(chunk)

                    while let newline = pending.firstIndex(of: 10) {
                        let line = String(
                            decoding: pending[..<newline],
                            as: UTF8.self
                        )

                        pending.removeSubrange(...newline)

                        for (prefix, step, message) in stages {
                            if line.hasPrefix(prefix) {
                                await report(step, message)
                                break
                            }
                        }
                    }

                    if pending.count > 65536 {
                        pending = Data(pending.suffix(65536))
                    }
                }

                proc.waitUntilExit()

                guard proc.terminationStatus == 0 else {
                    throw NSError(
                        domain: "TiddlUpdate",
                        code: Int(proc.terminationStatus),
                        userInfo: [NSLocalizedDescriptionKey:
                            String(String(decoding: tail, as: UTF8.self).suffix(2500))]
                    )
                }
            }

            await report(7, "Validating tiddl before activation…")

            let marker = try String(
                contentsOf: destination.appendingPathComponent("version.txt"),
                encoding: .utf8
            ).trimmingCharacters(in: .whitespacesAndNewlines)

            guard marker == version else {
                throw NSError(
                    domain: "TiddlUpdate",
                    code: 11,
                    userInfo: [NSLocalizedDescriptionKey:
                        "Installed version marker is invalid."]
                )
            }

            guard Self.validateTiddlEngine(
                packages: packages,
                expectedVersion: version
            ) else {
                try? log.write(contentsOf:
                    Data("ERROR: Engine health verification failed or timed out.\n".utf8)
                )

                throw NSError(
                    domain: "TiddlUpdate",
                    code: 12,
                    userInfo: [NSLocalizedDescriptionKey:
                        "tiddl health verification failed or timed out."]
                )
            }

            try? log.write(contentsOf:
                Data("PASS: Timeout-protected engine verification\n".utf8)
            )

            if let previousPackages = Self.activeTiddlPackages() {
                let previous = previousPackages
                    .deletingLastPathComponent()
                    .lastPathComponent

                if previous != version {
                    try (previous + "\n").write(
                        to: root.appendingPathComponent("previous-version"),
                        atomically: true,
                        encoding: .utf8
                    )
                }
            }

            try (version + "\n").write(
                to: root.appendingPathComponent("active-version"),
                atomically: true,
                encoding: .utf8
            )

            try? log.write(contentsOf:
                Data("\nSUCCESS: tiddl \(version) activated\n".utf8)
            )

            await report(8, "tiddl successfully activated.")
        }.value
    }

    @MainActor
    func performUpdate() {
        performCombinedUpdate()
    }

    private func normalizeVersion(_ version: String) -> String {
        version.hasPrefix("v")
            ? String(version.dropFirst())
            : version
    }

    private func fetchLatestReleaseTag() async throws -> String {
        let url = URL(string: "https://pypi.org/pypi/tiddl/json")!

        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue(
            "application/json",
            forHTTPHeaderField: "Accept"
        )

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse,
              http.statusCode == 200 else {
            throw NSError(
                domain: "UpdateChecker",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey:
                    "PyPI release request failed."]
            )
        }

        let json = try JSONSerialization.jsonObject(with: data)
            as? [String: Any]

        guard let info = json?["info"] as? [String: Any],
              let version = info["version"] as? String,
              version.range(
                  of: #"^[0-9]+(\.[0-9]+)+$"#,
                  options: .regularExpression
              ) != nil,
              let files = json?["urls"] as? [[String: Any]],
              files.contains(where: {
                  ($0["packagetype"] as? String) == "bdist_wheel"
                  && ($0["yanked"] as? Bool) == false
              }) else {
            throw NSError(
                domain: "UpdateChecker",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey:
                    "No supported stable tiddl wheel release found."]
            )
        }

        return version
    }

    private func fetchCurrentTiddlVersion() async throws -> String {
        try await Task.detached(priority: .utility) {
            let proc = Process()

            proc.executableURL = Self.embeddedTiddlPython()

            proc.arguments = Self.tiddlPythonArguments(
                code: "import importlib.metadata; print(importlib.metadata.version('tiddl'))"
            )

            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe

            try proc.run()

            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()

            let version = String(decoding: data, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard proc.terminationStatus == 0,
                  version.range(
                    of: #"^[0-9]+(\.[0-9]+)+$"#,
                    options: .regularExpression
                  ) != nil else {
                throw NSError(
                    domain: "EmbeddedTiddl",
                    code: 1,
                    userInfo: [
                        NSLocalizedDescriptionKey:
                            "Embedded tiddl version detection failed."
                    ]
                )
            }

            return version
        }.value
    }



    private func compareVersions(_ latest: String, _ current: String) -> Bool {
        latest.compare(current, options: .numeric) == .orderedDescending
    }

    @MainActor
    private func restartApp() {
        // LAUNCHD_RESTART_V1

        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(
                "Library/Application Support/WalidsMusicDownloader"
            )

        let log = root.appendingPathComponent("restart.log")
        let label = "com.walid.musicdownloader.restart."
            + UUID().uuidString

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/launchctl")

        task.arguments = [
            "submit",
            "-l", label,
            "-o", log.path,
            "-e", log.path,
            "--",
            "/bin/sh", "-c",
            """
            echo "=== Restart requested: $(/bin/date) ==="

            count=0

            while /bin/kill -0 "$1" 2>/dev/null; do
                if [ "$count" -ge 150 ]; then
                    echo "ERROR: Previous application did not terminate"
                    /bin/launchctl remove "$3"
                    exit 1
                fi

                count=$((count + 1))
                /bin/sleep 0.2
            done

            echo "Previous application terminated"

            /bin/sleep 1

            /usr/bin/open -n "$2"
            result=$?

            echo "Launch exit code: $result"
            echo "=== Restart finished: $(/bin/date) ==="

            /bin/launchctl remove "$3"
            exit "$result"
            """,
            "walids-restart",
            String(ProcessInfo.processInfo.processIdentifier),
            Bundle.main.bundlePath,
            label
        ]

        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice

        do {
            try FileManager.default.createDirectory(
                at: root,
                withIntermediateDirectories: true
            )

            try task.run()
            task.waitUntilExit()

            guard task.terminationStatus == 0 else {
                throw NSError(
                    domain: "ApplicationRestart",
                    code: Int(task.terminationStatus)
                )
            }

            NSApp.terminate(nil)

        } catch {
            updateState = .error(
                "Update installed successfully, but automatic restart could not be scheduled. Please reopen the application manually."
            )
        }
    }
}
