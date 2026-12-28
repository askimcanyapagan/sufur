import Foundation

public struct CommandError: Error, LocalizedError {
    public let command: String
    public let status: Int32
    public let message: String
    public var errorDescription: String? { "\(command) (\(status)): \(message)" }
}

enum Shell {
    /// Runs a system tool by absolute path, without a shell, and returns stdout.
    static func run(_ path: String, _ arguments: [String]) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        // stderr goes to a file so that a full pipe can never block the tool.
        let errorURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sufur-\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: errorURL.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: errorURL) }
        process.standardError = try FileHandle(forWritingTo: errorURL)
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let text = (try? String(contentsOf: errorURL, encoding: .utf8)) ?? ""
            throw CommandError(command: (path as NSString).lastPathComponent,
                               status: process.terminationStatus,
                               message: text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return data
    }

    /// Runs a long tool, calling `poll` a few times a second. Stops it when the task is cancelled.
    static func runLong(_ tool: URL, _ arguments: [String], poll: (_ output: String) -> Void) throws {
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sufur-\(UUID().uuidString).out")
        FileManager.default.createFile(atPath: outputURL.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: outputURL) }
        process.standardOutput = try FileHandle(forWritingTo: outputURL)
        let reader = try FileHandle(forReadingFrom: outputURL)
        defer { try? reader.close() }
        let errorURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sufur-\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: errorURL.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: errorURL) }
        process.standardError = try FileHandle(forWritingTo: errorURL)
        try process.run()
        while process.isRunning {
            if Task.isCancelled { process.terminate(); process.waitUntilExit(); throw CancellationError() }
            // Only the end matters: tools rewrite their progress line over and over.
            let end = (try? reader.seekToEnd()) ?? 0
            try? reader.seek(toOffset: end > 2048 ? end - 2048 : 0)
            poll(String(decoding: (try? reader.readToEnd()) ?? Data(), as: UTF8.self))
            Thread.sleep(forTimeInterval: 0.3)
        }
        guard process.terminationStatus == 0 else {
            let text = (try? String(contentsOf: errorURL, encoding: .utf8)) ?? ""
            throw CommandError(command: tool.lastPathComponent, status: process.terminationStatus,
                               message: String(text.suffix(500)))
        }
    }

    static func plist(_ path: String, _ arguments: [String]) throws -> [String: Any] {
        let data = try run(path, arguments)
        let object = try PropertyListSerialization.propertyList(from: data, format: nil)
        return object as? [String: Any] ?? [:]
    }
}
