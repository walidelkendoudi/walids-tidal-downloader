import Foundation

// STRUCTURED_QUEUE_PROGRESS_V1
struct QueueProgress: Decodable, Equatable {
    let total: Int
    let processed: Int
    let completed: Int
    let failed: Int

    var isValid: Bool {
        total > 0 &&
        processed >= 0 &&
        processed <= total &&
        completed >= 0 &&
        completed <= processed &&
        failed >= 0 &&
        failed == processed - completed
    }

    var fraction: Double {
        guard isValid else { return 0 }
        return Double(processed) / Double(total)
    }

    var remaining: Int {
        guard isValid else { return 0 }
        return total - processed
    }

    var summary: String {
        "\(processed)/\(total) processed"
    }

    static func parse(_ line: String) -> QueueProgress? {
        let prefix = "WALID_PROGRESS:"
        guard line.hasPrefix(prefix) else { return nil }

        let data = Data(line.dropFirst(prefix.count).utf8)

        guard let event = try? JSONDecoder().decode(
            QueueProgress.self, from: data
        ), event.isValid else {
            return nil
        }

        return event
    }
}
