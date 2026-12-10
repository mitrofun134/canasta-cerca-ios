import AVFoundation
import SwiftUI
import UIKit
import VisionKit

extension PriceParser {
    /// Строки распознанного текста VisionKit: высота строки — высота рамки текста, делённая на число строк в нём.
    static func pieces(_ items: [RecognizedItem]) -> [Piece] {
        var out: [Piece] = []
        for item in items {
            guard case .text(let text) = item else { continue }
            let b = text.bounds
            let h = hypot(b.bottomLeft.x - b.topLeft.x, b.bottomLeft.y - b.topLeft.y)
            let lines = text.transcript.split(whereSeparator: \.isNewline).map(String.init)
            for line in lines { out.append(Piece(text: line, height: h / CGFloat(max(lines.count, 1)))) }
        }
        return out
    }
}

struct PriceRequest: Identifiable {
    let id = UUID()
    /// После сканера: «Ahora apuntá al precio de la góndola».
    let gondola: Bool
}

/// «Leer el precio de la góndola» (T15): камера с рамкой «Apuntá al precio», текст распознаёт VisionKit на телефоне,
/// «¿$ 6.900?» [Corregir] [Sí]. Кадр нигде не сохраняется, сайту — только число (AppModel.priceFinished).
struct PriceReaderScreen: View {
    @ObservedObject var model: AppModel
    let request: PriceRequest

    var body: some View {
        PriceReaderView(
            title: model.t(request.gondola ? .priceGondola : .priceTitle),
            hint: model.t(.priceHint),
            closer: model.t(.priceCloser),
            ask: model.t(.priceAsk),
            yes: model.t(.priceYes),
            fix: model.t(.priceFix),
            cancel: model.t(.cancel),
            onDone: { price, edited in model.priceFinished(price, edited: edited) }
        )
        .ignoresSafeArea()
    }
}

struct PriceReaderView: UIViewControllerRepresentable {
    let title: String
    let hint: String
    let closer: String
    let ask: String
    let yes: String
    let fix: String
    let cancel: String
    let onDone: (PriceParser.Price?, Bool) -> Void

    func makeUIViewController(context: Context) -> PriceReaderController {
        PriceReaderController(texts: self)
    }

    func updateUIViewController(_ controller: PriceReaderController, context: Context) {}
}

final class PriceReaderController: UIViewController, DataScannerViewControllerDelegate {
    private let texts: PriceReaderView
    private let scanner: DataScannerViewController
    private let dim = CAShapeLayer()
    private let ring = CAShapeLayer()
    private let hintLabel = UILabel()
    private let card = UIStackView()
    private let askLabel = UILabel()
    private var steady = PriceSteady()
    private var shown: PriceParser.Price?
    private var done = false
    private let startedAt = Date()

    init(texts: PriceReaderView) {
        self.texts = texts
        scanner = DataScannerViewController(
            recognizedDataTypes: [.text(languages: ["es"])],
            qualityLevel: .accurate,
            recognizesMultipleItems: true,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: false,
            isHighlightingEnabled: false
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

        dim.fillRule = .evenOdd
        dim.fillColor = UIColor.black.withAlphaComponent(0.5).cgColor
        ring.fillColor = UIColor.clear.cgColor
        ring.strokeColor = UIColor.white.cgColor
        ring.lineWidth = 3
        view.layer.addSublayer(dim)
        view.layer.addSublayer(ring)

        let title = Self.label(texts.title, size: 20, weight: .bold)
        hintLabel.text = texts.hint
        Self.style(hintLabel, size: 15, weight: .regular)
        let top = UIStackView(arrangedSubviews: [title, hintLabel])
        top.axis = .vertical
        top.spacing = 4
        top.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(top)

        askLabel.font = .systemFont(ofSize: 30, weight: .heavy)
        askLabel.textColor = UIColor(hex: 0x142235)
        askLabel.textAlignment = .center
        let fix = Self.button(texts.fix, filled: false) { [weak self] in self?.finish(edited: true) }
        let yes = Self.button(texts.yes, filled: true) { [weak self] in self?.finish(edited: false) }
        let row = UIStackView(arrangedSubviews: [fix, yes])
        row.spacing = 12
        row.distribution = .fillEqually
        card.addArrangedSubview(askLabel)
        card.addArrangedSubview(row)
        card.axis = .vertical
        card.spacing = 12
        card.isLayoutMarginsRelativeArrangement = true
        card.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 14, leading: 18, bottom: 14, trailing: 18)
        card.backgroundColor = .white
        card.layer.cornerRadius = 18
        card.isHidden = true

        let cancel = Self.button(texts.cancel, filled: false, dark: true) { [weak self] in self?.close(nil, edited: false) }
        let bottom = UIStackView(arrangedSubviews: [card, cancel])
        bottom.axis = .vertical
        bottom.spacing = 12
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
            row.heightAnchor.constraint(equalToConstant: 50),
            cancel.heightAnchor.constraint(equalToConstant: 50),
        ])
    }

    /// Рамка «Apuntá al precio» — та же доля экрана, что у Android (8–92 % по ширине, 30–62 % по высоте); распознаём только в ней.
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let b = view.bounds
        let frame = CGRect(x: b.width * 0.08, y: b.height * 0.30, width: b.width * 0.84, height: b.height * 0.32)
        let round = UIBezierPath(roundedRect: frame, cornerRadius: 18)
        let outer = UIBezierPath(rect: b)
        outer.append(round)
        dim.path = outer.cgPath
        ring.path = round.cgPath
        scanner.regionOfInterest = frame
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
        update(allItems)
    }

    func dataScanner(_ dataScanner: DataScannerViewController, didUpdate updatedItems: [RecognizedItem], allItems: [RecognizedItem]) {
        update(allItems)
    }

    func dataScanner(_ dataScanner: DataScannerViewController, didRemove removedItems: [RecognizedItem], allItems: [RecognizedItem]) {
        update(allItems)
    }

    private func update(_ items: [RecognizedItem]) {
        guard !done else { return }
        let read = PriceParser.read(PriceParser.pieces(items))
        if read == nil, shown == nil, Date().timeIntervalSince(startedAt) > 4 { hintLabel.text = texts.closer }
        guard let price = steady.feed(read), price.value != shown?.value else { return }
        if shown == nil { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        shown = price
        askLabel.text = String(format: texts.ask, PriceParser.money(price.value))
        card.isHidden = false
    }

    private func finish(edited: Bool) {
        guard let shown else { return }
        close(shown, edited: edited)
    }

    private func close(_ price: PriceParser.Price?, edited: Bool) {
        guard !done else { return }
        done = true
        scanner.stopScanning()
        texts.onDone(price, edited)
    }

    private static func label(_ text: String, size: CGFloat, weight: UIFont.Weight) -> UILabel {
        let l = UILabel()
        l.text = text
        style(l, size: size, weight: weight)
        return l
    }

    private static func style(_ l: UILabel, size: CGFloat, weight: UIFont.Weight) {
        l.textColor = .white
        l.font = .systemFont(ofSize: size, weight: weight)
        l.numberOfLines = 0
        l.textAlignment = .center
        l.layer.shadowColor = UIColor.black.cgColor
        l.layer.shadowOpacity = 0.6
        l.layer.shadowRadius = 4
        l.layer.shadowOffset = .zero
    }

    private static func button(_ title: String, filled: Bool, dark: Bool = false, action: @escaping () -> Void) -> UIButton {
        var config = filled ? UIButton.Configuration.filled() : UIButton.Configuration.gray()
        config.title = title
        config.cornerStyle = .large
        config.baseBackgroundColor = filled ? Theme.uiCeleste
            : dark ? UIColor.black.withAlphaComponent(0.4) : UIColor(hex: 0xEAF1FA)
        config.baseForegroundColor = filled || dark ? .white : Theme.uiCeleste
        return UIButton(configuration: config, primaryAction: UIAction { _ in action() })
    }
}
