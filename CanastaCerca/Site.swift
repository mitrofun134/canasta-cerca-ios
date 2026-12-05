import Foundation
import UIKit

/// Адрес сайта и ключ закрытого режима — из сборки (Config/Base.xcconfig и Config/Secrets.xcconfig → Info.plist).
/// Ключа в репозитории нет: он только в Secrets.xcconfig на Mac (как ~/.gradle/gradle.properties у Android).
enum Site {
    private static let plist = Bundle.main.infoDictionary ?? [:]

    static let base: URL = {
        let raw = (plist["CanastaBaseURL"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        return URL(string: raw.isEmpty ? "https://canastacerca.com/" : raw) ?? URL(string: "https://canastacerca.com/")!
    }()

    static let accessKey: String = ((plist["CanastaAccessKey"] as? String) ?? "").trimmingCharacters(in: .whitespaces)

    static let version: String = (plist["CFBundleShortVersionString"] as? String) ?? "0"
    static let build: String = (plist["CFBundleVersion"] as? String) ?? "0"

    static var host: String { base.host ?? "canastacerca.com" }

    /// Наши ссылки canastacerca.com (из WhatsApp, из уведомления) — на адрес сайта из сборки.
    static let linkHost = "canastacerca.com"

    static func url(_ path: String) -> URL {
        URL(string: path, relativeTo: base)?.absoluteURL ?? base
    }

    /// Страница нашего сайта: та же схема, хост и порт, что у адреса из сборки.
    static func isSite(_ url: URL?) -> Bool {
        guard let url, let scheme = url.scheme?.lowercased() else { return false }
        return scheme == base.scheme?.lowercased() && url.host?.lowercased() == host.lowercased() && port(url) == port(base)
    }

    static func isSiteHost(_ host: String?) -> Bool {
        host?.lowercased() == Site.host.lowercased()
    }

    private static func port(_ url: URL) -> Int {
        url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80)
    }

    /// Метка клиента для своих запросов (public/openapi.yaml, «Метка клиента»): ios/<версия>+<сборка>.
    static var clientTag: String { "ios/\(version)+\(build)" }

    /// Масштаб шрифта телефона для подсказки «Letra grande» (docs/specs/letra-grande.md §3): Large = 1.
    @MainActor static var fontScale: Double {
        let sizes: [UIContentSizeCategory: Double] = [
            .extraSmall: 14, .small: 15, .medium: 16, .large: 17, .extraLarge: 19, .extraExtraLarge: 21,
            .extraExtraExtraLarge: 23, .accessibilityMedium: 28, .accessibilityLarge: 33,
            .accessibilityExtraLarge: 40, .accessibilityExtraExtraLarge: 47, .accessibilityExtraExtraExtraLarge: 53,
        ]
        let pt = sizes[UIApplication.shared.preferredContentSizeCategory] ?? 17
        return (pt / 17 * 100).rounded() / 100
    }
}

/// Строка как литерал JS (с кавычками и экранированием) — через JSON.
func jsString(_ s: String) -> String {
    if let data = try? JSONSerialization.data(withJSONObject: [s]), let text = String(data: data, encoding: .utf8) {
        return String(text.dropFirst().dropLast())
    }
    return "\"\""
}
