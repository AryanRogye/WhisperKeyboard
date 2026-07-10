//
//  Transcript.swift
//  WhisperKeyboard
//
//  Created by Aryan Rogye on 7/7/26.
//

import Foundation

public struct Transcript: Codable {
    public let id: String
    public let lines: [Line]
    public let title: String

    public var formattedTranscript: String {
        lines
            .map {
                "[\($0.formattedTime)] \($0.text)"
            }
            .joined(separator: "\n")
    }
}

public struct Line: Codable {
    public let startMs: Int
    public let text: String

    public var formattedTime: String {
        let totalSeconds = startMs / 1000

        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60

        if hours > 0 {
            return String(
                format: "%d:%02d:%02d",
                hours,
                minutes,
                seconds
            )
        }

        return String(
            format: "%02d:%02d",
            minutes,
            seconds
        )
    }
}
