//
//  VoiceDictation.swift
//  LumenMail
//
//  Short voice dictation for compose using the system speech recognizer.
//  Speech stays on the device and is added to the message body.
//

import Foundation
import AVFoundation
import Speech
import SwiftUI

final class SpeechDictationController: ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var isListening = false
    @Published private(set) var transcript = ""
    @Published private(set) var message: String?

    private enum Permission {
        case granted
        case deniedSpeech
        case deniedMicrophone
    }

    private let recognizer = SFSpeechRecognizer(locale: Locale.current)
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var hasTap = false
    private var wantsToListen = false
    private var startToken = UUID()

    @MainActor
    func start() {
        guard !isActive else { return }
        message = nil
        transcript = ""
        isActive = true
        wantsToListen = true
        let token = UUID()
        startToken = token

        Task { @MainActor [weak self] in
            guard let self else { return }
            let permission = await Self.requestPermissions()
            guard self.wantsToListen, self.startToken == token else { return }
            switch permission {
            case .deniedSpeech:
                self.fail("Speech recognition is off. Allow it in Settings to use voice input.")
                return
            case .deniedMicrophone:
                self.fail("Microphone access is off. Allow it in Settings to use voice input.")
                return
            case .granted:
                break
            }
            guard let recognizer = self.recognizer, recognizer.isAvailable else {
                self.fail("Voice input isn't available right now.")
                return
            }
            do {
                try self.beginRecognition(with: recognizer)
                guard self.wantsToListen, self.startToken == token else {
                    self.tearDown()
                    return
                }
                self.isListening = true
            } catch {
                self.fail("Couldn't start listening. Check the microphone and try again.")
            }
        }
    }

    @MainActor
    func stop() {
        wantsToListen = false
        startToken = UUID()
        isActive = false
        isListening = false
        tearDown()
    }

    @MainActor
    func toggle() {
        if isActive {
            stop()
        } else {
            start()
        }
    }

    @MainActor
    private func fail(_ text: String) {
        wantsToListen = false
        startToken = UUID()
        isActive = false
        isListening = false
        message = text
        tearDown()
    }

    private static func requestPermissions() async -> Permission {
        let speechStatus: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
        guard speechStatus == .authorized else { return .deniedSpeech }
        let microphoneGranted: Bool = await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
        return microphoneGranted ? .granted : .deniedMicrophone
    }

    @MainActor
    private func beginRecognition(with recognizer: SFSpeechRecognizer) throws {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        self.request = request

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: [])
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw NSError(domain: "LumenMail.VoiceDictation", code: 1)
        }
        if hasTap {
            input.removeTap(onBus: 0)
            hasTap = false
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        hasTap = true
        audioEngine.prepare()
        try audioEngine.start()

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor [weak self] in
                self?.handle(result: result, error: error, for: request)
            }
        }
    }

    @MainActor
    private func handle(
        result: SFSpeechRecognitionResult?,
        error: Error?,
        for request: SFSpeechAudioBufferRecognitionRequest
    ) {
        guard self.request === request else { return }
        if let result {
            transcript = result.bestTranscription.formattedString
            if result.isFinal { stop() }
            return
        }
        guard error != nil, wantsToListen else { return }
        if transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            message = "Didn't catch any words. Tap the microphone to try again."
        }
        stop()
    }

    @MainActor
    private func tearDown() {
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        if hasTap {
            audioEngine.inputNode.removeTap(onBus: 0)
            hasTap = false
        }
        request?.endAudio()
        task?.finish()
        request = nil
        task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

struct DictationMicButton: View {
    let isListening: Bool
    var isDisabled: Bool = false
    let onPressDown: () -> Void
    let onPressUp: (_ duration: TimeInterval) -> Void
    let onAccessibilityTap: () -> Void

    @State private var pressStartedAt: Date?

    var body: some View {
        Image(systemName: isListening ? "mic.fill" : "mic")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isListening ? Theme.cream : Theme.accent)
            .frame(width: 40, height: 40)
            .background(
                isListening ? Theme.forest : Theme.accent.opacity(0.12),
                in: Circle()
            )
            .overlay(
                Circle()
                    .stroke(isListening ? Color.clear : Theme.accent.opacity(0.28), lineWidth: Theme.hairline)
            )
            .contentShape(Circle())
            .opacity(isDisabled ? 0.5 : 1)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard pressStartedAt == nil, !isDisabled else { return }
                        pressStartedAt = Date()
                        onPressDown()
                    }
                    .onEnded { _ in
                        guard let start = pressStartedAt else { return }
                        pressStartedAt = nil
                        guard !isDisabled else { return }
                        onPressUp(Date().timeIntervalSince(start))
                    }
            )
            .onChange(of: isDisabled) { _, disabled in
                if disabled { pressStartedAt = nil }
            }
            .accessibilityElement()
            .accessibilityLabel(isListening ? "Stop voice input" : "Start voice input")
            .accessibilityHint("Tap or hold to speak your message.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                guard !isDisabled else { return }
                onAccessibilityTap()
            }
    }
}
