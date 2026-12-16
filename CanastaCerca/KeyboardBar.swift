import UIKit
import WebKit
import ObjectiveC

/// T21 (`docs/specs/iphone-mini-2026-12-16.md` §2.7 п. 2): без панели «˄ ˅ ✓» над клавиатурой в полях сайта. На iPhone
/// mini она отнимает ≈ 60 pt из ≈ 420, что остаются над клавиатурой. Панель — inputAccessoryView внутреннего вида
/// WKWebView (WKContentView): подменяем его класс на подкласс, у которого inputAccessoryView = nil. Клавиша «Готово» /
/// «Ir» самой клавиатуры остаётся (enterkeyhint сайта), закрыть клавиатуру — ею или касанием мимо поля.
/// Своих закрытых вызовов нет: класс ищем по имени, свойство — обычный UIResponder.inputAccessoryView.
@MainActor
enum KeyboardBar {
    private static let suffix = "_CCNoAccessory"

    static func hide(in webView: WKWebView) {
        guard let content = webView.scrollView.subviews.first(where: { String(describing: type(of: $0)).hasPrefix("WKContent") }),
              let base: AnyClass = object_getClass(content) else { return }
        let baseName = NSStringFromClass(base)
        if baseName.hasSuffix(suffix) { return } // уже подменён (повторный вызов после новой страницы)
        let name = baseName + suffix
        var cls: AnyClass? = NSClassFromString(name)
        if cls == nil, let made = objc_allocateClassPair(base, name, 0) {
            if let m = class_getInstanceMethod(NoAccessory.self, #selector(getter: NoAccessory.inputAccessoryView)) {
                class_addMethod(made, #selector(getter: UIResponder.inputAccessoryView), method_getImplementation(m), method_getTypeEncoding(m))
            }
            objc_registerClassPair(made)
            cls = made
        }
        if let cls { _ = object_setClass(content, cls) }
    }
}

/// Источник реализации для подкласса: панели нет.
private final class NoAccessory: NSObject {
    @objc var inputAccessoryView: UIView? { nil }
}
