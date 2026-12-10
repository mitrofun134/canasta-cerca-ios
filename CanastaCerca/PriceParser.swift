import CoreGraphics
import Foundation

/// Цена с ценника полки по распознанному тексту (T15, `docs/specs/opiniones-y-privacidad.md` §1.2b п. 3).
/// Те же правила — в Android (`PriceParser.kt`, тесты — `PriceParserTest.kt`); здесь тесты — `tools/price-parser-test/main.swift`
/// (CI «iOS — сборка»). Правила и тесты менять в обоих местах. Без UIKit и VisionKit — тест собирается swiftc на macOS.
///
/// Цена товара — **самая крупная** (по высоте строки) сумма **со знаком «$»**. Суммы в строках «за кг / литр / 100 г»,
/// «c/u», «2do al …», «antes», «sin impuestos nacionales», рассрочка, проценты — не цена товара: их берём, только если другого
/// нет, и тогда не уверены. Две разные суммы почти одного размера — тоже не уверены. «$» отдельной строкой и число своей —
/// считаем со знаком. Штрихкоды и даты — не суммы. Копейки округляем до песо.
enum PriceParser {
    struct Piece {
        let text: String
        let height: CGFloat
    }

    struct Price: Equatable {
        let value: Int
        let sure: Bool
    }

    private struct Candidate {
        let value: Int
        let height: CGFloat
        let dollar: Bool
        let notItem: Bool
    }

    private static func re(_ p: String) -> NSRegularExpression {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: p)
    }

    private static let exclude = re(
        "\\d\\s*(kg|kgs|gr|grs|g|lt|lts|l|ml|cc)\\b|\\b(kg|kilo|kilos|litro|litros)\\b|/\\s*(kg|k|l|lt|100|un)\\b" +
            "|\\bx\\s*(kg|k|l|lt|100|un|unidad)\\b|\\bc\\s*/\\s*u\\b|\\bunid|%|\\b2\\s*(do|da|°)|segunda|\\b\\d\\s*x\\s*\\d\\b" +
            "|cuota|ahorr|antes|sin\\s*imp|impuesto|\\biva\\b|precio\\s*(por|x)|final\\s*por"
    )
    private static let amount = re(
        "(\\$)?\\s*(\\d{1,3}(?:[.\\s]\\d{3})+(?:,\\d{1,2})?|\\d{1,3}(?:,\\d{3})+(?:\\.\\d{1,2})?|\\d+(?:[.,]\\d{1,2})?)(?![\\d/])"
    )
    private static let sAsDollar = re("(^|\\s)[Ss§](\\s*\\d)")
    private static let barcode = re("\\d{8,}")
    private static let date = re("\\d{1,2}/\\d{1,2}")
    private static let letter = re("[a-záéíóúñü]")

    static func read(_ pieces: [Piece]) -> Price? {
        let all = candidates(pieces)
        if all.isEmpty { return nil }
        let pools: [([Candidate], Bool)] = [
            (all.filter { $0.dollar && !$0.notItem }, true),
            (all.filter { !$0.notItem }, false),
            (all, false),
        ]
        for (pool, sureIfClear) in pools where !pool.isEmpty {
            // Как sortedByDescending в Kotlin: при равной высоте — в порядке строк кадра
            let sorted = pool.enumerated().sorted { $0.element.height != $1.element.height
                ? $0.element.height > $1.element.height : $0.offset < $1.offset }.map { $0.element }
            let best = sorted[0]
            var sure = sureIfClear
            // Две разные суммы почти одного размера — не уверены
            if sorted.count > 1, sorted[1].value != best.value, sorted[1].height >= best.height * 0.85 { sure = false }
            return Price(value: best.value, sure: sure)
        }
        return nil
    }

    private static func candidates(_ pieces: [Piece]) -> [Candidate] {
        var out: [Candidate] = []
        let loneDollar = pieces.contains { ["$", "S"].contains($0.text.trimmingCharacters(in: .whitespaces)) }
        for p in pieces {
            let t = replace(sAsDollar, in: p.text, with: "$1\\$$2")
            let low = t.lowercased()
            if has(barcode, t.replacingOccurrences(of: " ", with: "")) || has(date, t) { continue }
            let notItem = has(exclude, low)
            let letters = letter.numberOfMatches(in: low, range: NSRange(low.startIndex..., in: low))
            let ns = t as NSString
            for m in amount.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
                guard let v = number(ns.substring(with: m.range(at: 2))), v >= 10, v <= 10_000_000 else { continue }
                let hasDollar = m.range(at: 1).location != NSNotFound
                let bare = !hasDollar && letters == 0 && loneDollar
                out.append(Candidate(value: Int(v.rounded()), height: p.height, dollar: hasDollar || bare, notItem: notItem))
            }
        }
        return out
    }

    /// «6.900» и «6.900,50» (Аргентина), «6,900.50», «6900,5», «69.90», «12 345».
    static func number(_ raw: String) -> Double? {
        let s = raw.replacingOccurrences(of: " ", with: "")
        func full(_ p: String) -> Bool { s.range(of: "^\(p)$", options: .regularExpression) != nil }
        if full("\\d{1,3}(\\.\\d{3})+(,\\d{1,2})?") {
            return Double(s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "."))
        }
        if full("\\d{1,3}(,\\d{3})+(\\.\\d{1,2})?") { return Double(s.replacingOccurrences(of: ",", with: "")) }
        if full("\\d+,\\d{1,2}") { return Double(s.replacingOccurrences(of: ",", with: ".")) }
        if full("\\d+\\.\\d{1,2}") || full("\\d+") { return Double(s) }
        return nil
    }

    /// «$ 6.900» — как на сайте (точка — разделитель тысяч).
    static func money(_ v: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = "."
        f.usesGroupingSeparator = true
        return "$ " + (f.string(from: NSNumber(value: v)) ?? String(v))
    }

    private static func has(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    private static func replace(_ re: NSRegularExpression, in s: String, with template: String) -> String {
        re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
    }
}

/// Одна и та же цена в двух разборах подряд — показываем её (не прыгаем от кадра к кадру).
struct PriceSteady {
    private var last: Int?
    private var repeats = 0

    mutating func feed(_ price: PriceParser.Price?) -> PriceParser.Price? {
        guard let price else {
            last = nil
            repeats = 0
            return nil
        }
        repeats = price.value == last ? repeats + 1 : 1
        last = price.value
        return repeats >= 2 ? price : nil
    }
}
