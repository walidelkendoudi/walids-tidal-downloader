import Foundation

// PERSISTENT_DOWNLOAD_QUEUE_V1

struct DownloadQueueStorage {
    let fileURL: URL

    init(fileURL: URL? = nil) {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0]

        self.fileURL = fileURL ?? base
            .appendingPathComponent(
                "WalidsMusicDownloader",
                isDirectory: true
            )
            .appendingPathComponent("download-queue.json")
    }

    func load() throws -> [DownloadQueueItem] {
        guard FileManager.default.fileExists(
            atPath: fileURL.path
        ) else {
            return []
        }

        let data = try Data(contentsOf: fileURL)

        var items = try JSONDecoder().decode(
            [DownloadQueueItem].self,
            from: data
        )

        for index in items.indices {
            if items[index].status == .downloading {
                items[index].status = .interrupted
                items[index].errorMessage =
                    "Application closed before task completion."
                items[index].retryable = false
                items[index].updatedAt = Date()
            }
        }

        return items
    }

    func save(_ items: [DownloadQueueItem]) throws {
        let directory = fileURL.deletingLastPathComponent()

        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        let data = try encoder.encode(items)

        try data.write(
            to: fileURL,
            options: [.atomic]
        )
    }
}
