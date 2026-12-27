import Foundation

// DOWNLOAD_QUEUE_MODEL_V1

enum DownloadTaskStatus: String, Codable, CaseIterable {
    case waiting
    case downloading
    case deferred
    case completed
    case failed
    case cancelled
    case interrupted

    var title: String {
        rawValue.capitalized
    }
}

struct DownloadQueueItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()

    let resource: String
    let title: String

    var artist: String = ""
    var album: String = ""

    var status: DownloadTaskStatus = .waiting
    var attempts: Int = 0
    var maximumRetries: Int = 2

    var progress: Double = 0
    var errorMessage: String? = nil
    var outputPath: String? = nil

    var retryable: Bool = false

    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    var canRetry: Bool {
        retryable &&
        (status == .failed ||
         status == .deferred ||
         status == .interrupted)
    }

    var canAutomaticallyRetry: Bool {
        retryable &&
        status == .deferred &&
        attempts > 0 &&
        attempts <= maximumRetries
    }

    var normalizedProgress: Double {
        guard progress.isFinite else { return 0 }
        return min(max(progress, 0), 1)
    }
}

struct DownloadQueueSummary: Equatable {
    let total: Int
    let completed: Int
    let failed: Int
    let active: Int
    let waiting: Int
    let deferred: Int
    let cancelled: Int
    let interrupted: Int

    init(items: [DownloadQueueItem]) {
        total = items.count
        completed = items.filter {
            $0.status == .completed
        }.count
        failed = items.filter {
            $0.status == .failed
        }.count
        active = items.filter {
            $0.status == .downloading
        }.count
        waiting = items.filter {
            $0.status == .waiting
        }.count
        deferred = items.filter {
            $0.status == .deferred
        }.count
        cancelled = items.filter {
            $0.status == .cancelled
        }.count
        interrupted = items.filter {
            $0.status == .interrupted
        }.count
    }

    var successfulFraction: Double {
        guard total > 0 else { return 0 }
        return Double(completed) / Double(total)
    }

    var allSuccessful: Bool {
        total > 0 && completed == total
    }
}
