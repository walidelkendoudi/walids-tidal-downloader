import Foundation

enum CatalogCategory: String, CaseIterable, Identifiable {
    case tracks = "Tracks"
    case albums = "Albums"
    case artists = "Artists"
    case playlists = "Playlists"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .tracks: return "music.note"
        case .albums: return "square.stack"
        case .artists: return "person.crop.circle"
        case .playlists: return "music.note.list"
        }
    }
}

struct CatalogItem: Codable, Identifiable, Hashable {
    let id: String
    let type: String
    let title: String
    let artist: String
    let album: String?
    let version: String?
    let duration: Int?
    let explicit: Bool
    let artwork: String?
    let quality: String?
    let qualityTags: [String]
    let trackCount: Int?
    let releaseDate: String?
    let available: Bool

    var isTrack: Bool {
        type == "track"
    }

    var isCollection: Bool {
        ["album", "artist", "playlist"].contains(type)
    }

    var displayTitle: String {
        guard let version,
              !version.isEmpty else {
            return title
        }

        let suffix = "(\(version))"

        return title.hasSuffix(suffix)
            ? title
            : "\(title) \(suffix)"
    }

    var artworkURL: URL? {
        guard let artwork,
              let url = URL(string: artwork),
              url.scheme == "https",
              url.host == "resources.tidal.com"
        else {
            return nil
        }

        return url
    }

    var formattedDuration: String {
        guard let duration, duration >= 0 else {
            return ""
        }

        let hours = duration / 3600
        let minutes = (duration % 3600) / 60
        let seconds = duration % 60

        if hours > 0 {
            return String(
                format: "%d:%02d:%02d",
                hours, minutes, seconds
            )
        }

        return String(
            format: "%d:%02d",
            minutes, seconds
        )
    }

    var qualityLabel: String? {
        if qualityTags.contains("HIRES_LOSSLESS")
            || quality == "HI_RES_LOSSLESS" {
            return "Hi-Res Lossless"
        }

        if qualityTags.contains("LOSSLESS")
            || quality == "LOSSLESS" {
            return "Lossless"
        }

        switch quality {
        case "HIGH": return "High"
        case "LOW": return "Low"
        default: return nil
        }
    }

    var releaseYear: String? {
        guard let releaseDate,
              releaseDate.count >= 4 else {
            return nil
        }

        return String(releaseDate.prefix(4))
    }

    var subtitle: String {
        var parts: [String] = []

        if !artist.isEmpty {
            parts.append(artist)
        }

        if let album, !album.isEmpty {
            parts.append(album)
        }

        if let releaseYear {
            parts.append(releaseYear)
        }

        if let trackCount {
            parts.append(
                "\(trackCount) \(trackCount == 1 ? "track" : "tracks")"
            )
        }

        return parts.joined(separator: " · ")
    }
}

struct CatalogSearchResponse: Codable {
    let tracks: [CatalogItem]
    let albums: [CatalogItem]
    let artists: [CatalogItem]
    let playlists: [CatalogItem]

    func items(
        for category: CatalogCategory
    ) -> [CatalogItem] {
        switch category {
        case .tracks: return tracks
        case .albums: return albums
        case .artists: return artists
        case .playlists: return playlists
        }
    }

    var totalCount: Int {
        tracks.count
        + albums.count
        + artists.count
        + playlists.count
    }
}

struct CatalogCollectionResponse: Codable {
    let parent: CatalogItem
    let tracks: [CatalogItem]
    let albums: [CatalogItem]
}


 // DISCOGRAPHY_MODELS_V1

struct DiscographyFailure: Codable, Identifiable {
    let id: String
    let error: String
}

struct DiscographyResponse: Codable {
    let artist: CatalogItem
    let tracks: [CatalogItem]
    let albumCount: Int
    let completedAlbums: Int
    let unavailableTracks: Int
    let failedAlbums: [DiscographyFailure]

    var availableTracks: [CatalogItem] {
        var seen = Set<String>()

        return tracks.filter {
            $0.isTrack
            && $0.available
            && seen.insert($0.id).inserted
        }
    }

    var totalDuration: Int {
        availableTracks.reduce(0) {
            $0 + max(0, $1.duration ?? 0)
        }
    }

    var formattedDuration: String {
        let hours = totalDuration / 3600
        let minutes = (totalDuration % 3600) / 60

        return "\(hours)h \(minutes)m"
    }

    var explicitCount: Int {
        availableTracks.filter { $0.explicit }.count
    }

    var isComplete: Bool {
        failedAlbums.isEmpty
        && completedAlbums == albumCount
    }
}
