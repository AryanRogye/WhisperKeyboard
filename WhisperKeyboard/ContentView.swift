//
//  ContentView.swift
//  WhisperKeyboard
//
//  Created by Aryan Rogye on 7/7/26.
//

import SwiftUI

struct ContentView: View {
    
    @Bindable var voiceRecorder: VoiceRecordingManager
    
    var body: some View {
        NavigationStack {
            Form {
                HStack {
                    Spacer()
                    Button {
                        voiceRecorder.toggleRecording()
                    } label: {
                        Image(systemName: voiceRecorder.isRecording ? "stop.fill" : "mic")
                            .fontWeight(.black)
                            .foregroundStyle(.white)
                            .padding()
                            .background(.red, in: .circle)
                    }
                    Spacer()
                }
                if voiceRecorder.isTranscribing {
                    ProgressView()
                } else if !voiceRecorder.transcribedText.isEmpty {
                    Text(voiceRecorder.transcribedText)
                }
            }
            .navigationTitle("Home")
        }
        .alert(isPresented: $voiceRecorder.showError) {
            Alert(
                title: Text("Error"),
                message: Text("\(voiceRecorder.error, default: "Unknown Error")")
            )
        }
    }
}

#Preview {
    ContentView(voiceRecorder: VoiceRecordingManager())
}
