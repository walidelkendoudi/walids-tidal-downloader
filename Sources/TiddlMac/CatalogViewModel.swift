import Foundation
import Combine

@MainActor
final class CatalogViewModel: ObservableObject {

    typealias RequestHandler = (String) async throws -> Data

    @Published var query = ""

    // PERSISTENT_SEARCH_HISTORY_V1
    private static let historyKey = "walid_music_search_history"
    private static let historyLimit = 50

    @Published private(set) var searchHistory: [String] =
        Array(
            (UserDefaults.standard.stringArray(
                forKey: "walid_music_search_history"
            ) ?? []).prefix(50)
        )

    private func saveSearchHistory() {
        UserDefaults.standard.set(
            searchHistory,
            forKey: Self.historyKey
        )
    }

    private func recordSearch(_ value: String) {
        let clean = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        guard !clean.isEmpty else { return }

        searchHistory.removeAll {
            $0.caseInsensitiveCompare(clean) == .orderedSame
        }

        searchHistory.insert(clean, at: 0)

        if searchHistory.count > Self.historyLimit {
            searchHistory = Array(
                searchHistory.prefix(Self.historyLimit)
            )
        }

        saveSearchHistory()
    }

    func removeSearchHistory(_ value: String) {
        searchHistory.removeAll {
            $0.caseInsensitiveCompare(value) == .orderedSame
        }

        saveSearchHistory()
    }

    func clearSearchHistory() {
        searchHistory.removeAll()

        UserDefaults.standard.removeObject(
            forKey: Self.historyKey
        )
    }

    func repeatSearch(
        _ value: String,
        using request: @escaping RequestHandler
    ) {
        query = value
        search(using: request)
    }

    @Published var category: CatalogCategory = .tracks
    @Published private(set) var results: CatalogSearchResponse?
    @Published private(set) var collections: [CatalogCollectionResponse] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var selectedIDs: Set<String> = []

    // DISCOGRAPHY_VIEWMODEL_V1

    @Published private(set) var discography: DiscographyResponse?
    @Published private(set) var isPreparingDiscography = false

    func prepareDiscography(
        using request: @escaping RequestHandler
    ) {
        guard let artist = currentCollection?.parent,
              artist.type == "artist",
              !isLoading else {
            return
        }

        cancel()

        discography = nil
        errorMessage = nil
        isLoading = true
        isPreparingDiscography = true

        let token = UUID()
        requestID = token

        requestTask = Task {
            defer {
                if requestID == token {
                    isLoading = false
                    isPreparingDiscography = false
                    requestTask = nil
                }
            }

            do {
                let data = try await request(
                    "discography:\(artist.id)"
                )

                try Task.checkCancellation()

                guard requestID == token else {
                    return
                }

                let response = try JSONDecoder().decode(
                    DiscographyResponse.self,
                    from: data
                )

                guard response.artist.id == artist.id else {
                    errorMessage = "Artist response mismatch."
                    return
                }

                guard !response.availableTracks.isEmpty else {
                    errorMessage = "No available tracks found."
                    return
                }

                discography = response

            } catch is CancellationError {
                return
            } catch {
                guard requestID == token else {
                    return
                }

                errorMessage = error.localizedDescription
            }
        }
    }

    func clearDiscography() {
        discography = nil
    }

    private var requestTask: Task<Void, Never>?
    private var requestID = UUID()

    var currentCollection: CatalogCollectionResponse? {
        collections.last
    }

    var visibleItems: [CatalogItem] {
        if let collection = currentCollection {
            return collection.parent.type == "artist"
                ? collection.albums
                : collection.tracks
        }

        return results?.items(for: category) ?? []
    }

    var selectableTracks: [CatalogItem] {
        var seen = Set<String>()

        return visibleItems.filter {
            $0.isTrack
            && $0.available
            && seen.insert($0.id).inserted
        }
    }

    var selectedTracks: [CatalogItem] {
        selectableTracks.filter {
            selectedIDs.contains($0.id)
        }
    }

    var allSelected: Bool {
        !selectableTracks.isEmpty
        && selectableTracks.allSatisfy {
            selectedIDs.contains($0.id)
        }
    }

    func toggleSelection(_ item: CatalogItem) {
        guard item.isTrack, item.available else {
            return
        }

        if selectedIDs.contains(item.id) {
            selectedIDs.remove(item.id)
        } else {
            selectedIDs.insert(item.id)
        }
    }

    func toggleSelectAll() {
        if allSelected {
            selectedIDs.removeAll()
        } else {
            selectedIDs = Set(
                selectableTracks.map(\.id)
            )
        }
    }

    func clearSelection() {
        selectedIDs.removeAll()
    }

    func changeCategory(_ value: CatalogCategory) {
        category = value
        selectedIDs.removeAll()
    }

    func search(using request: @escaping RequestHandler) {
        let value = query.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        guard !value.isEmpty else {
            return
        }

        recordSearch(value)

        cancel()

        collections.removeAll()
        selectedIDs.removeAll()
        results = nil
        category = .tracks
        errorMessage = nil
        isLoading = true

        let token = UUID()
        requestID = token

        requestTask = Task {
            defer {
                if requestID == token {
                    isLoading = false
                    requestTask = nil
                }
            }

            do {
                let data = try await request(value)

                try Task.checkCancellation()

                guard requestID == token else {
                    return
                }

                results = try JSONDecoder().decode(
                    CatalogSearchResponse.self,
                    from: data
                )
            } catch is CancellationError {
                return
            } catch {
                guard requestID == token else {
                    return
                }

                errorMessage = error.localizedDescription
            }
        }
    }

    func browse(
        _ item: CatalogItem,
        using request: @escaping RequestHandler
    ) {
        guard item.isCollection else {
            return
        }

        browseResource(item.id, using: request)
    }

    // DIRECT_COLLECTION_V1
    func browseResource(
        _ resource: String,
        using request: @escaping RequestHandler
    ) {
        cancel()

        selectedIDs.removeAll()
        errorMessage = nil
        isLoading = true

        let token = UUID()
        requestID = token

        requestTask = Task {
            defer {
                if requestID == token {
                    isLoading = false
                    requestTask = nil
                }
            }

            do {
                let data = try await request(
                    "browse:\(resource)"
                )

                try Task.checkCancellation()

                guard requestID == token else {
                    return
                }

                let collection = try JSONDecoder().decode(
                    CatalogCollectionResponse.self,
                    from: data
                )

                collections.append(collection)
            } catch is CancellationError {
                return
            } catch {
                guard requestID == token else {
                    return
                }

                errorMessage = error.localizedDescription
            }
        }
    }

    func goBack() {
        cancel()

        if !collections.isEmpty {
            collections.removeLast()
        }

        selectedIDs.removeAll()
        errorMessage = nil
    }

    func cancel() {
        discography = nil
        isPreparingDiscography = false
        requestID = UUID()
        requestTask?.cancel()
        requestTask = nil
        isLoading = false
    }
}
