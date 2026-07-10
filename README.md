# WhisperKeyboard

WhisperKeyboard is an experimental iOS keyboard that turns speech into text with on-device transcription powered by [WhisperKit](https://github.com/argmaxinc/WhisperKit).

Tap the microphone from the custom keyboard, record in the companion app, then return to the keyboard to preview and insert the transcript into any text field.

<p align="center">
  <img width="603" height="448" alt="WhisperKeyboard custom keyboard and voice recording flow" src="https://github.com/user-attachments/assets/4245454d-9e9e-4ce3-a7c0-68f7f7ab4e98" />
</p>

## Features

- Voice-first text input from a custom iOS keyboard
- Local speech-to-text using WhisperKit's `base` model
- Automatic recording when the keyboard opens the companion app
- Transcript preview with Apply and Cancel actions
- Shared state between the app and keyboard through an App Group
- Live microphone-level feedback while recording

## How it works

1. Tap the microphone button on the WhisperKeyboard keyboard.
2. The companion app opens and starts recording.
3. Tap stop when you are finished speaking.
4. WhisperKit transcribes the recording on the device.
5. Return to the original app, preview the transcript, and tap **Apply** to insert it.

The Whisper model is downloaded on first use and stored in the shared App Group container. An internet connection is required for that initial download; transcription runs locally after the model is available.

## Requirements

- Xcode 26 or newer
- iOS or iPadOS 26.2 or newer
- A physical iPhone or iPad is recommended for microphone and keyboard-extension testing
- An Apple Developer account for App Group and device signing capabilities

## Getting started

1. Clone the repository:

   ```bash
   git clone https://github.com/YOUR_USERNAME/WhisperKeyboard.git
   cd WhisperKeyboard
   ```

2. Open `WhisperKeyboard.xcodeproj` in Xcode. Swift Package Manager will resolve WhisperKit automatically.

3. Select the **WhisperKeyboard** target and change its development team and bundle identifier to values belonging to your Apple Developer account.

4. Do the same for the **WhisperKeyboard_KeyboardExtension** target.

5. Create an App Group in Signing & Capabilities and attach it to both targets. Replace every occurrence of the current identifier with your own:

   ```text
   group.aryanrogye.WhisperKeyboard
   ```

   It is referenced in both entitlement files and in these Swift files:

   - `Shared/KeyboardAppBridge.swift`
   - `Shared/WhisperKitVideoTranscriber.swift`
   - `WhisperKeyboard/WhisperKeyboardApp.swift`
   - `WhisperKeyboard_KeyboardExtension/KeyboardViewController.swift`

6. Update `hostAppBundleIdentifier` in `KeyboardViewController.swift` to match the companion app's new bundle identifier.

7. Build and run the **WhisperKeyboard** scheme on your device.

## Enable the keyboard

After installing and launching the app once:

1. Open **Settings → General → Keyboard → Keyboards**.
2. Tap **Add New Keyboard** and select **WhisperKeyboard**.
3. Select WhisperKeyboard in the keyboard list and enable **Allow Full Access**.
4. Open any text field, switch keyboards with the globe button, and choose WhisperKeyboard.
5. Accept the microphone permission prompt when recording for the first time.

## Project structure

```text
WhisperKeyboard/                    Companion iOS app and recording UI
WhisperKeyboard_KeyboardExtension/ Custom keyboard extension
Shared/                            Recording, transcription, and App Group bridge
WhisperKeyboard.xcodeproj/         Xcode project and shared schemes
```

## Privacy

Audio is recorded and transcribed locally. The current implementation does not upload recordings or transcripts to an application server. WhisperKit downloads its model files on first use, and generated transcript state is passed between the app and keyboard through their shared App Group container.

## Current status

WhisperKeyboard is a development prototype. Test the complete workflow on a physical device before relying on it.

> [!WARNING]
> **This implementation is not safe to submit to the App Store.** The keyboard uses Apple's private `LSApplicationWorkspace` API to open its containing app. Private API usage is not App Store compliant, is likely to cause rejection during review, and may stop working in future iOS releases. Replace this mechanism with a supported public API before attempting App Store distribution.

## Built with

- [SwiftUI](https://developer.apple.com/xcode/swiftui/)
- [WhisperKit](https://github.com/argmaxinc/WhisperKit)
- `AVFoundation`
- iOS Custom Keyboard Extensions

## License

WhisperKeyboard is available under the [MIT License](LICENSE).
