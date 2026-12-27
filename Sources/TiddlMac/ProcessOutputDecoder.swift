import Foundation

// SAFE_OUTPUT_DECODER_V1
struct ProcessOutputDecoder {
    private var pending = Data()

    mutating func append(_ data: Data) -> [String] {
        pending.append(data)

        var lines: [String] = []

        while let newline = pending.firstIndex(of: 10) {
            let line = pending[..<newline]
            lines.append(String(decoding: line, as: UTF8.self))
            pending.removeSubrange(...newline)
        }

        return lines
    }

    mutating func finish() -> [String] {
        guard !pending.isEmpty else { return [] }

        let line = String(decoding: pending, as: UTF8.self)
        pending.removeAll()

        return [line]
    }
}
