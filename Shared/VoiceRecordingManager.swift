//
//  VoiceRecordingManager.swift
//  WhisperKeyboard
//
//  Created by Aryan Rogye on 7/7/26.
//


//
//  VoiceRecordingManager.swift
//  Shermy
//
//  Created by Aryan Rogye on 6/11/26.
//

import SwiftUI
import AVFoundation
@preconcurrency import WhisperKit

@Observable
@MainActor
final class VoiceRecordingManager {

    private let recorder = VoiceProcessingRecorder()
    private let transcriber = WhisperKitVideoTranscriber()

    var isRecording = false
    var isTranscribing = false
    var level: Float = 0
    var transcribedText = ""
    var error: String?
    var showError = false
    var isStartingRecording = false
    var lastSavedRecordingURL: URL?

    private var operationTask: Task<Void, Never>?
    private var operationGeneration = 0

    init() {
        prepareTranscriber()
    }

    func prepareTranscriber() {
        Task {
            do {
                try await transcriber.prepareModel()
            } catch {
                self.error = error.localizedDescription
                self.showError = true
            }
        }
    }

    /// Teardown only. Does NOT transcribe.
    func stopRecording() {
        let previousOperation = operationTask
        previousOperation?.cancel()

        let generation = beginNewOperation()
        isRecording = false
        isStartingRecording = false
        isTranscribing = false
        level = 0

        operationTask = Task {
            await previousOperation?.value
            guard !Task.isCancelled else { return }

            _ = await recorder.stop()
            finishOperation(generation)
        }
    }

    func toggleRecording() {
        if isRecording {
            finishRecording()
        } else if isStartingRecording || isTranscribing {
            return
        } else {
            startRecording()
        }
    }

    func startRecordingIfNeeded() {
        guard !isRecording, !isStartingRecording, !isTranscribing else {
            return
        }

        startRecording()
    }

    private func startRecording() {
        let previousOperation = operationTask
        let generation = beginNewOperation()

        isStartingRecording = true
        isRecording = false
        level = 0
        transcribedText = ""
        lastSavedRecordingURL = nil

        operationTask = Task { [weak self] in
            guard let self else { return }
            await previousOperation?.value
            guard isCurrentOperation(generation) else { return }

            do {
                recorder.onLevel = { [weak self] level in
                    self?.level = level
                }

                try await recorder.start()

                guard isCurrentOperation(generation) else { return }

                isStartingRecording = false
                isRecording = true
                error = nil
            } catch {
                guard isCurrentOperation(generation) else { return }

                isStartingRecording = false
                self.error = error.localizedDescription
                self.showError = true
            }

            finishOperation(generation)
        }
    }

    private func finishRecording() {
        guard isRecording, !isTranscribing else { return }

        let previousOperation = operationTask
        let generation = beginNewOperation()

        isRecording = false
        isStartingRecording = false
        isTranscribing = true
        level = 0

        operationTask = Task {
            await previousOperation?.value
            guard isCurrentOperation(generation) else { return }

            guard let audioURL = await recorder.stop() else {
                finishTranscription(generation)
                return
            }

            guard isCurrentOperation(generation) else { return }

            do {
                let transcript = try await transcriber.transcribe(audioURL: audioURL)

                guard isCurrentOperation(generation) else { return }

                let text = transcript.lines.map(\.text).joined(separator: " ")
                transcribedText = text

                let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedText.isEmpty {
                    lastSavedRecordingURL = try KeyboardRecordingStore.save(
                        KeyboardRecording(text: trimmedText)
                    )
                }
            } catch {
                guard isCurrentOperation(generation) else { return }
                self.error = error.localizedDescription
                self.showError = true
            }

            finishTranscription(generation)
        }
    }
}

private extension VoiceRecordingManager {
    /// Invalidates stale work and returns the identity of the new operation.
    func beginNewOperation() -> Int {
        operationGeneration &+= 1
        return operationGeneration
    }

    func isCurrentOperation(_ generation: Int) -> Bool {
        generation == operationGeneration && !Task.isCancelled
    }

    func finishOperation(_ generation: Int) {
        guard generation == operationGeneration else { return }
        operationTask = nil
    }

    func finishTranscription(_ generation: Int) {
        guard generation == operationGeneration else { return }
        isTranscribing = false
        operationTask = nil
    }
}
