//
//  KeyboardViewController.swift
//  WhisperKeyboard_KeyboardExtension
//
//  Created by Aryan Rogye on 7/7/26.
//

import UIKit
import SwiftUI

private final class KeyboardInputView: UIInputView {
    override init(frame: CGRect, inputViewStyle: UIInputView.Style) {
        super.init(frame: frame, inputViewStyle: inputViewStyle)
        configure()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }
    
    override func didMoveToWindow() {
        super.didMoveToWindow()
        configure()
    }
    
    private func configure() {
        backgroundColor = .clear
        isOpaque = false
        layer.isOpaque = false
        clearsContextBeforeDrawing = true
    }
}

class KeyboardViewController: UIInputViewController {
    
    private let appGroupIdentifier = "group.aryanrogye.WhisperKeyboard"
    private let hostAppBundleIdentifier = "com.aryanrogye.WhisperKeyboard"
    private let recordingRequestFileName = "recording_request.json"
    private let keyboardState = KeyboardState()

    private var hostingController: UIHostingController<KeyboardRootView>?
    private var heightConstraint: NSLayoutConstraint?
    
    override func loadView() {
        view = KeyboardInputView(frame: .zero, inputViewStyle: .default)
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.layer.isOpaque = false
        inputView?.backgroundColor = .clear
        inputView?.isOpaque = false
        inputView?.layer.isOpaque = false
        
        let rootView = KeyboardRootView(
            keyboardState: keyboardState,
            openApp: { [weak self] in
                self?.openContainingApp()
            },
            insertText: { [weak self] text in
                self?.textDocumentProxy.insertText(text)
            },
            deleteText: { [weak self] in
                self?.textDocumentProxy.deleteBackward()
            },
            nextKeyboard: { [weak self] in
                guard let self else { return }
                self.advanceToNextInputMode()
            },
            setKeyboardHeight: { [weak self] height in
                guard let self else { return }
                self.heightConstraint?.constant = height
                self.view.setNeedsLayout()
            }
        )
        
        let hosting = UIHostingController(rootView: rootView)
        self.hostingController = hosting
        
        addChild(hosting)
        view.addSubview(hosting.view)
        hosting.didMove(toParent: self)
        
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        hosting.view.backgroundColor = .clear
        hosting.view.isOpaque = false
        hosting.view.layer.isOpaque = false
        
        let heightConstraint = view.heightAnchor.constraint(equalToConstant: 244)
        heightConstraint.priority = .defaultHigh
        self.heightConstraint = heightConstraint
        
        NSLayoutConstraint.activate([
            hosting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hosting.view.topAnchor.constraint(equalTo: view.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            heightConstraint
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        keyboardState.refreshLatestRecording()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        keyboardState.refreshLatestRecording()
    }

    private func openContainingApp() {
        guard writeRecordingRequestMarker() else {
            textDocumentProxy.insertText("[Could not prepare recording request]")
            return
        }
        
        if openUsingLaunchServicesWorkspace() {
            return
        }

        textDocumentProxy.insertText("[Could not open WhisperKeyboard]")
    }

    private func writeRecordingRequestMarker() -> Bool {
        guard let appGroupContainer = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) else {
            return false
        }
        
        let requestURL = appGroupContainer.appendingPathComponent(
            recordingRequestFileName,
            isDirectory: false
        )
        let bridge = KeyboardAppBridge(
            openRecorder: true,
            timestamp: Date().timeIntervalSince1970
        )
        
        do {
            let data = try JSONEncoder().encode(bridge)
            try data.write(to: requestURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private func openUsingLaunchServicesWorkspace() -> Bool {
        guard
            let workspaceClass = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type
        else {
            return false
        }

        let defaultWorkspaceSelector = NSSelectorFromString("defaultWorkspace")
        guard
            workspaceClass.responds(to: defaultWorkspaceSelector),
            let unmanagedWorkspace = workspaceClass.perform(defaultWorkspaceSelector)
        else {
            return false
        }

        let workspace = unmanagedWorkspace.takeUnretainedValue()
        let openSelector = NSSelectorFromString("openApplicationWithBundleID:")

        guard workspace.responds(to: openSelector) else {
            return false
        }

        let result = workspace.perform(
            openSelector,
            with: hostAppBundleIdentifier as NSString
        )

        return result != nil
    }
}

@Observable
@MainActor
final class KeyboardState {
    private let lastInsertedRecordingKey = "lastInsertedRecordingFileName"

    var latestRecording: KeyboardRecording?
    var latestRecordingFileURL: URL?
    var latestRecordingText: String?
    var latestRecordingError: String?
    var latestRecordingWasInserted = false

    func refreshLatestRecording() {
        do {
            guard let fileURL = try KeyboardRecordingStore.latestRecordingURL() else {
                latestRecording = nil
                latestRecordingFileURL = nil
                latestRecordingText = nil
                latestRecordingError = nil
                latestRecordingWasInserted = false
                return
            }

            let data = try Data(contentsOf: fileURL)
            let recording = try JSONDecoder().decode(KeyboardRecording.self, from: data)
            latestRecording = recording
            latestRecordingFileURL = fileURL
            latestRecordingText = recording.text
            latestRecordingError = nil
            latestRecordingWasInserted = fileURL.lastPathComponent == lastInsertedRecordingFileName()
        } catch {
            latestRecordingError = error.localizedDescription
        }
    }

    func markInserted(fileURL: URL) {
        userDefaults()?.set(
            fileURL.lastPathComponent,
            forKey: lastInsertedRecordingKey
        )
        latestRecordingWasInserted = true
    }

    func clearLatestRecording() {
        if let latestRecordingFileURL {
            try? KeyboardRecordingStore.deleteRecording(at: latestRecordingFileURL)
        }

        latestRecording = nil
        latestRecordingFileURL = nil
        latestRecordingText = nil
        latestRecordingError = nil
        latestRecordingWasInserted = false
    }

    private func lastInsertedRecordingFileName() -> String? {
        userDefaults()?.string(forKey: lastInsertedRecordingKey)
    }

    private func userDefaults() -> UserDefaults? {
        UserDefaults(suiteName: KeyboardRecordingStore.appGroupIdentifier)
    }
}

struct KeyboardRootView: View {
    @Bindable var keyboardState: KeyboardState

    let openApp: () -> Void
    let insertText: (String) -> Void
    let deleteText: () -> Void
    let nextKeyboard: () -> Void
    let setKeyboardHeight: (CGFloat) -> Void
    
    var body: some View {
        Group {
            if hasPendingRecording {
                pendingRecordingView
            } else {
                keyboardControlsView
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .onAppear {
            updateKeyboardHeight()
            keyboardState.refreshLatestRecording()
        }
        .onChange(of: hasPendingRecording) { _, _ in
            updateKeyboardHeight()
        }
    }

    private var hasPendingRecording: Bool {
        guard let text = keyboardState.latestRecordingText else {
            return false
        }

        return !text.isEmpty && !keyboardState.latestRecordingWasInserted
    }

    private var keyboardControlsView: some View {
        VStack {
            Spacer(minLength: 0)

            HStack {
                compactKeyboardButton(
                    systemName: "globe",
                    action: nextKeyboard,
                    accessibilityLabel: "Next keyboard"
                )

                Spacer()

                Button(action: openApp) {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 36, weight: .black))
                        .foregroundStyle(.white)
                        .frame(width: 88, height: 88)
                        .background(.red, in: Circle())
                        .shadow(color: .red.opacity(0.26), radius: 16, y: 8)
                }
                .accessibilityLabel("Record voice")

                Spacer()

                compactKeyboardButton(
                    systemName: "delete.left",
                    action: deleteText,
                    accessibilityLabel: "Delete"
                )
            }

            Spacer(minLength: 0)

            if let latestRecordingError = keyboardState.latestRecordingError {
                Text(latestRecordingError)
                    .font(.footnote)
                    .lineLimit(1)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
    }

    private var pendingRecordingView: some View {
        VStack(spacing: 16) {
            if let latestRecordingText = keyboardState.latestRecordingText {
                Text(latestRecordingText)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 16)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
            }

            HStack(spacing: 14) {
                Button {
                    cancelLatestRecording()
                } label: {
                    Label("Cancel", systemImage: "xmark")
                        .font(.headline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 64)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel("Cancel latest recording")

                Button {
                    insertLatestRecording()
                } label: {
                    Label("Apply", systemImage: "checkmark")
                        .font(.headline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 64)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .background(.blue, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel("Apply latest recording")
            }
        }
    }

    private func compactKeyboardButton(
        systemName: String,
        action: @escaping () -> Void,
        accessibilityLabel: String
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.blue)
                .frame(width: 78, height: 78)
                .background(.white.opacity(0.11), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    private func insertLatestRecording() {
        guard
            let recording = keyboardState.latestRecording,
            let fileURL = keyboardState.latestRecordingFileURL
        else {
            keyboardState.refreshLatestRecording()
            return
        }

        insertText(recording.text)
        keyboardState.markInserted(fileURL: fileURL)
        keyboardState.clearLatestRecording()
    }

    private func cancelLatestRecording() {
        keyboardState.clearLatestRecording()
    }

    private func updateKeyboardHeight() {
        setKeyboardHeight(hasPendingRecording ? 210 : 132)
    }
}
