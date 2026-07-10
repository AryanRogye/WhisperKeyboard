//
//  WhisperKeyboardApp.swift
//  WhisperKeyboard
//
//  Created by Aryan Rogye on 7/7/26.
//

import SwiftUI
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    let launchCoordinator = QuickRecordLaunchCoordinator()
    let voiceRecorder = VoiceRecordingManager()

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        try? KeyboardRecordingStore.deleteAllRecordings()
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(
            name: nil,
            sessionRole: connectingSceneSession.role
        )
        config.delegateClass = SceneDelegate.self
        return config
    }
}

@MainActor
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    private var appDelegate: AppDelegate {
        guard let appDelegate = UIApplication.shared.delegate as? AppDelegate else {
            assertionFailure("Expected AppDelegate to be UIApplication.shared.delegate")
            return AppDelegate()
        }

        return appDelegate
    }

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else {
            return
        }

        let rootView = WhisperKeyboardRootView(
            voiceRecorder: appDelegate.voiceRecorder,
            launchCoordinator: appDelegate.launchCoordinator
        )
        let rootViewController = UIHostingController(rootView: rootView)
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = rootViewController
        self.window = window
        window.makeKeyAndVisible()

        connectionOptions.urlContexts.forEach { context in
            appDelegate.launchCoordinator.handleIncomingURL(context.url)
        }
        appDelegate.launchCoordinator.appDidBecomeActive(retryCount: 8)
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        appDelegate.launchCoordinator.appDidBecomeActive(retryCount: 8)
    }

    func scene(
        _ scene: UIScene,
        openURLContexts URLContexts: Set<UIOpenURLContext>
    ) {
        URLContexts.forEach { context in
            appDelegate.launchCoordinator.handleIncomingURL(context.url)
        }
    }
}

@MainActor
@Observable
final class QuickRecordLaunchCoordinator {
    private let appGroupIdentifier = "group.aryanrogye.WhisperKeyboard"
    private let recordingRequestFileName = "recording_request.json"
    private let recordingRequestTimeout: TimeInterval = 10

    var showQuickRecord = false
    var quickRecordSessionID = UUID()

    func appDidBecomeActive(retryCount: Int = 0) {
        guard consumeFreshRecordingRequest() else {
            guard retryCount > 0 else { return }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.appDidBecomeActive(retryCount: retryCount - 1)
            }
            return
        }

        presentQuickRecord()
    }

    func handleIncomingURL(_ url: URL) {
        guard url.scheme == "whisperkeyboard" else {
            return
        }

        let action = url.host ?? url.pathComponents.dropFirst().first
        guard action == "record_voice" else {
            return
        }

        if consumeFreshRecordingRequest() {
            presentQuickRecord()
        }
    }

    private func presentQuickRecord() {
        quickRecordSessionID = UUID()
        showQuickRecord = true
    }

    private func consumeFreshRecordingRequest() -> Bool {
        consumeRecordingRequestMarker()
    }

    private func consumeRecordingRequestMarker() -> Bool {
        guard let appGroupContainer = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) else {
            return false
        }

        let requestURL = appGroupContainer.appendingPathComponent(
            recordingRequestFileName,
            isDirectory: false
        )

        guard FileManager.default.fileExists(atPath: requestURL.path) else {
            return false
        }

        do {
            let data = try Data(contentsOf: requestURL)
            let bridge = try JSONDecoder().decode(KeyboardAppBridge.self, from: data)
            try FileManager.default.removeItem(at: requestURL)

            guard bridge.openRecorder else { return false }

            let requestAge = Date().timeIntervalSince1970 - bridge.timestamp
            return bridge.timestamp > 0 && requestAge <= recordingRequestTimeout
        } catch {
            try? FileManager.default.removeItem(at: requestURL)
            return false
        }
    }
}

struct WhisperKeyboardRootView: View {
    @Bindable var voiceRecorder: VoiceRecordingManager
    @Bindable var launchCoordinator: QuickRecordLaunchCoordinator

    var body: some View {
        ContentView(voiceRecorder: voiceRecorder)
            .sheet(isPresented: $launchCoordinator.showQuickRecord) {
                QuickRecord(voiceRecorder: voiceRecorder)
                    .id(launchCoordinator.quickRecordSessionID)
            }
    }
}

struct QuickRecord: View {
    @Bindable var voiceRecorder: VoiceRecordingManager
    @State private var didAutoStart = false
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                Spacer()

                ZStack {
                    Circle()
                        .fill(.red.opacity(0.14))
                        .frame(width: 164, height: 164)
                        .scaleEffect(voiceRecorder.isRecording ? 1 + CGFloat(voiceRecorder.level) * 0.32 : 1)
                        .animation(.spring(response: 0.22, dampingFraction: 0.72), value: voiceRecorder.level)

                    Button {
                        voiceRecorder.toggleRecording()
                    } label: {
                        Image(systemName: primaryButtonIcon)
                            .font(.system(size: 38, weight: .black))
                            .foregroundStyle(.white)
                            .frame(width: 112, height: 112)
                            .background(primaryButtonColor, in: Circle())
                            .shadow(color: primaryButtonColor.opacity(0.25), radius: 18, y: 10)
                    }
                    .disabled(voiceRecorder.isStartingRecording || voiceRecorder.isTranscribing)
                    .accessibilityLabel(primaryButtonAccessibilityLabel)
                }

                VStack(spacing: 10) {
                    Text(statusTitle)
                        .font(.title2.weight(.semibold))

                    Text(statusMessage)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 320)
                }

                if voiceRecorder.isTranscribing {
                    ProgressView()
                        .controlSize(.large)
                } else if !voiceRecorder.transcribedText.isEmpty {
                    Text(voiceRecorder.transcribedText)
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
                }

                Spacer()
            }
            .padding(24)
            .navigationTitle("Quick Record")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear {
            guard !didAutoStart else { return }
            didAutoStart = true
            voiceRecorder.startRecordingIfNeeded()
        }
        .alert(isPresented: $voiceRecorder.showError) {
            Alert(
                title: Text("Error"),
                message: Text("\(voiceRecorder.error, default: "Unknown Error")")
            )
        }
    }

    private var primaryButtonIcon: String {
        if voiceRecorder.isRecording {
            return "stop.fill"
        }

        return "mic.fill"
    }

    private var primaryButtonColor: Color {
        voiceRecorder.isRecording ? .red : .blue
    }

    private var primaryButtonAccessibilityLabel: String {
        voiceRecorder.isRecording ? "Stop recording" : "Start recording"
    }

    private var statusTitle: String {
        if voiceRecorder.isStartingRecording {
            return "Getting ready"
        }

        if voiceRecorder.isRecording {
            return "Recording"
        }

        if voiceRecorder.isTranscribing {
            return "Transcribing"
        }

        if voiceRecorder.lastSavedRecordingURL != nil {
            return "Saved"
        }

        return "Ready"
    }

    private var statusMessage: String {
        if voiceRecorder.isStartingRecording {
            return "Preparing the microphone."
        }

        if voiceRecorder.isRecording {
            return "Tap stop when you are done speaking."
        }

        if voiceRecorder.isTranscribing {
            return "Turning your voice into text."
        }

        if voiceRecorder.lastSavedRecordingURL != nil {
            return "The keyboard will insert it when you go back."
        }

        return "Tap the microphone to start."
    }
}
