import AVFoundation
import SwiftUI
import UIKit
import Vision
import VisionKit

/// Системный сканер штрихкодов (VisionKit, docs/specs/mobile.md §3.4): в WebView iPhone нет BarcodeDetector, и сканер
/// сайта читает код медленно. Есть на iPhone XS и новее (A12+); на iPhone 8 и X — `info().scan = false`, сайт открывает
/// свой сканер; с пункта «Escanear» без сайта на экране — ввод кода руками.
enum Scanner {
    @MainActor static var nativeAvailable: Bool {
        DataScannerViewController.isSupported
    }

    /// Камера разрешена (или спросим сейчас). false — запрещена: подскажем Ajustes.
    static func cameraAccess(_ done: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            done(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in DispatchQueue.main.async { done(ok) } }
        default:
            done(false)
        }
    }
}

/// Экран сканера: системный (если есть) или ввод кода руками.
struct ScannerScreen: View {
    @ObservedObject var model: AppModel
    let request: ScanRequest
    @State private var manual = false
    @State private var checked = false

    var body: some View {
        Group {
            if manual || !Scanner.nativeAvailable {
                ManualCodeView(model: model) { code in finish(code) }
            } else if checked {
                NativeScannerView(
                    title: model.t(.scanTitle),
                    hint: model.t(.scanHint),
                    cancelTitle: model.t(.cancel),
                    manualTitle: model.t(.manual),
                    onCode: { finish($0) },
                    onCancel: { finish(nil) },
                    onManual: { manual = true }
                )
                .ignoresSafeArea()
            } else {
                Color.black.ignoresSafeArea()
            }
        }
        .onAppear {
            guard Scanner.nativeAvailable, !checked else { return }
            Scanner.cameraAccess { ok in
                if ok && DataScannerViewController.isAvailable {
                    checked = true
                } else {
                    // Камера запрещена: сайту — «нет сканера» (он откроет свой), с пункта — ввод руками и подсказка
                    if request.fromSite {
                        model.scanFinished(request, code: nil, unavailable: true)
                    } else {
                        manual = true
                    }
                    model.showCameraDenied()
                }
            }
        }
    }

    private func finish(_ code: String?) {
        model.scanFinished(request, code: code)
    }
}

/// DataScannerViewController внутри своего экрана: подсказка сверху, «Cancelar» и «Escribir el código» снизу.
struct NativeScannerView: UIViewControllerRepresentable {
    let title: String
    let hint: String
    let cancelTitle: String
    let manualTitle: String
    let onCode: (String) -> Void
    let onCancel: () -> Void
    let onManual: () -> Void

    func makeUIViewController(context: Context) -> ScannerHostController {
        ScannerHostController(title: title, hint: hint, cancelTitle: cancelTitle, manualTitle: manualTitle,
                              onCode: onCode, onCancel: onCancel, onManual: onManual)
    }

    func updateUIViewController(_ controller: ScannerHostController, context: Context) {}
}

final class ScannerHostController: UIViewController, DataScannerViewControllerDelegate {
    private let scanner: DataScannerViewController
    private let titleText: String
    private let hint: String
    private let cancelTitle: String
    private let manualTitle: String
    private let onCode: (String) -> Void
    private let onCancel: () -> Void
    private let onManual: () -> Void
    private var done = false

    init(title: String, hint: String, cancelTitle: String, manualTitle: String,
         onCode: @escaping (String) -> Void, onCancel: @escaping () -> Void, onManual: @escaping () -> Void) {
        self.titleText = title
        self.hint = hint
        self.cancelTitle = cancelTitle
        self.manualTitle = manualTitle
        self.onCode = onCode
        self.onCancel = onCancel
        self.onManual = onManual
        // Штрихкоды товаров: EAN-13 и EAN-8 (почти все в Аргентине), UPC-E и Code 128 — у части импортных
        self.scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: true,
            isHighlightingEnabled: true
        )
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) не используется") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        addChild(scanner)
        scanner.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scanner.view)
        scanner.didMove(toParent: self)
        scanner.delegate = self

        let title = label(titleText, size: 20, weight: .bold)
        let sub = label(hint, size: 15, weight: .regular)
        let top = UIStackView(arrangedSubviews: [title, sub])
        top.axis = .vertical
        top.spacing = 4
        top.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(top)

        let cancel = button(cancelTitle, filled: false) { [weak self] in self?.close(nil) }
        let manual = button(manualTitle, filled: true) { [weak self] in
            guard let self, !self.done else { return }
            self.done = true
            self.scanner.stopScanning()
            self.onManual()
        }
        let bottom = UIStackView(arrangedSubviews: [cancel, manual])
        bottom.axis = .horizontal
        bottom.spacing = 12
        bottom.distribution = .fillEqually
        bottom.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bottom)

        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            scanner.view.topAnchor.constraint(equalTo: view.topAnchor),
            scanner.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scanner.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scanner.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            top.topAnchor.constraint(equalTo: g.topAnchor, constant: 16),
            top.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 20),
            top.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -20),
            bottom.bottomAnchor.constraint(equalTo: g.bottomAnchor, constant: -16),
            bottom.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 20),
            bottom.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -20),
            bottom.heightAnchor.constraint(equalToConstant: 50),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        try? scanner.startScanning()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        scanner.stopScanning()
    }

    func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
        for item in addedItems {
            if case .barcode(let barcode) = item, let raw = barcode.payloadStringValue {
                let code = raw.filter(\.isNumber)
                if (8...14).contains(code.count) {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    close(code)
                    return
                }
            }
        }
    }

    private func close(_ code: String?) {
        guard !done else { return }
        done = true
        scanner.stopScanning()
        if let code { onCode(code) } else { onCancel() }
    }

    private func label(_ text: String, size: CGFloat, weight: UIFont.Weight) -> UILabel {
        let l = UILabel()
        l.text = text
        l.textColor = .white
        l.font = .systemFont(ofSize: size, weight: weight)
        l.numberOfLines = 0
        l.textAlignment = .center
        l.layer.shadowColor = UIColor.black.cgColor
        l.layer.shadowOpacity = 0.6
        l.layer.shadowRadius = 4
        l.layer.shadowOffset = .zero
        return l
    }

    private func button(_ title: String, filled: Bool, action: @escaping () -> Void) -> UIButton {
        var config = filled ? UIButton.Configuration.filled() : UIButton.Configuration.gray()
        config.title = title
        config.cornerStyle = .large
        config.baseBackgroundColor = filled ? Theme.uiCeleste : UIColor.white.withAlphaComponent(0.85)
        config.baseForegroundColor = filled ? .white : UIColor(hex: 0x142235)
        return UIButton(configuration: config, primaryAction: UIAction { _ in action() })
    }
}

/// Ввод штрихкода руками: на iPhone 8 и X (без VisionKit), без разрешения камеры или по кнопке в сканере.
struct ManualCodeView: View {
    @ObservedObject var model: AppModel
    let onDone: (String?) -> Void
    @State private var code = ""
    @State private var invalid = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(model.t(.manualPlaceholder), text: $code)
                        .keyboardType(.numberPad)
                        .focused($focused)
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                } footer: {
                    if invalid { Text(model.t(.manualInvalid)).foregroundColor(Theme.bad) }
                }
            }
            .navigationTitle(model.t(.manualTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(model.t(.cancel)) { onDone(nil) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(model.t(.search)) { submit() }.bold()
                }
            }
            .onAppear { focused = true }
        }
        .tint(Theme.celeste)
    }

    private func submit() {
        let digits = code.filter(\.isNumber)
        guard (8...14).contains(digits.count) else {
            invalid = true
            return
        }
        onDone(digits)
    }
}
