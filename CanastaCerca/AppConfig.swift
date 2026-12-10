import Foundation

/// Раздел `app` из GET /api/config (docs/specs/mobile.md §3.6) — выключатели того, что уже прошло проверку магазина.
/// Сейчас один: `readPrice` — цена с ценника (T15): `false` — в мосте нет `readPrice`, `info().scanPrice` = false, сканер
/// читает только код, как в 1.0.0 (T17). Флаг выключен только явным `false`; нет раздела, флагов или флага — включено
/// (как у Android). Последний ответ помним: действует с запуска и без сети. Спрашиваем при запуске и при возврате в
/// приложение — не чаще раза в 5 минут.
@MainActor
enum AppConfig {
    private static let storeKey = "cc.appConfig"
    private static var app: [String: Any] = stored()
    private static var askedAt: Date?

    static func flagOn(_ name: String) -> Bool {
        ((app["flags"] as? [String: Any])?[name] as? Bool) != false
    }

    /// changed — флаги стали другими (мост на страницах — со следующей загрузки, вызовы — сразу).
    static func refresh(changed: @escaping () -> Void) {
        if let askedAt, Date().timeIntervalSince(askedAt) < 5 * 60 { return }
        askedAt = Date()
        var req = URLRequest(url: Site.url("/api/config"), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(Site.clientTag, forHTTPHeaderField: "X-CC-Client")
        // Сайт закрыт ключом — тот же ключ cookie cc_k, что у страниц (как Android)
        if !Site.accessKey.isEmpty { req.setValue("cc_k=\(Site.accessKey)", forHTTPHeaderField: "Cookie") }
        req.httpShouldHandleCookies = false
        URLSession.shared.dataTask(with: req) { data, response, _ in
            guard (response as? HTTPURLResponse)?.statusCode == 200, let data,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            let fresh = root["app"] as? [String: Any] ?? [:]
            let saved = try? JSONSerialization.data(withJSONObject: fresh)
            Task { @MainActor in
                let before = (app["flags"] as? [String: Any]) ?? [:]
                let after = (fresh["flags"] as? [String: Any]) ?? [:]
                app = fresh
                if let saved { UserDefaults.standard.set(saved, forKey: storeKey) }
                if !NSDictionary(dictionary: before).isEqual(to: after) { changed() }
            }
        }.resume()
    }

    private static func stored() -> [String: Any] {
        guard let data = UserDefaults.standard.data(forKey: storeKey),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return obj
    }
}
