import AVFoundation
import Speech
import SwiftUI

/// Голос для ассистента (T19, `docs/specs/asistente.md` «Правка 12.12»): CanastaApp.listen({lang}) → панель снизу
/// «Te escucho…» → распознавание iPhone (Speech; на самом телефоне, если он умеет этот язык, иначе — у Apple) → текст
/// сайту; сайт кладёт его в поле, человек видит и правит. Микрофон и распознавание спрашиваем только по нажатию 🎤.
/// Аудио к нам не приходит и нигде не сохраняется.
enum Voice {
    static let defaultLang = "es-AR"

    /// Распознавание этого языка на iPhone есть (без сети может быть недоступно — тогда ответ «unavailable» при вызове).
    static func available(_ lang: String = defaultLang) -> Bool {
        SFSpeechRecognizer(locale: Locale(identifier: lang)) != nil
    }
}

struct ListenRequest: Identifiable {
    let id = UUID()
    let lang: String
}

/// Слушает: микрофон → SFSpeechAudioBufferRecognitionRequest, текст по ходу; пауза 2,5 с после речи, 8 с тишины с начала
/// или 60 с всего — сами заканчиваем. done(text, error): error — denied | unavailable | nomatch; оба nil — закрыли.
@MainActor
final class Listener: ObservableObject {
    enum Phase { case asking, listening, nomatch, denied }

    @Published var phase: Phase = .asking
    @Published var heard = ""
    @Published var level: CGFloat = 0

    private let lang: String
    private let done: @MainActor (String?, String?) -> Void
    private let engine = AVAudioEngine()
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var ticker: Timer?
    private var startedAt = Date()
    private var changedAt = Date()
    private var stopping = false
    private var finished = false

    init(lang: String, done: @escaping @MainActor (String?, String?) -> Void) {
        self.lang = lang
        self.done = done
        recognizer = SFSpeechRecognizer(locale: Locale(identifier: lang))
    }

    /// Разрешения (оба окна системы — только сейчас, по нажатию 🎤), потом слушаем.
    func begin() {
        SFSpeechRecognizer.requestAuthorization { status in
            Task { @MainActor in
                guard status == .authorized else { return self.phase = .denied }
                Self.askMicrophone { ok in
                    Task { @MainActor in
                        if ok { self.start() } else { self.phase = .denied }
                    }
                }
            }
        }
    }

    func start() {
        guard !finished else { return }
        guard let rec = recognizer, rec.isAvailable else { return finish(nil, "unavailable") }
        stopAudio()
        task?.cancel()
        heard = ""
        level = 0
        stopping = false
        phase = .listening
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            return finish(nil, "unavailable")
        }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        req.addsPunctuation = true // «leche, yerba, dos kilos de papa» — запятые помогают разбору списка
        // Умеет этот язык на самом телефоне — аудио не уходит даже к Apple
        if rec.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        request = req
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return finish(nil, "unavailable") }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: listenTap(req) { [weak self] value in
            Task { @MainActor in self?.level = value }
        })
        engine.prepare()
        do {
            try engine.start()
        } catch {
            return finish(nil, "unavailable")
        }
        task = rec.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor in self?.handle(text, isFinal: isFinal, failed: failed) }
        }
        startedAt = Date()
        changedAt = Date()
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// «Listo» или пауза: дослушать и отдать; финального текста нет 2 с — отдаём то, что уже услышали.
    func stop() {
        guard phase == .listening, !stopping, !finished else { return }
        stopping = true
        stopAudio()
        request?.endAudio()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, self.stopping, !self.finished else { return }
            let text = self.heard.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { self.noMatch() } else { self.finish(text, nil) }
        }
    }

    func cancel() {
        finish(nil, nil)
    }

    /// Закрыли панель жестом вниз — что успели услышать, не отдаём (как «Cancelar»).
    func closedByUser() {
        if !finished { finish(nil, phase == .denied ? "denied" : nil) }
    }

    func closeDenied() {
        finish(nil, "denied")
    }

    private func handle(_ text: String?, isFinal: Bool, failed: Bool) {
        guard !finished else { return }
        if let text, text != heard, !text.isEmpty {
            heard = text
            changedAt = Date()
        }
        let now = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        if isFinal || failed {
            // Что-то уже услышали — это и отдаём (ошибка часто приходит после конца записи)
            if !now.isEmpty { return finish(now, nil) }
            if failed || stopping { noMatch() }
        }
    }

    private func tick() {
        guard phase == .listening, !stopping, !finished else { return }
        let now = Date()
        let spoke = !heard.isEmpty
        if (spoke && now.timeIntervalSince(changedAt) > 2.5) || (!spoke && now.timeIntervalSince(startedAt) > 8)
            || now.timeIntervalSince(startedAt) > 60 {
            stop()
        }
    }

    private func noMatch() {
        stopAudio()
        task?.cancel()
        task = nil
        stopping = false
        phase = .nomatch
    }

    private func finish(_ text: String?, _ error: String?) {
        guard !finished else { return }
        finished = true
        stopAudio()
        task?.cancel()
        task = nil
        done(text, error)
    }

    private func stopAudio() {
        ticker?.invalidate()
        ticker = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private static func askMicrophone(_ done: @escaping (Bool) -> Void) {
        if #available(iOS 17, *) {
            AVAudioApplication.requestRecordPermission(completionHandler: done)
        } else {
            AVAudioSession.sharedInstance().requestRecordPermission(done)
        }
    }
}

/// Блок для микрофона (поток звука, не главный): буфер — в распознавание, громкость 0…1 — для кружка.
private func listenTap(_ req: SFSpeechAudioBufferRecognitionRequest, level: @escaping (CGFloat) -> Void) -> AVAudioNodeTapBlock {
    { buffer, _ in
        req.append(buffer)
        level(soundLevel(buffer))
    }
}

private func soundLevel(_ buffer: AVAudioPCMBuffer) -> CGFloat {
    guard let samples = buffer.floatChannelData?[0] else { return 0 }
    let n = Int(buffer.frameLength)
    guard n > 0 else { return 0 }
    var sum: Float = 0
    for i in 0..<n { sum += samples[i] * samples[i] }
    let db = 20 * log10(max(sqrt(sum / Float(n)), 0.000_001))
    return CGFloat(min(max((db + 50) / 40, 0), 1)) // −50 дБ и тише — 0, −10 дБ и громче — 1
}

/// Панель снизу: кружок с микрофоном (дышит громкостью), «Te escucho…», текст по ходу, «Cancelar» / «Listo».
struct ListenScreen: View {
    @ObservedObject var model: AppModel
    @StateObject private var listener: Listener

    init(model: AppModel, request: ListenRequest) {
        self.model = model
        let id = request.id
        _listener = StateObject(wrappedValue: Listener(lang: request.lang) { [weak model] text, error in
            model?.listenFinished(id, text: text, error: error)
        })
    }

    var body: some View {
        VStack(spacing: 12) {
            Circle()
                .fill(Theme.celeste)
                .frame(width: 60, height: 60)
                .overlay(Image(systemName: "mic.fill").font(.system(size: 26, weight: .semibold)).foregroundColor(.white))
                .scaleEffect(1 + listener.level * 0.45)
                .animation(.easeOut(duration: 0.12), value: listener.level)
                .padding(.top, 6)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(Theme.ink)
            Text(hint)
                .font(.system(size: 15))
                .foregroundColor(Theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if !listener.heard.isEmpty, listener.phase == .listening {
                Text(listener.heard)
                    .font(.system(size: 18))
                    .foregroundColor(Theme.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(6)
            }
            Spacer(minLength: 4)
            HStack(spacing: 12) {
                Button(action: leftTap) {
                    Text(leftTitle).font(.system(size: 16, weight: .bold)).frame(maxWidth: .infinity, minHeight: 48)
                }
                .foregroundColor(Theme.celeste)
                .background(Color(hex: 0xEAF1FA))
                .clipShape(Capsule())
                if let rightTitle {
                    Button(action: rightTap) {
                        Text(rightTitle).font(.system(size: 16, weight: .bold)).frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .foregroundColor(.white)
                    .background(Theme.celeste)
                    .clipShape(Capsule())
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
        .padding(.bottom, 12)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .onAppear { listener.begin() }
        .onDisappear { listener.closedByUser() }
    }

    private var title: String {
        switch listener.phase {
        case .asking, .listening: return model.t(.listenTitle)
        case .nomatch: return model.t(.listenNoMatch)
        case .denied: return model.t(.micDeniedTitle)
        }
    }

    private var hint: String {
        switch listener.phase {
        case .asking, .listening: return model.t(.listenHint)
        case .nomatch: return model.t(.listenNoMatchHint)
        case .denied: return model.t(.micDeniedMessage)
        }
    }

    private var leftTitle: String {
        listener.phase == .denied ? model.t(.close) : model.t(.cancel)
    }

    private var rightTitle: String? {
        switch listener.phase {
        case .asking: return nil
        case .listening: return model.t(.listenDone)
        case .nomatch: return model.t(.listenAgain)
        case .denied: return model.t(.openSettings)
        }
    }

    private func leftTap() {
        if listener.phase == .denied { listener.closeDenied() } else { listener.cancel() }
    }

    private func rightTap() {
        switch listener.phase {
        case .asking: break
        case .listening: listener.stop()
        case .nomatch: listener.start()
        case .denied:
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            listener.closeDenied()
        }
    }
}
