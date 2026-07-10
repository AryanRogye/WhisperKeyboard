//
//  KeyboardAppBridge.swift
//  WhisperKeyboard
//
//  Created by Aryan Rogye on 7/8/26.
//

import Foundation

struct KeyboardAppBridge: Codable {
    let openRecorder: Bool
    let timestamp: TimeInterval
}

struct KeyboardRecording: Codable, Equatable {
    let text: String
}

enum KeyboardRecordingStore {
    static let appGroupIdentifier = "group.aryanrogye.WhisperKeyboard"

    private static let recordingsFolderName = "Recordings"

    static func save(_ recording: KeyboardRecording) throws -> URL {
        let directory = try recordingsDirectory()
        let filename = "recording-\(Int(Date().timeIntervalSince1970 * 1_000)).json"
        let fileURL = directory.appendingPathComponent(filename, isDirectory: false)
        let data = try JSONEncoder().encode(recording)

        try data.write(to: fileURL, options: .atomic)
        try deleteAllRecordings(except: fileURL)
        return fileURL
    }

    static func latestRecording() throws -> KeyboardRecording? {
        guard let fileURL = try latestRecordingURL() else {
            return nil
        }

        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode(KeyboardRecording.self, from: data)
    }

    static func latestRecordingURL() throws -> URL? {
        let directory = try recordingsDirectory()
        let fileManager = FileManager.default

        guard fileManager.fileExists(atPath: directory.path) else {
            return nil
        }

        let fileURLs = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )

        return try fileURLs
            .filter { $0.pathExtension == "json" }
            .max { lhs, rhs in
                try modificationDate(for: lhs) < modificationDate(for: rhs)
            }
    }

    static func deleteRecording(at fileURL: URL) throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return
        }

        try FileManager.default.removeItem(at: fileURL)
    }

    static func deleteAllRecordings() throws {
        try deleteAllRecordings(except: nil)
    }

    private static func deleteAllRecordings(except protectedFileURL: URL?) throws {
        let directory = try recordingsDirectory()
        let fileURLs = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )

        for fileURL in fileURLs where fileURL.pathExtension == "json" {
            if fileURL.standardizedFileURL == protectedFileURL?.standardizedFileURL {
                continue
            }

            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    private static func recordingsDirectory() throws -> URL {
        guard let appGroupContainer = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) else {
            throw CocoaError(.fileNoSuchFile)
        }

        let directory = appGroupContainer.appendingPathComponent(
            recordingsFolderName,
            isDirectory: true
        )

        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )

        return directory
    }

    private static func modificationDate(for fileURL: URL) throws -> Date {
        let values = try fileURL.resourceValues(forKeys: [.contentModificationDateKey])
        return values.contentModificationDate ?? .distantPast
    }
}
