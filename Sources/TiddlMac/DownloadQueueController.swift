import Foundation
import Combine

// OBSERVABLE_DOWNLOAD_QUEUE_V1

@MainActor
final class DownloadQueueController: ObservableObject {

    // SHARED_DOWNLOAD_QUEUE_V1
    static let shared = DownloadQueueController()


    @Published private(set) var items: [DownloadQueueItem] = []

    @Published private(set) var summary =
        DownloadQueueSummary(items: [])

    @Published private(set) var storageError: String?

    @Published private(set) var isReady = false

    private let storage: DownloadQueueStorage

    init(storage: DownloadQueueStorage = DownloadQueueStorage()) {
        self.storage = storage
        restore()
    }

    private func restore() {
        do {
            let restored = try storage.load()

            items = restored
            summary = DownloadQueueSummary(items: restored)

            storageError = nil
            isReady = true
        } catch {
            storageError = error.localizedDescription
            isReady = false
        }
    }

    @discardableResult
    private func commit(
        _ updated: [DownloadQueueItem]
    ) -> Bool {
        guard isReady else { return false }

        guard updated != items else {
            return true
        }

        do {
            try storage.save(updated)

            items = updated
            summary = DownloadQueueSummary(items: updated)
            storageError = nil

            return true
        } catch {
            storageError = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func append(
        _ newItems: [DownloadQueueItem]
    ) -> Bool {
        var updated = items
        var identities = Set(items.map { $0.id })

        for item in newItems {
            if identities.insert(item.id).inserted {
                updated.append(item)
            }
        }

        return commit(updated)
    }

    func item(
        id: UUID
    ) -> DownloadQueueItem? {
        items.first { $0.id == id }
    }

    @discardableResult
    func removeCompletedHistory() -> Bool {
        commit(
            items.filter {
                $0.status != .completed
            }
        )
    }

    @discardableResult
    func removeCancelledHistory() -> Bool {
        commit(
            items.filter {
                $0.status != .cancelled
            }
        )
    }

    // QUEUE_TASK_UPDATE_V1

    @discardableResult
    func updateTask(
        id: UUID,
        status: DownloadTaskStatus,
        progress: Double,
        errorMessage: String? = nil,
        outputPath: String? = nil,
        retryable: Bool = false
    ) -> Bool {
        guard isReady,
              progress.isFinite,
              (0.0...1.0).contains(progress),
              let index = items.firstIndex(
                  where: { $0.id == id }
              ) else {
            return false
        }

        let previous = items[index].status

        // IN_MEMORY_TASK_PROGRESS_V1

        if previous == .downloading &&
           status == .downloading {

            guard progress >= items[index].progress else {
                return false
            }

            guard progress != items[index].progress else {
                return true
            }

            // THROTTLED_TASK_PROGRESS_V1

            let now = Date()

            let elapsed = now.timeIntervalSince(
                items[index].updatedAt
            )

            if elapsed >= 0 &&
               elapsed < 0.25 &&
               progress < 1.0 {
                return true
            }

            var updated = items
            updated[index].progress = progress
            updated[index].updatedAt = now

            items = updated

            return true
        }

        switch (previous, status) {
        case (.waiting, .downloading),
             (.waiting, .cancelled),
             (.downloading, .downloading),
             (.downloading, .completed),
             (.downloading, .failed),
             (.downloading, .deferred),
             (.downloading, .interrupted),
             (.downloading, .cancelled):
            break
        default:
            return false
        }

        var updated = items

        if previous == .waiting && status == .downloading {
            updated[index].attempts += 1
        }

        updated[index].status = status

        updated[index].progress =
            status == .completed ? 1.0 : progress

        updated[index].errorMessage = errorMessage
        updated[index].outputPath = outputPath

        updated[index].retryable =
            retryable &&
            (status == .failed || status == .deferred)

        updated[index].updatedAt = Date()

        return commit(updated)
    }

    var failedItems: [DownloadQueueItem] {
        items.filter {
            $0.status == .failed
        }
    }

    var retryEligibleItems: [DownloadQueueItem] {
        items.filter {
            $0.canRetry
        }
    }

    var hasActiveTasks: Bool {
        summary.active > 0
    }

    var hasPendingTasks: Bool {
        summary.waiting > 0 ||
        summary.deferred > 0
    }
}
