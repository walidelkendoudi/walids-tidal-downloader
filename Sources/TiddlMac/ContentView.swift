import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: 1.0
        )
    }
}

struct ContentView: View {
    @StateObject private var vm = DownloadViewModel()
    @StateObject private var catalogWindow = CatalogWindowController()
private let bg           = Color(hex: 0x141416)
    private let card         = Color(hex: 0x18181B)
    private let cardBorder   = Color(hex: 0x2A2A30)
    private let btnDark      = Color(hex: 0x1E1E22)
    private let orange       = Color(hex: 0xD45B26)
    private let orangeBright = Color(hex: 0xE86A33)
    private let green        = Color(hex: 0x34C759)
    private let textPrimary  = Color(hex: 0xF2F2F5)
    private let textMuted    = Color(hex: 0x8E8E96)

    private var isAuthBusy: Bool { vm.isAuthenticating || vm.isLoggingOut }
    private var isBusy: Bool { vm.isDownloading || isAuthBusy }

    // LIVE_CATALOG_DOWNLOAD_STATE_V1
    private var catalogDownloadsAllowed: Bool {
        vm.enginesReady &&
        vm.isAuthenticated &&
        !vm.isDownloading &&
        !vm.isAuthenticating &&
        !vm.isLoggingOut &&
        !vm.isUpdating &&
        !vm.isCheckingForUpdates &&
        !vm.isValidatingEngines
    }

    var body: some View {
        ZStack {
            bg.ignoresSafeArea()

            VStack(spacing: 8) {
                headerBar
                heroCard
                urlInputRow
                settingsCard
                progressCard
                primaryCTA
                secondaryButtonsRow

                if vm.showLogs {
                    logsConsole
                } else {
                    Spacer(minLength: 0)
                }

                footerBar
            }

            .disabled(vm.isUpdating || vm.isCheckingForUpdates)
            // ROOT_LAYOUT_PADDING_V1
            .padding(EdgeInsets(
                top: 28,
                leading: 20,
                bottom: 12,
                trailing: 20
            ))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }

.task {
            await vm.initializeEngines()
            // Automatic update checks disabled.
        }

        .overlay {
            if vm.isUpdating || vm.isCheckingForUpdates {
                ZStack {
                    Color.black.opacity(0.65)
                        .ignoresSafeArea()
                    updateLoadingPanel
                }
            }
        }
        .alert(item: $vm.updateState) { state in
            switch state {

            case .combined(let message, let available):
                if available {
                    return Alert(
                        title: Text(vm.repairAvailable ? "Engine Maintenance" : "Updates Available"),
                        message: Text(message),
                        primaryButton: .default(Text(vm.repairAvailable ? "Install / Repair" : "Update All")) {
                            vm.performCombinedUpdate()
                        },
                        secondaryButton: .cancel(Text("Later"))
                    )
                } else {
                    return Alert(
                        title: Text("Engine Update Status"),
                        message: Text(message),
                        dismissButton: .default(Text("OK"))
                    )
                }
            case .upToDate(let version):
                return Alert(
                    title: Text("You're up to date"),
                    message: Text("tiddl \(version) is the latest version."),
                    dismissButton: .default(Text("OK"))
                )
            case .updateAvailable(let current, let latest):
                return Alert(
                    title: Text("Update Available"),
                    message: Text("A new version of tiddl is available: \(latest) (current: \(current)). Would you like to update now?"),
                    primaryButton: .default(Text("Update Now")) {
                        vm.performUpdate()
                    },
                    secondaryButton: .cancel()
                )
            case .error(let message):
                return Alert(
                    title: Text("Update Check Failed"),
                    message: Text(message),
                    dismissButton: .default(Text("OK"))
                )
            }
        }
        .task {
            // Automatic update checks disabled.

            while !Task.isCancelled {
                do {
                    try await Task.sleep(
                        nanoseconds: 60_000_000_000
                    )
                } catch {
                    break
                }

                // Automatic update checks disabled.
            }
        }
        .onChange(of: catalogDownloadsAllowed) { _, allowed in
            catalogWindow.downloadState.setAllowed(allowed)
        }
        // INDEPENDENT_SEARCH_WINDOW_V1
        .onChange(of: vm.showCatalog) { _, visible in
            if visible {
                catalogWindow.downloadState.setAllowed(
                    catalogDownloadsAllowed
                )
                catalogWindow.present(
                    initialQuery: vm.catalogQuery,
                    initialCollection: vm.catalogResource,
                    request: { query in
                        try await DownloadViewModel.requestCatalog(query)
                    },
                    onDownload: { tracks in
                        // KEEP_SEARCH_WINDOW_OPEN_V1
                        guard catalogDownloadsAllowed else { return }
                        vm.startDownload(items: tracks)
                        catalogWindow.downloadState.setAllowed(
                            catalogDownloadsAllowed
                        )
                    },
                    onClose: {
                        vm.showCatalog = false
                    }
                )
            } else {
                catalogWindow.close()
            }
        }
        .alert(
            "Invalid Input",
            isPresented: Binding(
                get: { vm.catalogInputError != nil },
                set: { visible in
                    if !visible {
                        vm.catalogInputError = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {
                vm.catalogInputError = nil
            }
        } message: {
            Text(vm.catalogInputError ?? "")
        }
        .sheet(isPresented: $vm.showHelpSheet) {
            helpSheet
        }
        .sheet(isPresented: $vm.showUpdateHistory) {
            updateHistorySheet
        }
    }


    // MARK: - Engine Update Loading Panel

    private var updateLoadingPanel: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                Image(systemName: vm.isUpdating
                    ? "arrow.down.circle.fill"
                    : "arrow.triangle.2.circlepath")
                    .font(.system(size: 30))
                    .foregroundStyle(orangeBright)

                VStack(alignment: .leading, spacing: 5) {
                    Text(vm.isUpdating
                        ? (vm.updateEngine.isEmpty ? "Updating Audio Engines" : "Updating " + vm.updateEngine)
                        : "Checking for Updates")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(textPrimary)

                    Text("Walid's Tidal Downloader")
                        .font(.system(size: 11))
                        .foregroundStyle(textMuted)
                }
            }

            Divider()

            Text(vm.isUpdating
                ? vm.updateStage
                : "Checking tiddl and FFmpeg releases…")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(textPrimary)


            if vm.isUpdating && vm.updateStep >= 0 {
                let stages = vm.updateEngine == "tiddl"
                    ? [
                        "Download and install packages",
                        "Resolve dependencies",
                        "Prepare isolated environment",
                        "Verify isolated dependencies",
                        "Prepare CLI validation",
                        "Test CLI commands",
                        "Verify libraries and stage",
                        "Validate and activate engine"
                    ]
                    : [
                        "Download release",
                        "Verify signature",
                        "Prepare source",
                        "Configure build",
                        "Compile FFmpeg",
                        "Verify and test",
                        "Sign and install",
                        "Activate engine"
                    ]

                VStack(alignment: .leading, spacing: 9) {
                    ForEach(stages.indices, id: \.self) { index in
                        HStack(spacing: 9) {
                            Image(systemName:
                                vm.updateStep > index
                                ? "checkmark.circle.fill"
                                : vm.updateStep == index
                                    ? "arrow.triangle.2.circlepath"
                                    : "circle"
                            )
                            .foregroundStyle(
                                vm.updateStep > index
                                ? green
                                : vm.updateStep == index
                                    ? orangeBright
                                    : textMuted
                            )
                            .frame(width: 16)

                            Text(stages[index])
                                .font(.system(size: 11.5))
                                .foregroundStyle(
                                    vm.updateStep == index
                                    ? orangeBright
                                    : textPrimary
                                )

                            Spacer()
                        }
                    }
                }
            }

            TimelineView(.animation(minimumInterval: 1.0 / 15.0)) { timeline in
                GeometryReader { geometry in
                    let width = geometry.size.width
                    let segment = width * 0.32
                    let phase = timeline.date
                        .timeIntervalSinceReferenceDate
                        .truncatingRemainder(dividingBy: 1.8) / 1.8

                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(orangeBright.opacity(0.15))

                        Capsule()
                            .fill(orangeBright)
                            .frame(width: segment)
                            .offset(
                                x: CGFloat(phase) *
                                    (width + segment) - segment
                            )
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 6)
            }


            if vm.isUpdating {
                HStack {
                    Text("Elapsed time")
                    Spacer()
                    Text(vm.updateStartedAt, style: .timer)
                        .monospacedDigit()
                }
                .font(.system(size: 11))
                .foregroundStyle(textMuted)
            }

            Text(vm.isUpdating
                ? "Please keep the application open."
                : "Connecting to official release servers.")
                .font(.system(size: 11))
                .foregroundStyle(textMuted)

            Divider()

            HStack(spacing: 7) {
                Image(systemName: "checkmark.shield.fill")
                    .foregroundStyle(green)

                Text("Secure engine update")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(textMuted)

                Spacer()
            }
        }
        .padding(24)
        .frame(width: 400)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(cardBorder, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.5), radius: 30)
        .preferredColorScheme(.dark)
    }

    // MARK: - Header (no orange dot on W icon)

    private var headerBar: some View {
        HStack(spacing: 12) {
            Group {
                if let iconURL = Bundle.main.url(
                    forResource: "AppIcon",
                    withExtension: "png"
                ), let icon = NSImage(contentsOf: iconURL) {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: 42, height: 42)
                } else {
                    Text("W")
                        .font(.system(size: 18, weight: .black))
                        .foregroundStyle(textPrimary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(hex: 0x1F1F23))
                }
            }
            .frame(width: 38, height: 38)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color(hex: 0x323238), lineWidth: 1)
            )

            VStack(alignment: .leading, spacing: 1) {
                Text("Walid's Tidal Downloader")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(textPrimary)
                Text("tiddl \(vm.tiddlVersion) · FFmpeg \(vm.ffmpegVersion)")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(textMuted)
            }

            Spacer()
if vm.isAuthenticated && !isAuthBusy {
                HStack(spacing: 6) {
                    if isAuthBusy {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(orange)
                    } else {
                        Circle()
                            .fill(headerStatusColor)
                            .frame(width: 7, height: 7)
                    }
                    Text(headerStatusText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(vm.isAuthenticated && !isBusy ? green : textMuted)
                }

                Rectangle()
                    .fill(Color(hex: 0x2E2E34))
                    .frame(width: 1, height: 18)
            }

            authHeaderControl
        }
    }

    private var headerStatusText: String {
        if vm.isDownloading { return "Downloading Audio" }
        if vm.isAuthenticating { return "Authenticating…" }
        if vm.isLoggingOut { return "Logging Out…" }
        if vm.isAuthenticated { return "Logged In" }
        return "Not Logged In"
    }

    private var headerStatusColor: Color {
        if isBusy { return orange }
        if vm.isAuthenticated { return green }
        return Color(hex: 0x6E6E78)
    }

    @ViewBuilder
    private var authHeaderControl: some View {
        if isAuthBusy {
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.mini)
                    .tint(textPrimary)
                Text(vm.isLoggingOut ? "Logging Out…" : "Authenticating…")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(textPrimary)
            }
            .padding(.horizontal, 11)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(btnDark))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(cardBorder, lineWidth: 1))
        } else if vm.isAuthenticated {
            Button {
                vm.logoutTidal()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("Logout")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(textPrimary)
                .padding(.horizontal, 11)
                .frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(btnDark))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(cardBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(vm.isDownloading)
        } else {
            Button {
                vm.loginToTidal()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "person.crop.circle.badge.plus")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("Tidal Login")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(orange))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(vm.isDownloading)
        }
    }

    // MARK: - Hero Card (compact height)

    private var leftVisualCaption: String {
        if vm.isAuthenticating { return "Tidal Login" }
        if vm.isLoggingOut { return "Logging Out" }
        if vm.isDownloading { return vm.currentTrackTitle.isEmpty ? vm.progressStage : vm.currentTrackTitle }
        if vm.isAuthenticated { return "Ready to Download" }
        return "Tidal Offline"
    }

    private var heroStatusLabel: String {
        if vm.isAuthenticating { return "AUTHENTICATING TIDAL" }
        if vm.isLoggingOut { return "LOGGING OUT" }
        if vm.isDownloading { return "DOWNLOADING · " + vm.downloadSpeedText.uppercased() }
        if vm.isAuthenticated { return "READY" }
        return "NOT AUTHENTICATED"
    }

    // EMERALD_COMPLETION_THEME_V1
    private let completionGreen = Color(hex: 0x43B581)
    private let completionBackground = Color(hex: 0x183B2D)

    private var verifiedDownloadDone: Bool {
        return !isBusy && vm.progressStage == "Completed"
    }

    private var progressTint: Color {
        if verifiedDownloadDone {
            return completionGreen
        }

        if !isBusy {
            if vm.progressStage == "Completed with errors" ||
               vm.progressStage == "Incomplete" ||
               vm.progressStage == "Results unverified" {
                return Color(hex: 0xD5A04A)
            }

            if vm.progressStage == "Stopped" {
                return Color(hex: 0x777780)
            }
        }

        return orangeBright
    }

    // INDETERMINATE_DOWNLOAD_PROGRESS_V1

    private var hasUnknownDownloadProgress: Bool {
        vm.isDownloading && vm.queueProgress == nil
    }

    private var heroStatusValue: String {
        if vm.isStopping { return "Stopping" }
        if hasUnknownDownloadProgress { return vm.downloadSpeedText + " · Active" }
        if vm.isDownloading { return vm.downloadSpeedText + " · " + (vm.currentTrackTitle.isEmpty ? "Downloading" : vm.currentTrackTitle) }
        if vm.isAuthenticating { return "Authenticating" }
        if vm.isLoggingOut { return "Logging Out" }
        if verifiedDownloadDone { return "Done" }
        if hasFinalTaskStatus { return vm.progressStage }
        if vm.isAuthenticated { return "Idle" }
        return "Login Required"
    }

    private var heroCard: some View {
        HStack(spacing: 20) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: 0x1F1F25), Color(hex: 0x101014)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 168, height: 150)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.14), Color.white.opacity(0.03)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.2
                            )
                    )

                VStack(spacing: 8) {
                    PulsingDisc(
                        isActive: isBusy,
                        progress: verifiedDownloadDone
                            ? 1.0
                            : (isBusy ? vm.progress : nil),
                        color: verifiedDownloadDone
                            ? completionGreen
                            : orange,
                        isDone: verifiedDownloadDone
                    )

                    ModernWaveformVisualizer(isActive: isBusy)

                    Text(leftVisualCaption)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(Color.white.opacity(0.07)))
                        .overlay(Capsule().stroke(Color.white.opacity(0.08), lineWidth: 0.7))
                        .padding(.horizontal, 8)
                }
                .frame(width: 168, height: 150)
            }

            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(isBusy ? orange : (vm.isAuthenticated ? green : Color(hex: 0x6E6E78)))
                        .frame(width: 6.5, height: 6.5)
                    Text(heroStatusLabel)
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(1.15)
                        .foregroundStyle(textMuted)
                }

                metadataBlock(
                    label: "SOURCE",
                    value: vm.url.isEmpty ? "No link selected" : shortenedURL(vm.url)
                )

                HStack(alignment: .top, spacing: 22) {
                    metadataBlock(
                        label: "QUALITY",
                        value: vm.selectedQuality.label,
                        detail: vm.selectedQuality.detail
                    )
                    metadataBlock(
                        label: "SAVE LOCATION",
                        value: vm.abbreviatedOutputFolder
                    )
                }

                HStack(alignment: .top, spacing: 22) {
                    metadataBlock(label: "AUDIO ENGINE", value: "tiddl CLI + ffmpeg")
                    metadataBlock(label: "STATUS", value: heroStatusValue)
                }
            }
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(card))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(cardBorder, lineWidth: 1))
    }

    private func metadataBlock(label: String, value: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            Text(label)
                .font(.system(size: 10, weight: .bold))
                .tracking(1.0)
                .foregroundStyle(textMuted)
            Text(value)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(textPrimary)
                .lineLimit(1)
            if let detail = detail {
                Text(detail)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(textMuted)
            }
        }
    }

    private func shortenedURL(_ s: String) -> String {
        if s.count <= 38 { return s }
        return String(s.prefix(35)) + "..."
    }

    // MARK: - URL Input (compact)

    private var urlInputRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "link")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(textMuted)

            TextField("Search music or paste a Tidal link", text: $vm.url)
                .onSubmit {
                    vm.submitInput()
                }
                .textFieldStyle(.plain)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(textPrimary)
                .disabled(isBusy)

            if !vm.url.isEmpty && !isBusy {
                Button {
                    vm.url = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color(hex: 0x666670))
                }
                .buttonStyle(.plain)
            }

            Button {
                vm.pasteFromClipboard()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "doc.on.clipboard")
                    Text("Paste")
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(hex: 0xD8D8E0))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0x26262C)))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: 0x383840), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .disabled(isBusy)

            // DEDICATED_SEARCH_BUTTON_V1
            Button {
                if !catalogWindow.bringToFront() {
                    vm.openMusicSearch()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                    Text("Search")
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(hex: 0xD45B26))
                )
            }
            .buttonStyle(.plain)
            .disabled(
                !vm.showCatalog &&
                (isBusy || !vm.enginesReady || !vm.isAuthenticated)
            )
            .help("Open Music Search")
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(card))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(cardBorder, lineWidth: 1))
    }

    // MARK: - Settings Card (compact Save Location + Quality + toggle)

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text("SAVE LOCATION")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.0)
                    .foregroundStyle(textMuted)

                HStack(spacing: 8) {
                    HStack(spacing: 7) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(orange)
                        Text(vm.abbreviatedOutputFolder)
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(btnDark))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(cardBorder, lineWidth: 1))

                    smallActionButton(icon: "folder.badge.plus", title: "Choose…", disabled: isBusy) {
                        vm.chooseOutputFolder()
                    }

                    smallActionButton(icon: "arrow.up.right.square", title: "Open", disabled: false) {
                        vm.openDownloadsFolder()
                    }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("QUALITY PROFILE")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.0)
                    .foregroundStyle(textMuted)

                HStack(spacing: 8) {
                    ForEach(vm.qualities) { q in
                        qualityPill(q, selected: vm.quality == q.id)
                    }
                }
            }

            HStack(spacing: 10) {
                Toggle(isOn: $vm.openFolderWhenDone) {
                    Text("Open save folder when download finishes")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color(hex: 0xC8C8D2))
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .tint(orange)
                .disabled(isBusy)

                Spacer()

                if vm.abbreviatedOutputFolder != "~/Music/tiddl" {
                    Button("Reset Default") {
                        vm.resetOutputFolder()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(textMuted)
                    .disabled(isBusy)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(card))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(cardBorder, lineWidth: 1))
    }

    private func qualityPill(_ q: QualityOption, selected: Bool) -> some View {
        Button {
            vm.quality = q.id
        } label: {
            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 4) {
                    Text(q.label)
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(selected ? .white : textPrimary)
                    Spacer(minLength: 0)
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.white)
                    }
                }
                Text(q.detail)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(selected ? Color.white.opacity(0.85) : textMuted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected ? orange : btnDark)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(selected ? Color.white.opacity(0.22) : cardBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
    }

    private func smallActionButton(
        icon: String,
        title: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(textPrimary)
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(btnDark))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(cardBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1.0)
    }

    // MARK: - Progress Card (compact)

    // FINAL_PROGRESS_DISPLAY_V1
    private var hasFinalTaskStatus: Bool {
        let stage = vm.progressStage

        return [
            "Completed",
            "Completed with errors",
            "Incomplete",
            "Stopped",
            "Results unverified",
            "Launch Failed"
        ].contains(stage) || stage.hasPrefix("Exit code ")
    }

    private var progressTitle: String {
        if vm.isStopping { return "Stopping..." }
        if vm.isDownloading { return vm.progressStage }
        if vm.isAuthenticating { return "Authenticating with Tidal..." }
        if vm.isLoggingOut { return "Logging out from Tidal..." }
        if verifiedDownloadDone { return "Done" }
        if hasFinalTaskStatus { return vm.progressStage }
        if vm.progress >= 1.0 { return vm.progressStage }
        return "Loading & Conversion Pipeline"
    }

    private var progressPercentText: String {
        if vm.isStopping { return "Stopping" }
        if hasUnknownDownloadProgress { return "—%" }

        if vm.progressStage == "Results unverified" {
            return "—%"
        }

        if isBusy || hasFinalTaskStatus || vm.progress >= 1.0 {
            return "\(Int(min(max(vm.progress, 0), 1) * 100))%"
        }

        return "Ready"
    }

    private var progressCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                HStack(spacing: 5) {
                    if isBusy {
                        Circle()
                            .fill(orange)
                            .frame(width: 5.5, height: 5.5)
                    }
                    Text(progressTitle)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(verifiedDownloadDone ? completionGreen : (isBusy ? textPrimary : textMuted))
                        .lineLimit(1)
                }
                Spacer()
                // LIVE_DOWNLOAD_SPEED_V1
                if vm.isDownloading {
                    TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.down")
                            Text(vm.downloadSpeedText)
                        }
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(orangeBright)
                    }
                }

                Text(progressPercentText)
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(isBusy || hasFinalTaskStatus ? progressTint : textMuted)
            }

            if hasUnknownDownloadProgress && !vm.isStopping {
                IndeterminateDownloadBar(tint: orangeBright)
            } else {
                CoolLoadingBar(
                    progress: vm.progress,
                    isActive: isBusy,
                    tint: progressTint
                )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(card))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(cardBorder, lineWidth: 1))
    }

    // MARK: - Primary CTA (compact)

    private var canDownload: Bool {
        !vm.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && vm.isAuthenticated
            && !isBusy
    }

    private var primaryCTA: some View {
        Button {
            vm.submitInput()
        } label: {
            HStack(spacing: 7) {
                if vm.isDownloading {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(.white)
                } else {
                    Image(systemName: verifiedDownloadDone && !canDownload ? "checkmark.circle.fill" : "play.fill")
                        .font(.system(size: 13, weight: .bold))
                }
                Text(vm.isDownloading
                    ? "Downloading Audio…"
                    : (verifiedDownloadDone && !canDownload
                        ? "Done"
                        : vm.inputActionTitle))
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(
                        verifiedDownloadDone && !canDownload
                        ? completionBackground
                        : (vm.isDownloading
                            ? Color(hex: 0xA8461D)
                            : (canDownload ? orange : orange.opacity(0.42)))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!canDownload)
    }

    // MARK: - Secondary Buttons (compact)

    private var secondaryButtonsRow: some View {
        HStack(spacing: 8) {
            secondaryButton(icon: "doc.on.clipboard", title: "Paste Link", disabled: isBusy) {
                vm.pasteFromClipboard()
            }

            secondaryButton(icon: "terminal", title: "Logs", active: vm.showLogs, disabled: false) {
                withAnimation(.easeInOut(duration: 0.16)) {
                    vm.showLogs.toggle()
                }
            }

            secondaryButton(icon: "stop.fill", title: "Stop", disabled: !(vm.isDownloading || vm.isAuthenticating)) {
                vm.stopCurrentTask()
            }
        }
    }

    private func secondaryButton(
        icon: String,
        title: String,
        active: Bool = false,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
            }
            .foregroundStyle(active ? orange : textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(active ? Color(hex: 0xD45B26).opacity(0.14) : btnDark)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(active ? Color(hex: 0xD45B26).opacity(0.45) : cardBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1.0)
    }

    // MARK: - Responsive Logs

    // NATIVE_LOG_CONSOLE_V1
    private var logsConsole: some View {
        NativeLogConsole(
            text: vm.logText.isEmpty
                ? "$ tiddl download --track-quality \(vm.quality == "master" ? "max" : vm.quality) --path \(vm.abbreviatedOutputFolder) url <url>"
                : vm.logText,
            isPlaceholder: vm.logText.isEmpty
        )
        .frame(minHeight: 160, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(Color(hex: 0x0C0C0F))
        )
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(cardBorder, lineWidth: 1)
                .allowsHitTesting(false)
        )
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 8) {
            Spacer()

            Button {
                vm.showUpdateHistory = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "clock.arrow.circlepath")
                    Text("Update History")
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(textMuted)
            }
            .buttonStyle(.plain)

            Button {
                vm.checkForUpdates(manual: true)
            } label: {
                HStack(spacing: 5) {
                    if vm.isCheckingForUpdates || vm.isUpdating {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(orange)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    Text(vm.isUpdating ? "Updating…" : "Check for Updates")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(orange)
            }
            .buttonStyle(.plain)
            .disabled(vm.isCheckingForUpdates || vm.isUpdating)
        }
    }


    // MARK: - Update History

    private var updateHistorySheet: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 28))
                    .foregroundStyle(orangeBright)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Update History")
                        .font(.system(size: 21, weight: .bold))

                    Text("Walid's Tidal Downloader")
                        .font(.system(size: 12))
                        .foregroundStyle(textMuted)
                }

                Spacer()

                Button("Close") {
                    vm.showUpdateHistory = false
                }
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("INSTALLED TIDDL")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(textMuted)

                    Text(vm.tiddlVersion)
                        .font(.system(size: 20, weight: .bold))
                }

                Spacer()

                VStack(alignment: .leading, spacing: 5) {
                    Text("INSTALLED FFMPEG")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(textMuted)

                    Text(vm.ffmpegVersion)
                        .font(.system(size: 20, weight: .bold))
                }

                Spacer()
            }

            Text("Automatic updates disabled · Manual checks only")
                .font(.system(size: 12))
                .foregroundStyle(textMuted)

            if let last = UserDefaults.standard.object(
                forKey: "lastSuccessfulEngineUpdateCheck"
            ) as? Date {
                HStack {
                    Text("Automatic updates disabled")
                    Spacer()
                    Text(last.addingTimeInterval(30 * 86400),
                         style: .date)
                }
                .font(.system(size: 12))
                .foregroundStyle(textMuted)
            }

            Divider()

            if vm.updateHistory.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "tray")
                        .font(.system(size: 35))
                        .foregroundStyle(textMuted)

                    Text("No recorded updates yet")
                        .font(.system(size: 14, weight: .semibold))

                    Text("Future engine updates will appear here.")
                        .font(.system(size: 12))
                        .foregroundStyle(textMuted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(vm.updateHistory) { record in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(record.engine)
                                        .fontWeight(.bold)

                                    Spacer()

                                    Label(
                                        record.success
                                            ? "Successful" : "Failed",
                                        systemImage: record.success
                                            ? "checkmark.circle.fill"
                                            : "exclamationmark.circle.fill"
                                    )
                                    .foregroundStyle(
                                        record.success ? green : Color.red
                                    )
                                }

                                Text(
                                    "\(record.previous) → \(record.target)"
                                )
                                .font(.system(size: 14, weight: .medium))

                                HStack {
                                    Text(record.date, style: .date)
                                    Text(record.date, style: .time)
                                    Spacer()
                                    Text("\(Int(record.duration)) sec")
                                }
                                .font(.system(size: 11))
                                .foregroundStyle(textMuted)

                                Text(record.detail)
                                    .font(.system(size: 11))
                                    .foregroundStyle(textMuted)
                                    .textSelection(.enabled)
                            }
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(btnDark)
                            )
                        }
                    }
                }
            }

            Divider()

            Button {
                vm.openUpdateLogs()
            } label: {
                Label(
                    "Open Installation Logs",
                    systemImage: "folder.fill"
                )
                .foregroundStyle(orangeBright)
            }
            .buttonStyle(.plain)
        }
        .padding(24)
        .frame(width: 560, height: 480)
        .background(bg)
        .foregroundStyle(textPrimary)
        .preferredColorScheme(.dark)
    }

    // MARK: - Help Sheet

    private var helpSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Walid's Tidal Downloader · Setup")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(textPrimary)
                Spacer()
                Button("Close") { vm.showHelpSheet = false }
                    .buttonStyle(.plain)
                    .foregroundStyle(orange)
                    .font(.system(size: 13, weight: .bold))
            }

            Text("Required CLI tools on this Mac:")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(textMuted)

            VStack(alignment: .leading, spacing: 8) {
                codeLine("pip install tiddl")
                codeLine("brew install ffmpeg")
            }

            Text("Usage:\n1. Log in with Tidal Login (link opens in browser automatically).\n2. Pick quality and choose your save folder.\n3. Search for music or paste a Tidal link. Browse collections and select the tracks you want to download.\n\nLogout clears the local Tidal session.")
                .font(.system(size: 12.5))
                .foregroundStyle(textMuted)
                .fixedSize(horizontal: false, vertical: true)

            Spacer()
        }
        .padding(22)
        .frame(width: 490, height: 310)
        .background(bg)
    }

    private func codeLine(_ cmd: String) -> some View {
        Text(cmd)
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(Color(hex: 0xF0F0F5))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x1F1F24)))
    }
}

// MARK: - Animated Components

struct IndeterminateDownloadBar: View {
    var tint: Color

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    var body: some View {
        TimelineView(
            .animation(
                minimumInterval: 1.0 / 15.0,
                paused: reduceMotion
            )
        ) { timeline in
            Canvas { context, size in
                let bounds = CGRect(
                    origin: .zero,
                    size: size
                )

                let track = Path(
                    roundedRect: bounds,
                    cornerRadius: size.height / 2
                )

                context.fill(
                    track,
                    with: .color(Color(hex: 0x222227))
                )

                let width = size.width * 0.24

                let phase = timeline.date
                    .timeIntervalSinceReferenceDate
                    .truncatingRemainder(dividingBy: 1.8) / 1.8

                let x = reduceMotion
                    ? (size.width - width) / 2
                    : CGFloat(phase) * (size.width + width) - width

                let segment = Path(
                    roundedRect: CGRect(
                        x: x,
                        y: 0,
                        width: width,
                        height: size.height
                    ),
                    cornerRadius: size.height / 2
                )

                var layer = context
                layer.clip(to: track)

                layer.fill(
                    segment,
                    with: .linearGradient(
                        Gradient(colors: [
                            tint.opacity(0.2),
                            tint,
                            tint.opacity(0.2)
                        ]),
                        startPoint: CGPoint(x: x, y: 0),
                        endPoint: CGPoint(x: x + width, y: 0)
                    )
                )
            }
        }
        .frame(height: 8)
        .accessibilityLabel("Download activity")
        .accessibilityValue("Progress unknown")
    }
}

struct CoolLoadingBar: View {
    // STATIC_DOWNLOAD_BAR_V1
    // CANVAS_PROGRESS_BAR_V1
    var progress: Double
    var isActive: Bool
    var tint: Color = Color(hex: 0xE86A33)

    var body: some View {
        Canvas { context, size in
            let clamped = progress.isFinite
                ? min(max(progress, 0.0), 1.0)
                : 0.0

            let bounds = CGRect(
                origin: .zero,
                size: size
            )

            let track = Path(
                roundedRect: bounds,
                cornerRadius: size.height / 2
            )

            context.fill(
                track,
                with: .color(Color(hex: 0x222227))
            )

            context.stroke(
                track,
                with: .color(Color.white.opacity(0.06)),
                lineWidth: 1
            )

            let fillWidth = size.width * CGFloat(clamped)

            if fillWidth > 0 {
                let fillRect = CGRect(
                    x: 0,
                    y: 0,
                    width: fillWidth,
                    height: size.height
                )

                let fill = Path(
                    roundedRect: fillRect,
                    cornerRadius: min(
                        size.height / 2,
                        fillWidth / 2
                    )
                )

                var layer = context
                layer.clip(to: track)

                layer.fill(
                    fill,
                    with: .linearGradient(
                        Gradient(colors: [
                            tint.opacity(0.78),
                            tint,
                            tint.opacity(0.90)
                        ]),
                        startPoint: .zero,
                        endPoint: CGPoint(
                            x: fillWidth,
                            y: 0
                        )
                    )
                )
            }
        }
        .frame(height: 8)
        .transaction { transaction in
            transaction.animation = nil
        }
        .accessibilityLabel("Progress")
        .accessibilityValue(
            "\(Int((progress.isFinite ? min(max(progress, 0), 1) : 0) * 100))%"
        )
    }
}

// LOW_CPU_ANIMATIONS_V1
struct PulsingDisc: View {
    var isActive: Bool
    var progress: Double? = nil
    var color: Color = Color(hex: 0xD45B26)
    var isDone: Bool = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: !isActive || progress != nil)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let pulse = isActive ? (0.5 + 0.5 * sin(t * 3.5)) : 0.0

            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.08), lineWidth: 2.5)
                    .frame(width: 50, height: 50)

                if let progress = progress, isActive || isDone {
                    Circle()
                        .trim(from: 0, to: CGFloat(min(max(progress, 0.0), 1.0)))
                        .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .frame(width: 50, height: 50)
                        .rotationEffect(.degrees(-90))
                } else if isActive {
                    Circle()
                        .stroke(color.opacity(0.35 * (1.0 - pulse * 0.45)), lineWidth: 2)
                        .frame(width: 50 + pulse * 10, height: 50 + pulse * 10)
                }

                Circle()
                    .fill(Color(hex: 0x232327))
                    .frame(width: 42, height: 42)
                    .overlay(Circle().stroke(Color(hex: 0x35353C), lineWidth: 1))

                Image(systemName: isDone ? "checkmark" : (isActive ? "waveform" : "music.note"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isActive || isDone ? color : Color(hex: 0xA8A8B2))
            }
            .frame(width: 56, height: 56)
        }
    }
}

struct ModernWaveformVisualizer: View {
    var isActive: Bool
    var color: Color = Color(hex: 0xD45B26)
    var accent: Color = Color(hex: 0xFF8F52)

    private let barCount = 20

    private func barHeight(index: Int, time: Double) -> CGFloat {
        let norm = Double(index) / Double(max(barCount - 1, 1))
        let envelope = 0.45 + 0.55 * sin(norm * .pi)
        let wave1 = sin(time * 4.4 + Double(index) * 0.55)
        let wave2 = cos(time * 2.7 - Double(index) * 0.35)
        let raw: Double
        if isActive {
            raw = 0.35 + 0.65 * abs(wave1 * 0.65 + wave2 * 0.35)
        } else {
            raw = 0.18 + 0.22 * abs(sin(time * 1.8 + Double(index) * 0.45))
        }
        return max(2.5, CGFloat(raw * envelope) * 17.0)
    }

    private func barGradient() -> LinearGradient {
        let colors: [Color] = isActive
            ? [accent, color]
            : [Color(hex: 0x4E4E58), Color(hex: 0x36363E)]
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }

    private func barShadow() -> Color {
        isActive ? color.opacity(0.45) : Color.clear
    }

    // CANVAS_WAVEFORM_V1
    var body: some View {
        Group {
            if isActive {
                TimelineView(
                    .animation(minimumInterval: 1.0 / 15.0)
                ) { context in
                    waveform(
                        time: context.date.timeIntervalSinceReferenceDate
                    )
                }
            } else {
                waveform(time: 0)
            }
        }
        .frame(width: 97.8, height: 20)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(Color.black.opacity(0.28))
                .overlay(
                    Capsule()
                        .stroke(
                            Color.white.opacity(0.06),
                            lineWidth: 0.8
                        )
                )
        )
    }

    private func waveform(time: Double) -> some View {
        Canvas { context, size in
            let barWidth: CGFloat = 2.8
            let spacing: CGFloat = 2.2

            let colors: [Color] = isActive
                ? [accent, color]
                : [
                    Color(hex: 0x4E4E58),
                    Color(hex: 0x36363E)
                ]

            for i in 0..<barCount {
                let height = barHeight(
                    index: i,
                    time: time
                )

                let rect = CGRect(
                    x: CGFloat(i) * (barWidth + spacing),
                    y: (size.height - height) / 2,
                    width: barWidth,
                    height: height
                )

                let path = Path(
                    roundedRect: rect,
                    cornerRadius: barWidth / 2
                )

                var layer = context

                if isActive {
                    layer.addFilter(
                        .shadow(
                            color: color.opacity(0.45),
                            radius: 2.5,
                            x: 0,
                            y: 0
                        )
                    )
                }

                layer.fill(
                    path,
                    with: .linearGradient(
                        Gradient(colors: colors),
                        startPoint: CGPoint(
                            x: rect.midX,
                            y: rect.minY
                        ),
                        endPoint: CGPoint(
                            x: rect.midX,
                            y: rect.maxY
                        )
                    )
                )
            }
        }
        .accessibilityHidden(true)
    }
}
