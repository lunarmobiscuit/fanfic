import Foundation

/// Finds an iPad plugged into this Mac and copies FanFic's stories from it, using
/// Xcode's devicectl tool. That works for the FanFic build installed from Xcode,
/// so Xcode needs to be on this Mac.
enum iPadSync {
    struct Device: Equatable, Sendable {
        let id: String
        let name: String
    }

    enum Failure: LocalizedError {
        case noXcode
        case failed(String)
        var errorDescription: String? {
            switch self {
            case .noXcode: "Xcode isn't installed in Applications, and it's needed to copy from the iPad."
            case .failed(let message): message
            }
        }
    }

    static let appID = "com.luni.FicReader"
    static let supportPath = "Library/Application Support"
    static let storiesPath = supportPath + "/Stories"

    /// Xcode's devicectl, wherever Xcode is.
    static var tool: URL? {
        var folders = ["/Applications/Xcode.app/Contents/Developer", "/Applications/Xcode-beta.app/Contents/Developer"]
        if let chosen = ProcessInfo.processInfo.environment["DEVELOPER_DIR"] { folders.insert(chosen, at: 0) }
        return folders.map { URL(filePath: $0).appending(path: "usr/bin/devicectl") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// iPads joined to this Mac by a cable.
    static func connectediPads() async throws -> [Device] {
        let output = FileManager.default.temporaryDirectory.appending(path: "fanfic-devices-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: output) }
        try await run(["list", "devices", "--quiet", "--json-output", output.path])
        let list = try JSONDecoder().decode(DeviceList.self, from: Data(contentsOf: output))
        return list.result.devices.compactMap { device in
            guard device.hardwareProperties?.reality == "physical",
                  device.hardwareProperties?.deviceType == "iPad",
                  device.connectionProperties?.transportType == "wired"
            else { return nil }
            return Device(id: device.hardwareProperties?.udid ?? device.identifier,
                          name: device.deviceProperties?.name ?? "iPad")
        }
    }

    /// Copies the iPad's Stories folder into a new temporary folder and returns it.
    static func copyStories(from device: Device) async throws -> URL {
        let destination = FileManager.default.temporaryDirectory.appending(path: "fanfic-sync-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let stories = destination.appending(path: "Stories")
        do {
            try await run(["device", "copy", "from", "--quiet", "--device", device.id,
                           "--domain-type", "appDataContainer", "--domain-identifier", appID,
                           "--source", storiesPath, "--destination", stories.path])
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
        return stories
    }

    /// Leaves a library file for the iPad app to merge, then opens the app so it does. Opening
    /// it fails if the iPad is locked; the file then waits until the app is next opened.
    static func send(_ file: URL, to device: Device) async throws {
        try await run(["device", "copy", "to", "--quiet", "--device", device.id,
                       "--domain-type", "appDataContainer", "--domain-identifier", appID,
                       "--source", file.path, "--destination", supportPath + "/" + ImportResult.importName])
        try? await run(["device", "process", "launch", "--quiet", "--device", device.id, appID])
    }

    /// What the iPad app last left as the result of a file, if anything.
    static func importResult(from device: Device) async -> ImportResult? {
        let copy = FileManager.default.temporaryDirectory.appending(path: "fanfic-result-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: copy) }
        try? await run(["device", "copy", "from", "--quiet", "--device", device.id,
                        "--domain-type", "appDataContainer", "--domain-identifier", appID,
                        "--source", supportPath + "/" + ImportResult.resultName, "--destination", copy.path])
        return (try? Data(contentsOf: copy)).flatMap { try? JSONDecoder().decode(ImportResult.self, from: $0) }
    }

    /// Runs devicectl off the main thread and throws its message if it fails.
    private static func run(_ arguments: [String]) async throws {
        guard let tool else { throw Failure.noXcode }
        let log = FileManager.default.temporaryDirectory.appending(path: "fanfic-devicectl-\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: log) }
        let handle = try FileHandle(forWritingTo: log)
        defer { try? handle.close() }

        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        process.standardOutput = handle
        process.standardError = handle
        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch { continuation.resume(throwing: error) }
        }
        guard status == 0 else {
            let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            let message = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                .first { $0.hasPrefix("ERROR:") }.map { String($0.dropFirst(6)).trimmingCharacters(in: .whitespaces) }
            throw Failure.failed(message ?? "devicectl stopped with code \(status).")
        }
    }

    // Just the parts of devicectl's device list that are used here.
    private struct DeviceList: Decodable {
        struct Result: Decodable { let devices: [Entry] }
        struct Entry: Decodable {
            struct Hardware: Decodable { let reality: String?; let deviceType: String?; let udid: String? }
            struct Connection: Decodable { let transportType: String? }
            struct Properties: Decodable { let name: String? }
            let identifier: String
            let hardwareProperties: Hardware?
            let connectionProperties: Connection?
            let deviceProperties: Properties?
        }
        let result: Result
    }
}
