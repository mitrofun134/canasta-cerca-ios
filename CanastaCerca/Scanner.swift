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

    /// Камера разрешена и не занята (DataScannerViewController.isAvailable) — можно открывать сейчас.
    @MainActor static var readyNow: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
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
                    withPrice: request.withPrice,
                    gondolaHint: model.t(.priceGondola),
                    skipTitle: model.t(.priceSkip),
                    onCode: { code, price in model.scanFinished(request, code: code, price: price) },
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
    let withPrice: Bool
    let gondolaHint: String
    let skipTitle: String
    let onCode: (String, PriceParser.Price?) -> Void
    let onCancel: () -> Void
    let onManual: () -> Void

    func makeUIViewController(context: Context) -> ScannerHostController {
        ScannerHostController(title: title, hint: hint, cancelTitle: cancelTitle, manualTitle: manualTitle,
                              withPrice: withPrice, gondolaHint: gondolaHint, skipTitle: skipTitle,
                              onCode: onCode, onCancel: onCancel, onManual: onManual)
    }

    func updateUIViewController(_ controller: ScannerHostController, context: Context) {}
}

/// Сканер. С ценой (T15, CanastaApp.scan({price: true})): в одном кадре — штрихкод и цена ценника полки; код прочитан, а
/// цены нет (сканировали упаковку) — подсказка «Ahora apuntá al precio de la góndola» и кнопка «Seguir sin precio»;
/// через 15 с без цены — код без цены. Цену сравнивает и предлагает «¿Avisamos?» сайт.
final class ScannerHostController: UIViewController, DataScannerViewControllerDelegate {
    private let scanner: DataScannerViewController
    private let titleText: String
    private let hint: String
    private let cancelTitle: String
    private let manualTitle: String
    private let withPrice: Bool
    private let gondolaHint: String
    private let skipTitle: String
    private let onCode: (String, PriceParser.Price?) -> Void
    private let onCancel: () -> Void
    private let onManual: () -> Void
    private var done = false
    private let subLabel = UILabel()
    private var manualButton: UIButton?
    private var code: String?
    private var price: PriceParser.Price?
    private var steady = PriceSteady()
    private var giveUp: Timer?

    init(title: String, hint: String, cancelTitle: String, manualTitle: String,
         withPrice: Bool = false, gondolaHint: String = "", skipTitle: String = "",
         onCode: @escaping (String, PriceParser.Price?) -> Void, onCancel: @escaping () -> Void, onManual: @escaping () -> Void) {
        self.titleText = title
        self.hint = hint
        self.cancelTitle = cancelTitle
        self.manualTitle = manualTitle
        self.withPrice = withPrice
        self.gondolaHint = gondolaHint
        self.skipTitle = skipTitle
        self.onCode = onCode
        self.onCancel = onCancel
        self.onManual = onManual
        // Штрихкоды товаров: EAN-13 и EAN-8 (почти все в Аргентине), UPC-E и Code 128 — у части импортных.
        // С ценой — ещё текст (цена ценника) и несколько предметов в кадре, без подсветки (её было бы много)
        let barcodes = DataScannerViewController.RecognizedDataType.barcode(symbologies: [.ean13, .ean8, .upce, .code128])
        self.scanner = DataScannerViewController(
            recognizedDataTypes: withPrice ? [barcodes, .text(languages: ["es"])] : [barcodes],
            qualityLevel: .balanced,
            recognizesMultipleItems: withPrice,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: true,
            isHighlightingEnabled: !withPrice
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
        let sub = subLabel
        sub.text = hint
        style(sub, size: 15, weight: .regular)
        let top = UIStackView(arrangedSubviews: [title, sub])
        top.axis = .vertical
        top.spacing = 4
        top.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(top)

        let cancel = button(cancelTitle, filled: false) { [weak self] in self?.close(nil) }
        let manual = button(manualTitle, filled: true) { [weak self] in
            guard let self, !self.done else { return }
            // Код уже прочитан, цены нет — «Seguir sin precio»
            if let code = self.code { return self.finish(code, nil) }
            self.done = true
            self.scanner.stopScanning()
            self.onManual()
        }
        manualButton = manual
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
        giveUp?.invalidate()
    }

    func dataScanner(_ dataScanner: DataScannerViewController, didUpdate updatedItems: [RecognizedItem], allItems: [RecognizedItem]) {
        if withPrice { withPriceUpdate(allItems) }
    }

    /// Штрихкод и цена: оба есть — готово; есть цена — ждём код; есть код — просим навести на ценник.
    private func withPriceUpdate(_ items: [RecognizedItem]) {
        guard !done else { return }
        if code == nil, let found = items.lazy.compactMap(Self.barcode(of:)).first {
            code = found
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            subLabel.text = gondolaHint
            var config = manualButton?.configuration
            config?.title = skipTitle
            manualButton?.configuration = config
            giveUp = Timer.scheduledTimer(withTimeInterval: 15, repeats: false) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let code = self.code else { return }
                    self.finish(code, self.price)
                }
            }
        }
        if let stable = steady.feed(PriceParser.read(PriceParser.pieces(items))) { price = stable }
        if let code, let price { finish(code, price) }
    }

    private static func barcode(of item: RecognizedItem) -> String? {
        guard case .barcode(let barcode) = item, let raw = barcode.payloadStringValue else { return nil }
        let code = raw.filter(\.isNumber)
        return (8...14).contains(code.count) ? code : nil
    }

    private func finish(_ code: String, _ price: PriceParser.Price?) {
        guard !done else { return }
        done = true
        giveUp?.invalidate()
        scanner.stopScanning()
        if price != nil { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        onCode(code, price)
    }

    func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
        if withPrice { return withPriceUpdate(allItems) }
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
        giveUp?.invalidate()
        if let code { onCode(code, nil) } else { onCancel() }
    }

    private func label(_ text: String, size: CGFloat, weight: UIFont.Weight) -> UILabel {
        let l = UILabel()
        l.text = text
        style(l, size: size, weight: weight)
        return l
    }

    private func style(_ l: UILabel, size: CGFloat, weight: UIFont.Weight) {
        l.textColor = .white
        l.font = .systemFont(ofSize: size, weight: weight)
        l.numberOfLines = 0
        l.textAlignment = .center
        l.layer.shadowColor = UIColor.black.cgColor
        l.layer.shadowOpacity = 0.6
        l.layer.shadowRadius = 4
        l.layer.shadowOffset = .zero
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
