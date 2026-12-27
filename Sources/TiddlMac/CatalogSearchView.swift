import SwiftUI

struct CatalogSearchView: View {

    @StateObject private var vm = CatalogViewModel()
    let onClose: () -> Void

    @State private var confirmDownload = false
    @FocusState private var searchFocused: Bool

    let initialQuery: String
    // INITIAL_COLLECTION_V1
    var initialCollection: String? = nil
    let request: CatalogViewModel.RequestHandler
    let onDownload: ([CatalogItem]) -> Void
    @ObservedObject var downloadState: CatalogDownloadState

    private let background = Color(
        red: 20/255, green: 20/255, blue: 22/255
    )

    private let surface = Color(
        red: 30/255, green: 30/255, blue: 34/255
    )

    private let orange = Color(
        red: 212/255, green: 91/255, blue: 38/255
    )

    var body: some View {
        VStack(spacing: 16) {
            header
            searchBar

            if !downloadState.allowed {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(orange)

                    Text("Downloads temporarily unavailable. You can continue browsing.")
                        .font(.system(size: 12))

                    Spacer()
                }
                .foregroundStyle(.secondary)
                .padding(10)
                .background(
                    surface,
                    in: RoundedRectangle(cornerRadius: 8)
                )
            }

            if let collection = vm.currentCollection {
                collectionHeader(collection)

                // DISCOGRAPHY_UI_V1
                if collection.parent.type == "artist" {
                    discographyButton
                } else if ["album", "playlist"].contains(
                    collection.parent.type
                ) {
                    fullCollectionButton(collection)
                }
            } else {
                categories
            }

            if let error = vm.errorMessage {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(
                        Color.red.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 10)
                    )
            }

            if vm.isLoading {
                Spacer()

                ProgressView()
                    .controlSize(.large)
                    .tint(orange)

                Text(
                    vm.isPreparingDiscography
                    ? "Preparing artist discography…"
                    : "Loading catalog…"
                )
                    .foregroundStyle(.secondary)

                Button("Cancel") {
                    vm.cancel()
                }
                .buttonStyle(.plain)

                Spacer()

            } else if vm.results == nil,
                      vm.currentCollection == nil,
                      !vm.searchHistory.isEmpty {
                recentSearches
            } else if vm.visibleItems.isEmpty {
                Spacer()

                Image(systemName: "music.note.list")
                    .font(.system(size: 42))
                    .foregroundStyle(.secondary)

                Text(
                    vm.results == nil
                    ? "Search for your favorite music"
                    : "No results found"
                )
                .font(.system(size: 15, weight: .medium))

                Spacer()

            } else {
                resultsList
            }

            if let discography = vm.discography {
                discographyReview(discography)
            } else {
                footer
            }
        }
        .padding(22)
        .frame(
            minWidth: 760,
            idealWidth: 880,
            minHeight: 580,
            idealHeight: 700
        )
        .background(background)
        .preferredColorScheme(.dark)
        .task {
            vm.query = initialQuery
            searchFocused = true

            if let initialCollection {
                vm.browseResource(
                    initialCollection,
                    using: request
                )
            } else if !initialQuery.isEmpty {
                vm.search(using: request)
            }
        }
        .onDisappear {
            vm.cancel()
        }
        .confirmationDialog(
            "Download \(vm.selectedTracks.count) selected tracks?",
            isPresented: $confirmDownload,
            titleVisibility: .visible
        ) {
            Button("Download selected tracks") {
                downloadSelection()
            }

            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Only the selected tracks will be downloaded.")
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note.magnifyingglass")
                .font(.system(size: 25))
                .foregroundStyle(orange)

            VStack(alignment: .leading, spacing: 3) {
                Text("Music Search")
                    .font(.system(size: 22, weight: .bold))

                Text("Find your favorite tracks and albums")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(10)
                    .background(surface, in: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)

            TextField(
                "Search songs, albums or artists",
                text: $vm.query
            )
            .textFieldStyle(.plain)
            .focused($searchFocused)
            .font(.system(size: 14))
            .onSubmit {
                vm.search(using: request)
            }

            if !vm.query.isEmpty {
                Button {
                    vm.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Button {
                vm.search(using: request)
            } label: {
                Text("Search")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 9)
                    .background(
                        orange,
                        in: RoundedRectangle(cornerRadius: 8)
                    )
            }
            .buttonStyle(.plain)
            .disabled(
                vm.query.trimmingCharacters(
                    in: .whitespacesAndNewlines
                ).isEmpty
            )
        }
        .padding(12)
        .background(
            surface,
            in: RoundedRectangle(cornerRadius: 12)
        )
    }

    // SEARCH_HISTORY_UI_V1
    private var recentSearches: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Recent searches", systemImage: "clock")
                    .font(.system(size: 15, weight: .semibold))

                Spacer()

                Button("Clear all") {
                    vm.clearSearchHistory()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(orange)
            }

            ScrollView {
                LazyVStack(spacing: 7) {
                    ForEach(vm.searchHistory, id: \.self) { value in
                        HStack(spacing: 12) {
                            Button {
                                vm.repeatSearch(value, using: request)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .foregroundStyle(.secondary)

                                    Text(value)
                                        .font(.system(size: 13, weight: .medium))
                                        .lineLimit(1)

                                    Spacer()

                                    Image(systemName: "arrow.up.left")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                vm.removeSearchHistory(value)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(6)
                            }
                            .buttonStyle(.plain)
                            .help("Remove from history")
                        }
                        .padding(12)
                        .background(
                            surface,
                            in: RoundedRectangle(cornerRadius: 9)
                        )
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var categories: some View {
        HStack(spacing: 8) {
            ForEach(CatalogCategory.allCases) { category in
                Button {
                    vm.changeCategory(category)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: category.icon)

                        Text(category.rawValue)

                        if let results = vm.results {
                            Text(
                                "\(results.items(for: category).count)"
                            )
                            .opacity(0.7)
                        }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(
                        vm.category == category
                        ? orange
                        : surface,
                        in: RoundedRectangle(cornerRadius: 9)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func collectionHeader(
        _ collection: CatalogCollectionResponse
    ) -> some View {
        HStack(spacing: 14) {
            Button {
                vm.goBack()
            } label: {
                Image(systemName: "chevron.left")
                    .padding(10)
                    .background(surface, in: Circle())
            }
            .buttonStyle(.plain)

            artwork(collection.parent, size: 76)

            VStack(alignment: .leading, spacing: 6) {
                Text(collection.parent.title)
                    .font(.system(size: 19, weight: .bold))
                    .lineLimit(2)

                Text(collection.parent.subtitle)
                    .foregroundStyle(.secondary)
                    .font(.system(size: 12))

                Text(
                    collection.parent.type == "artist"
                    ? "\(collection.albums.count) releases"
                    : "\(collection.tracks.count) tracks"
                )
                .foregroundStyle(orange)
                .font(.system(size: 12, weight: .medium))
            }

            Spacer()
        }
        .padding(12)
        .background(
            surface,
            in: RoundedRectangle(cornerRadius: 12)
        )
    }

    private var resultsList: some View {
        ScrollView {
            LazyVStack(spacing: 5) {
                if !vm.selectableTracks.isEmpty {
                    HStack {
                        Button {
                            vm.toggleSelectAll()
                        } label: {
                            Label(
                                vm.allSelected
                                ? "Deselect all"
                                : "Select all",
                                systemImage: vm.allSelected
                                ? "checkmark.square.fill"
                                : "square"
                            )
                            .font(.system(size: 12))
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Text("\(vm.visibleItems.count) results")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                }

                ForEach(
                    Array(vm.visibleItems.enumerated()),
                    id: \.offset
                ) { entry in
                    resultRow(entry.element)
                }
            }
        }
    }

    private func resultRow(
        _ item: CatalogItem
    ) -> some View {
        HStack(spacing: 12) {
            if item.isTrack {
                Button {
                    vm.toggleSelection(item)
                } label: {
                    Image(
                        systemName: vm.selectedIDs.contains(item.id)
                        ? "checkmark.square.fill"
                        : "square"
                    )
                    .font(.system(size: 17))
                    .foregroundStyle(
                        vm.selectedIDs.contains(item.id)
                        ? orange
                        : Color.secondary
                    )
                }
                .buttonStyle(.plain)
                .disabled(!item.available)
            }

            artwork(item, size: 52)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.displayTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)

                    if item.explicit {
                        Text("🅴")
                            .font(.system(size: 13))
                    }
                }

                if !item.subtitle.isEmpty {
                    Text(item.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let quality = item.qualityLabel {
                    Text(quality)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.green)
                }
            }

            Spacer()

            if !item.formattedDuration.isEmpty {
                Text(item.formattedDuration)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Button {
                if item.isTrack {
                    onDownload([item])
                } else {
                    vm.browse(item, using: request)
                }
            } label: {
                Image(
                    systemName: item.isTrack
                    ? "arrow.down"
                    : "chevron.right"
                )
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 34, height: 34)
                .background(
                    orange.opacity(0.16),
                    in: RoundedRectangle(cornerRadius: 8)
                )
                .foregroundStyle(orange)
            }
            .buttonStyle(.plain)
            .disabled(item.isTrack && (!item.available || !downloadState.allowed))
            .help(
                item.isTrack
                ? "Download this track"
                : "Browse collection"
            )
        }
        .padding(9)
        .background(
            vm.selectedIDs.contains(item.id)
            ? orange.opacity(0.10)
            : surface,
            in: RoundedRectangle(cornerRadius: 10)
        )
        .opacity(item.available ? 1 : 0.5)
    }

    private func artwork(
        _ item: CatalogItem,
        size: CGFloat
    ) -> some View {
        AsyncImage(url: item.artworkURL) { phase in
            if let image = phase.image {
                image
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.white.opacity(0.05)

                    Image(systemName: "music.note")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(
            RoundedRectangle(cornerRadius: 8)
        )
    }

    // FULL_COLLECTION_DOWNLOAD_V1

    private func fullCollectionButton(
        _ collection: CatalogCollectionResponse
    ) -> some View {
        Button {
            if !vm.allSelected {
                vm.toggleSelectAll()
            }

            if vm.selectedTracks.count > 1 {
                confirmDownload = true
            } else if vm.selectedTracks.count == 1 {
                downloadSelection()
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.to.line")

                Text(
                    collection.parent.type == "album"
                    ? "Download Full Album"
                    : "Download Full Playlist"
                )
                .fontWeight(.semibold)

                Spacer()

                Text("\(vm.selectableTracks.count) tracks")
                    .font(.system(size: 11))
                    .opacity(0.8)
            }
            .font(.system(size: 13))
            .padding(13)
            .background(
                orange,
                in: RoundedRectangle(cornerRadius: 10)
            )
        }
        .buttonStyle(.plain)
        .disabled(
            vm.isLoading || vm.selectableTracks.isEmpty || !downloadState.allowed
        )
        .opacity(
            vm.isLoading || vm.selectableTracks.isEmpty || !downloadState.allowed
            ? 0.5 : 1
        )
    }

    private var discographyButton: some View {
        Button {
            vm.prepareDiscography(using: request)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.to.line")

                Text("Download All Music")
                    .fontWeight(.semibold)

                Spacer()

                if let collection = vm.currentCollection {
                    Text("\(collection.albums.count) releases")
                        .font(.system(size: 11))
                        .opacity(0.8)
                }
            }
            .font(.system(size: 13))
            .padding(13)
            .background(
                orange,
                in: RoundedRectangle(cornerRadius: 10)
            )
        }
        .buttonStyle(.plain)
        .disabled(
            vm.isLoading || vm.discography != nil
        )
        .opacity(vm.isLoading ? 0.5 : 1)
    }

    private func discographyReview(
        _ result: DiscographyResponse
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "music.note.list")
                    .foregroundStyle(orange)

                Text("Discography Ready")
                    .font(.system(size: 17, weight: .bold))

                Spacer()
            }

            Text(result.artist.title)
                .font(.system(size: 14, weight: .medium))

            Divider()

            discographyStat(
                "Completed releases",
                "\(result.completedAlbums)/\(result.albumCount)"
            )

            discographyStat(
                "Available tracks",
                "\(result.availableTracks.count)"
            )

            discographyStat(
                "Explicit tracks 🅴",
                "\(result.explicitCount)"
            )

            discographyStat(
                "Total duration",
                result.formattedDuration
            )

            discographyStat(
                "Unavailable tracks",
                "\(result.unavailableTracks)"
            )

            discographyStat(
                "Failed releases",
                "\(result.failedAlbums.count)"
            )

            if !result.isComplete {
                Label(
                    "Some releases could not be retrieved.",
                    systemImage: "exclamationmark.triangle"
                )
                .font(.system(size: 12))
                .foregroundStyle(.yellow)
            } else {
                Label(
                    "All releases successfully prepared",
                    systemImage: "checkmark.circle.fill"
                )
                .font(.system(size: 12))
                .foregroundStyle(.green)
            }

            Text("Existing files will be checked by the download engine.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Button {
                    vm.clearDiscography()
                } label: {
                    Text("Cancel")
                        .padding(.horizontal, 20)
                        .padding(.vertical, 11)
                        .background(
                            Color.white.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    let tracks = result.availableTracks
                    guard !tracks.isEmpty else {
                        return
                    }
                    onDownload(tracks)
                } label: {
                    Label(
                        "Download \(result.availableTracks.count) tracks",
                        systemImage: "arrow.down.to.line"
                    )
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 11)
                    .background(
                        orange,
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                }
                .buttonStyle(.plain)
                .disabled(result.availableTracks.isEmpty || !downloadState.allowed)
            }
        }
        .padding(16)
        .background(
            surface,
            in: RoundedRectangle(cornerRadius: 12)
        )
    }

    private func discographyStat(
        _ label: String,
        _ value: String
    ) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(.secondary)

            Spacer()

            Text(value)
                .fontWeight(.semibold)
                .monospacedDigit()
        }
        .font(.system(size: 12))
    }

    private var footer: some View {
        HStack {
            Text(
                "\(vm.selectedTracks.count) selected"
            )
            .font(.system(size: 12))
            .foregroundStyle(.secondary)

            Spacer()

            Button {
                if vm.selectedTracks.count > 1 {
                    confirmDownload = true
                } else {
                    downloadSelection()
                }
            } label: {
                Label(
                    "Download selected",
                    systemImage: "arrow.down.to.line"
                )
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(
                    vm.selectedTracks.isEmpty
                    ? surface
                    : orange,
                    in: RoundedRectangle(cornerRadius: 10)
                )
            }
            .buttonStyle(.plain)
            .disabled(
                vm.selectedTracks.isEmpty || vm.isLoading || !downloadState.allowed
            )
        }
    }

    private func downloadSelection() {
        guard downloadState.allowed else { return }
        let tracks = vm.selectedTracks
        guard !tracks.isEmpty else {
            return
        }
        onDownload(tracks)
    }
}
