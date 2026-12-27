import Foundation

enum CatalogInput: Equatable {
    case search(String)
    case track(String)
    case collection(String)
    case invalid(String)

    static func parse(_ input: String) -> CatalogInput {
        let value = input.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        guard !value.isEmpty else {
            return .invalid("Enter a search term or Tidal link.")
        }

        let allowedHosts: Set<String> = [
            "tidal.com",
            "www.tidal.com",
            "listen.tidal.com"
        ]

        var candidate = value

        if allowedHosts.contains(
            value.components(separatedBy: "/")
                .first?.lowercased() ?? ""
        ) {
            candidate = "https://" + value
        }

        if candidate.contains("://") {
            guard let url = URL(string: candidate),
                  let scheme = url.scheme?.lowercased(),
                  ["http", "https"].contains(scheme),
                  let host = url.host?.lowercased(),
                  allowedHosts.contains(host),
                  url.user == nil,
                  url.password == nil,
                  url.port == nil
            else {
                return .invalid("Enter a valid Tidal link.")
            }

            var parts = url.path
                .split(separator: "/")
                .map(String.init)

            if parts.first == "browse" {
                parts.removeFirst()
            }

            if parts.count == 3 && parts.last == "u" {
                parts.removeLast()
            }

            // TIDAL_SLUG_URL_V1
            if parts.count == 3,
               ["album", "track", "artist", "playlist"]
                   .contains(parts[0].lowercased()) {
                parts.remove(at: 1)
            }

            return parseResource(parts)
        }

        let parts = value
            .split(separator: "/")
            .map(String.init)

        let resourceTypes = [
            "track", "album", "artist",
            "playlist", "video", "mix"
        ]

        if parts.count >= 2,
           let first = parts.first,
           resourceTypes.contains(first.lowercased()) {
            return parseResource(parts)
        }

        return .search(value)
    }

    private static func parseResource(
        _ parts: [String]
    ) -> CatalogInput {

        guard parts.count == 2 else {
            return .invalid("Invalid Tidal resource.")
        }

        let type = parts[0].lowercased()
        let id = parts[1]

        switch type {
        case "track", "album", "artist":
            guard !id.isEmpty,
                  id.utf8.allSatisfy({
                      $0 >= 48 && $0 <= 57
                  }),
                  let number = UInt64(id),
                  number > 0
            else {
                return .invalid("Invalid Tidal resource ID.")
            }

            let resource = "\(type)/\(number)"

            return type == "track"
                ? .track(resource)
                : .collection(resource)

        case "playlist":
            guard let uuid = UUID(uuidString: id) else {
                return .invalid("Invalid playlist ID.")
            }

            return .collection(
                "playlist/\(uuid.uuidString.lowercased())"
            )

        default:
            return .invalid(
                "This Tidal resource type is not supported."
            )
        }
    }
}
