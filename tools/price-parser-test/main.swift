// Тесты чтения цены с ценника (T15): те же случаи, что в Android `PriceParserTest.kt`. Правила и случаи менять в обоих местах.
// CI «iOS — сборка»: swiftc CanastaCerca/PriceParser.swift tools/price-parser-test/main.swift → запуск; упал случай — прогон красный.
// Второе число в паре — высота строки в кадре.
import Foundation

var failed: [String] = []
var passed = 0

func read(_ p: [(String, Int)]) -> PriceParser.Price? {
    PriceParser.read(p.map { PriceParser.Piece(text: $0.0, height: CGFloat($0.1)) })
}

func check(_ name: String, _ got: PriceParser.Price?, _ want: PriceParser.Price?) {
    if got == want {
        passed += 1
    } else {
        failed.append("\(name): ждали \(want.map { "\($0.value) sure=\($0.sure)" } ?? "nil"), получили \(got.map { "\($0.value) sure=\($0.sure)" } ?? "nil")")
    }
}

func price(_ v: Int, _ sure: Bool) -> PriceParser.Price { PriceParser.Price(value: v, sure: sure) }

check("carrefour", read([("$ 2.149", 60), ("Precio por kg $ 4.298", 14), ("Precio sin impuestos nacionales $ 1.776", 10), ("7790070318114", 12)]), price(2149, true))
check("dollarApartCentsSmall", read([("$", 30), ("6.899", 70), ("99", 25), ("Precio sin imp. nac. $ 5.701", 9)]), price(6899, true))
check("promoAhoraAntes", read([("AHORA $ 5.499", 50), ("ANTES $ 6.999", 20), ("2do al 50%", 30)]), price(5499, true))
check("centsComma", read([("$1.234,50", 55)]), price(1235, true))
check("noDollarPerKgSmall", read([("6900", 80), ("$/kg 13.800", 15)]), price(6900, false))
check("onlyPerKg", read([("$ 12.990 x kg", 60)]), price(12990, false))
check("installments", read([("$ 89.999", 70), ("6 cuotas sin interés de $ 14.999", 20)]), price(89999, true))
check("dateAndBarcode", read([("Vigencia 10/12 al 15/12", 12), ("7791234567890", 14), ("$ 3.250", 40)]), price(3250, true))
check("sInsteadOfDollar", read([("S 6.900", 60)]), price(6900, true))
check("spaceThousands", read([("$ 12 345", 50)]), price(12345, true))
check("nothing", read([("Leche entera", 30), ("1 L", 20)]), nil)
check("twoSameSize", read([("$ 1.999", 50), ("$ 2.499", 48)]), price(1999, false))
check("twoForOneBig", read([("2x1", 80), ("$ 3.100", 60)]), price(3100, true))
check("perUnitWithPromo", read([("$ 4.500", 40), ("Llevando 2: $ 3.600 c/u", 30)]), price(4500, true))
check("mlInName", read([("Gaseosa 1500 ml", 30), ("$ 2.300", 50)]), price(2300, true))
check("nameAndPriceOneLine", read([("Pan integral $ 1.999", 50)]), price(1999, true))
check("per100g", read([("$ 3.499", 50), ("x 100 g $ 699", 14)]), price(3499, true))
check("secondUnit", read([("$ 2.800", 50), ("2° al 70%", 40)]), price(2800, true))
check("superscriptCents", read([("$ 1.299", 70), ("00", 20)]), price(1299, true))

for (raw, want) in [("6.900", 6900.0), ("6.900,50", 6900.5), ("6,900.50", 6900.5), ("69.90", 69.9), ("12 345", 12345.0)] {
    let got = PriceParser.number(raw)
    if let got, abs(got - want) < 0.0001 { passed += 1 } else { failed.append("number(\(raw)): ждали \(want), получили \(got.map { "\($0)" } ?? "nil")") }
}

check("steady", {
    var s = PriceSteady()
    _ = s.feed(price(100, true))
    return s.feed(price(100, true))
}(), price(100, true))
check("steadyJump", {
    var s = PriceSteady()
    _ = s.feed(price(100, true))
    return s.feed(price(200, true))
}(), nil)

print("PriceParser: \(passed) прошло, \(failed.count) упало")
for f in failed { print("  ✗ " + f) }
exit(failed.isEmpty ? 0 : 1)
