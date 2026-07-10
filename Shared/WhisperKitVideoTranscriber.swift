//
//  WhisperKitVideoTranscriber.swift
//  Shermy
//
//  Created by Aryan Rogye on 6/2/26.
//

import Foundation
@preconcurrency import WhisperKit

typealias VideoDigestProgressHandler = @MainActor @Sendable (Double?) -> Void

nonisolated private struct TranscriptPayload: Encodable {
    let id: String
    let lines: [LinePayload]
    let title: String
}

nonisolated private struct LinePayload: Encodable {
    let startMs: Int
    let text: String
}

actor WhisperKitVideoTranscriber {
    private let appGroupIdentifier = "group.aryanrogye.WhisperKeyboard"
    private let defaultModelName = "base"
    private let modelStorageFolderName = "WhisperKit"

    private let modelName: String
    private var whisperKit: WhisperKit?

    init() {
        self.modelName = defaultModelName
    }

    /// Transcribes extracted audio into a Shermy transcript.
    ///
    /// This prepares the WhisperKit model automatically, so callers only need
    /// to call `prepareModel` first when they want to pre-download/pre-load the
    /// model before transcription starts.
    func transcribe(
        audioURL: URL,
        downloadProgress: VideoDigestProgressHandler? = nil,
        transcriptionProgress: VideoDigestProgressHandler? = nil
    ) async throws -> Transcript {
        try await prepareModel(downloadProgress: downloadProgress)
        try Task.checkCancellation()

        let title = transcriptTitle(for: audioURL)
        let results = try await transcribeAudio(
            at: audioURL,
            chunkingStrategy: .vad,
            progress: transcriptionProgress
        )

        try Task.checkCancellation()

        do {
            return try makeTranscript(
                from: results,
                title: title
            )
        } catch VideoDigestError.emptyTranscript {
            let fallbackResults = try await transcribeAudio(
                at: audioURL,
                chunkingStrategy: .none,
                progress: transcriptionProgress
            )

            return try makeTranscript(
                from: fallbackResults,
                title: title,
                allowEmpty: true
            )
        }
    }
}

// MARK: - Prepare WhisperKit Model

extension WhisperKitVideoTranscriber {
    /// Downloads and loads the configured WhisperKit model.
    ///
    /// Example:
    /// `try await transcriber.prepareModel { status(.downloadingModel($0)) }`
    func prepareModel(
        downloadProgress: VideoDigestProgressHandler? = nil
    ) async throws {
        guard whisperKit == nil else { return }

        try Task.checkCancellation()

        let downloadBase = try modelStorageDirectory()
        let modelFolder = try await downloadModel(
            to: downloadBase,
            progress: downloadProgress
        )

        try Task.checkCancellation()

        whisperKit = try await WhisperKit(
            whisperKitConfig(
                downloadBase: downloadBase,
                modelFolder: modelFolder
            )
        )

        await downloadProgress?(1.0)
    }
}

// MARK: - Resolve Model Storage

private extension WhisperKitVideoTranscriber {
    /// Returns app group storage for WhisperKit assets so the containing app
    /// and keyboard extension can use the same downloaded model.
    func modelStorageDirectory() throws -> URL {
        let fileManager = FileManager.default

        guard let appGroupContainer = fileManager.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) else {
            throw VideoDigestError.modelStorageUnavailable
        }

        var directory = appGroupContainer
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent(modelStorageFolderName, isDirectory: true)
            .appendingPathComponent(modelName, isDirectory: true)

        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )

        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try directory.setResourceValues(resourceValues)

        return directory
    }
}

// MARK: - Download And Configure Model

private extension WhisperKitVideoTranscriber {
    func downloadModel(
        to downloadBase: URL,
        progress: VideoDigestProgressHandler?
    ) async throws -> URL {
        try await WhisperKit.download(
            variant: modelName,
            downloadBase: downloadBase,
            progressCallback: downloadProgressCallback(progress)
        )
    }

    func whisperKitConfig(
        downloadBase: URL,
        modelFolder: URL
    ) -> WhisperKitConfig {
        WhisperKitConfig(
            model: modelName,
            downloadBase: downloadBase,
            modelFolder: modelFolder.path,
            tokenizerFolder: downloadBase,
            verbose: false,
            prewarm: false,
            load: true,
            download: false
        )
    }

    /// Transcribes once using the requested chunking strategy.
    ///
    /// VAD is normally faster and cleaner, but a few videos can be segmented too
    /// aggressively. Retrying with `.none` keeps the current path intact while
    /// giving those edge cases one conservative fallback.
    func transcribeAudio(
        at audioURL: URL,
        chunkingStrategy: ChunkingStrategy,
        progress: VideoDigestProgressHandler?
    ) async throws -> [TranscriptionResult] {
        try await loadedWhisperKit().transcribe(
            audioPath: audioURL.path,
            decodeOptions: decodingOptions(chunkingStrategy: chunkingStrategy),
            callback: transcriptionCallback(progress)
        )
    }

    func decodingOptions(chunkingStrategy: ChunkingStrategy) -> DecodingOptions {
        DecodingOptions(
            verbose: false,
            task: .transcribe,
            skipSpecialTokens: true,
            withoutTimestamps: false,
            wordTimestamps: false,
            chunkingStrategy: chunkingStrategy
        )
    }

    func loadedWhisperKit() throws -> WhisperKit {
        guard let whisperKit else {
            throw VideoDigestError.audioExportUnavailable
        }

        return whisperKit
    }
}

// MARK: - Report Progress

private extension WhisperKitVideoTranscriber {
    func downloadProgressCallback(
        _ progressHandler: VideoDigestProgressHandler?
    ) -> ProgressCallback? {
        guard let progressHandler else { return nil }

        return { progress in
            let fraction = progress.totalUnitCount > 0
                ? progress.fractionCompleted
                : nil

            Task { @MainActor in
                progressHandler(fraction)
            }
        }
    }

    func transcriptionCallback(
        _ progressHandler: VideoDigestProgressHandler?
    ) -> TranscriptionCallback {
        { _ in
            guard let progressHandler else {
                return !Task.isCancelled
            }

            Task { @MainActor in
                progressHandler(nil)
            }

            return !Task.isCancelled
        }
    }
}

// MARK: - Build Shermy Transcript

private extension WhisperKitVideoTranscriber {
    func makeTranscript(
        from results: [TranscriptionResult],
        title: String,
        allowEmpty: Bool = false
    ) throws -> Transcript {
        let lines = transcriptLines(from: results)

        guard allowEmpty || !lines.isEmpty else {
            throw VideoDigestError.emptyTranscript
        }

        let payload = TranscriptPayload(
            id: UUID().uuidString,
            lines: lines,
            title: title
        )

        // ShermyCore's Transcript currently has Codable public API but no
        // public memberwise initializer, so app-target services bridge through
        // JSON until Core exposes direct initializers.
        let data = try JSONEncoder().encode(payload)
        return try JSONDecoder().decode(Transcript.self, from: data)
    }

    func transcriptLines(from results: [TranscriptionResult]) -> [LinePayload] {
        results
            .flatMap(\.segments)
            .sorted { $0.start < $1.start }
            .compactMap(linePayload)
    }

    func linePayload(from segment: TranscriptionSegment) -> LinePayload? {
        guard let text = transcriptText(from: segment) else {
            return nil
        }

        return LinePayload(
            startMs: startMilliseconds(for: segment),
            text: text
        )
    }

    /// Removes Whisper control tokens that can leak from music/no-speech
    /// segments and drops pure non-speech labels like `[MUSIC]`.
    func transcriptText(from segment: TranscriptionSegment) -> String? {
        let text = segment.text
            .replacingOccurrences(
                of: #"<\|[^|]+\|>"#,
                with: "",
                options: .regularExpression
            )
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !text.isEmpty, !isNonSpeechMarker(text) else {
            return nil
        }

        return text
    }

    func isNonSpeechMarker(_ text: String) -> Bool {
        switch text.uppercased() {
        case "[MUSIC]", "(MUSIC)", "MUSIC":
            return true
        default:
            return false
        }
    }

    func startMilliseconds(for segment: TranscriptionSegment) -> Int {
        max(0, Int((segment.start * 1_000).rounded()))
    }

    func transcriptTitle(for audioURL: URL) -> String {
        audioURL.deletingPathExtension().lastPathComponent
    }
}

//
//  VideoDigestError.swift
//  Shermy
//
//  Created by Aryan Rogye on 6/2/26.
//

import Foundation

public enum VideoDigestError: Error, LocalizedError, Equatable {
    case noAudioTrack
    case audioExportUnavailable
    case audioExportFailed(String)
    case modelStorageUnavailable
    case emptyTranscript
    
    public var errorDescription: String? {
        switch self {
        case .noAudioTrack:
            return "This video does not contain an audio track."
        case .audioExportUnavailable:
            return "Shermy could not prepare the video's audio for transcription."
        case .audioExportFailed(let message):
            return "Audio extraction failed: \(message)"
        case .modelStorageUnavailable:
            return "Shermy could not create storage for the transcription model."
        case .emptyTranscript:
            return "No spoken transcript was found in this video."
        }
    }
}
