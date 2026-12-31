#if os(macOS)
import AVFoundation
import Foundation
import Speech

public enum SpeechCaptureState: Equatable, Sendable {
    case idle
    case requestingPermission
    case recording
    case stopping
    case failed(String)
}

public enum SpeechCaptureError: Error, Equatable, Sendable {
    case speechPermissionDenied
    case microphonePermissionDenied
    case recognizerUnavailable
    case audioInputUnavailable
    case unableToStartAudio
    case emptyTranscript
}

/// macOS Mandarin dictation service. UI owns presentation and decides when to submit text.
@MainActor
public final class SpeechCapture {
    public private(set) var state: SpeechCaptureState = .idle {
        didSet { onStateChange?(state) }
    }

    public var onTranscript: ((String) -> Void)?
    public var onStateChange: ((SpeechCaptureState) -> Void)?

    private let recognizer: SFSpeechRecognizer?
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var recognitionSessionID = UUID()

    public init(locale: Locale = Locale(identifier: "zh-CN")) {
        recognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        recognizer?.defaultTaskHint = .dictation
    }

    public func start() async throws {
        guard state != .recording else { return }
        state = .requestingPermission
        do {
            guard await requestSpeechAuthorization() == .authorized else {
                throw SpeechCaptureError.speechPermissionDenied
            }
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                throw SpeechCaptureError.microphonePermissionDenied
            }
            guard let recognizer, recognizer.isAvailable else {
                throw SpeechCaptureError.recognizerUnavailable
            }
            try beginRecognition()
            state = .recording
        } catch {
            cleanup()
            state = .failed(String(describing: error))
            throw error
        }
    }

    public func stop() {
        guard state == .recording else { return }
        recognitionSessionID = UUID()
        state = .stopping
        recognitionRequest?.endAudio()
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionTask?.finish()
        recognitionTask = nil
        recognitionRequest = nil
        state = .idle
    }

    public func cancel() {
        guard state == .recording || state == .stopping else { return }
        recognitionSessionID = UUID()
        recognitionTask?.cancel()
        cleanup()
        state = .idle
    }

    private func beginRecognition() throws {
        cleanup()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        recognitionRequest = request
        guard let recognizer else { throw SpeechCaptureError.recognizerUnavailable }
        let sessionID = UUID()
        recognitionSessionID = sessionID

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw SpeechCaptureError.audioInputUnavailable
        }

        inputNode.installTap(onBus: 0, bufferSize: 1_024, format: format) { [weak request] buffer, _ in
            request?.append(buffer)
        }
        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let transcript = result?.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
            Task { @MainActor [weak self] in
                guard let self, self.recognitionSessionID == sessionID else { return }
                if let transcript, !transcript.isEmpty { self.onTranscript?(transcript) }
                if error != nil {
                    self.cleanup()
                    self.state = .failed(error?.localizedDescription ?? "Speech recognition failed")
                }
            }
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            cleanup()
            throw SpeechCaptureError.unableToStartAudio
        }
    }

    private func cleanup() {
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil
    }

    private func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }
}
#else
import Foundation

public enum SpeechCaptureState: Equatable, Sendable { case idle }
public enum SpeechCaptureError: Error, Equatable, Sendable { case unavailable }
@MainActor public final class SpeechCapture {
    public private(set) var state: SpeechCaptureState = .idle
    public init() {}
}
#endif
