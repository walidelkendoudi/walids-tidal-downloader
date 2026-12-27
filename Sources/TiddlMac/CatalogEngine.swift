// DISCOGRAPHY_TIMEOUT_V1
import Foundation
import Darwin

enum CatalogEngineError: LocalizedError {
    case missingBackend
    case timeout
    case failed(String)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .missingBackend:
            return "The embedded catalog backend is missing."
        case .timeout:
            return "The catalog request timed out."
        case .failed(let message):
            return message
        case .emptyResponse:
            return "The catalog returned an empty response."
        }
    }
}

enum CatalogEngine {

    nonisolated static func request(
        executable: URL,
        arguments: [String],
        query: String
    ) async throws -> Data {

        let worker = Task.detached(
            priority: .userInitiated
        ) {
            try await execute(
                executable: executable,
                arguments: arguments + [query]
            )
        }

        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    nonisolated private static func execute(
        executable: URL,
        arguments: [String]
    ) async throws -> Data {

        try Task.checkCancellation()

        let directory = FileManager.default
            .temporaryDirectory
            .appendingPathComponent(
                "walids-catalog-\(UUID().uuidString)",
                isDirectory: true
            )

        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )

        defer {
            try? FileManager.default.removeItem(
                at: directory
            )
        }

        let stdoutURL = directory
            .appendingPathComponent("stdout.json")

        let stderrURL = directory
            .appendingPathComponent("stderr.log")

        try Data().write(to: stdoutURL)
        try Data().write(to: stderrURL)

        let stdout = try FileHandle(
            forWritingTo: stdoutURL
        )

        let stderr = try FileHandle(
            forWritingTo: stderrURL
        )

        defer {
            try? stdout.close()
            try? stderr.close()
        }

        let process = Process()

        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = stdout
        process.standardError = stderr
        process.standardInput = FileHandle.nullDevice

        try process.run()

        let clock = ContinuousClock()
        let deadline = clock.now.advanced(
            by: .seconds(
            arguments.last?.hasPrefix("discography:") == true
            ? 900
            : 60
        )
        )

        do {
            while process.isRunning {
                try Task.checkCancellation()

                if clock.now >= deadline {
                    throw CatalogEngineError.timeout
                }

                try await Task.sleep(
                    for: .milliseconds(100)
                )
            }

            try Task.checkCancellation()

        } catch {
            if process.isRunning {
                process.terminate()

                for _ in 0..<10 {
                    if !process.isRunning {
                        break
                    }

                    usleep(100_000)
                }

                if process.isRunning {
                    Darwin.kill(
                        process.processIdentifier,
                        SIGKILL
                    )
                }
            }

            process.waitUntilExit()
            throw error
        }

        process.waitUntilExit()

        try stdout.synchronize()
        try stderr.synchronize()

        guard process.terminationStatus == 0 else {
            let message = (
                try? String(
                    contentsOf: stderrURL,
                    encoding: .utf8
                )
            ) ?? ""

            let cleaned = message.trimmingCharacters(
                in: .whitespacesAndNewlines
            )

            throw CatalogEngineError.failed(
                cleaned.isEmpty
                    ? "Catalog request failed."
                    : String(cleaned.suffix(2000))
            )
        }

        let data = try Data(
            contentsOf: stdoutURL
        )

        guard !data.isEmpty else {
            throw CatalogEngineError.emptyResponse
        }

        return data
    }
}
