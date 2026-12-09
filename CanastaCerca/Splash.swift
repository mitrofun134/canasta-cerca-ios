import SwiftUI
import UIKit
import WebKit

/// Заставка с Firu (T13, design/specs/ARRANQUE.md §4; T11, docs/specs/carga.md §5).
///
/// Кадр 0 — LaunchScreen (Info.plist → UILaunchScreen: фон LaunchBg #0b5cad и SplashIcon — жёлтый круг 160 pt с головой
/// по центру экрана). Дальше — splash.html дизайнера (из бандла, без сети) в прозрачном WKWebView поверх сайта, на весь
/// экран, как LaunchScreen: её кадр 0 совпадает с ним пиксель в пиксель. Сайт с каркасом (W398) говорит
/// CanastaApp.ready(info) — солнце летит в логотип шапки ({x, y, size, radius, header} от сайта, W419), синий
/// сворачивается в шапку; без info — затухание. Не раньше 0,9 с от показа (прыжок Firu не обрываем), ready() нет 8 с
/// после первого кадра сайта — затухание; старый сайт без ready() — уходим, как только он загрузился; экран ошибки —
/// сразу. Только при запуске приложения: из фона — без заставки.
@MainActor
final class SplashController: NSObject, WKNavigationDelegate {
    weak var model: AppModel?
    /// WKWebView с splash.html; nil — заставки нет (ушла или не нашлась в бандле).
    private(set) var view: WKWebView?

    private var shownAt = Date()
    private var leaving = false
    private var timeout: Timer?

    /// Выход — не раньше (ARRANQUE §2); «солнце → логотип» ~620 мс; затухание без логотипа — 200 мс.
    private let minSeconds: TimeInterval = 0.9
    private let exitSeconds: TimeInterval = 0.65
    private let fadeSeconds: TimeInterval = 0.22
    private let tailSeconds: TimeInterval = 0.15
    /// ready() ждём не дольше стольких секунд после первого кадра сайта (как раньше Firu).
    private let maxSeconds: TimeInterval = 8

    /// loading — скрипты сайта ещё грузятся; waits — сайт с каркасом (W398) сам скажет ready(); ready — старый сайт.
    static let readyState = "(function(){if(document.readyState==='loading')return 'loading';" +
        "return (typeof skel==='function'&&window.CanastaApp&&typeof CanastaApp.ready==='function')?'waits':'ready';})()"

    override init() {
        super.init()
        guard let file = Bundle.main.url(forResource: "splash", withExtension: "html") else { return }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let v = WKWebView(frame: .zero, configuration: config)
        v.isOpaque = false
        v.backgroundColor = .clear
        v.scrollView.backgroundColor = .clear
        v.scrollView.isScrollEnabled = false
        v.scrollView.bounces = false
        v.scrollView.contentInsetAdjustmentBehavior = .never
        // Строку «Buscando…» VoiceOver не читает: сайт сам скажет «Cargando…» (W398). Касания до сайта не доходят
        v.accessibilityElementsHidden = true
        v.navigationDelegate = self
        // Язык — телефона (сайт ещё не открыт): ru, en, иначе es. «Уменьшение движения» — кадр без движения (still=1;
        // WKWebView и сам отдаёт странице prefers-reduced-motion)
        let lang = String((Locale.preferredLanguages.first ?? "es").prefix(2))
        var c = URLComponents(url: file, resolvingAgainstBaseURL: false)
        // hold=1 — анимация стоит на кадре 0, пока заставка не на экране (splashGo в didFinish)
        var q = [URLQueryItem(name: "lang", value: lang), URLQueryItem(name: "hold", value: "1")]
        if UIAccessibility.isReduceMotionEnabled { q.append(URLQueryItem(name: "still", value: "1")) }
        c?.queryItems = q
        v.loadFileURL(c?.url ?? file, allowingReadAccessTo: file.deletingLastPathComponent())
        view = v
        shownAt = Date()
    }

    /// Запуск приложения: splash.html в бандле не нашлась — сразу сайт.
    func ensure() {
        if view == nil { finish(animated: false) }
    }

    /// splash.html загрузилась (под ней — та же картинка кадра 0): через кадр запускаем анимацию, отсюда — 0,9 с до выхода.
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === view else { return }
        shownAt = Date()
        Task { @MainActor [weak self, weak webView] in
            try? await Task.sleep(nanoseconds: 50_000_000)
            guard let self, let webView, webView === self.view else { return }
            self.shownAt = Date()
            webView.evaluateJavaScript("window.splashGo && window.splashGo()", completionHandler: nil)
        }
    }

    /// Первый кадр сайта: ready() ждём не дольше maxSeconds.
    func siteCommitted(_ site: WKWebView) {
        guard model?.splash == true, !leaving, timeout == nil else { return }
        timeout = Timer.scheduledTimer(withTimeInterval: maxSeconds, repeats: false) { [weak self, weak site] _ in
            Task { @MainActor in
                guard let self, let site else { return }
                self.leave(nil, site: site)
            }
        }
    }

    /// Сайт загрузился: старый сайт без ready() (или без моста) — уходим (T11 п. 3); с каркасом — ждём его ready().
    func siteFinished(_ site: WKWebView) {
        guard model?.splash == true, !leaving else { return }
        site.evaluateJavaScript(Self.readyState) { [weak self, weak site] result, _ in
            let state = result as? String
            Task { @MainActor in
                guard let self, let site else { return }
                switch state {
                case "loading":
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    self.siteFinished(site)
                case "waits":
                    break
                default:
                    self.leave(nil, site: site)
                }
            }
        }
    }

    /// CanastaApp.ready(info) от сайта — {x, y, size, radius, header} в CSS px сайта, только числа; иначе nil.
    static func rect(_ raw: Any?) -> [String: Double]? {
        guard let d = raw as? [String: Any] else { return nil }
        var out: [String: Double] = [:]
        for key in ["x", "y", "size", "header", "radius"] {
            guard let n = (d[key] as? NSNumber)?.doubleValue, n.isFinite, (0...10_000).contains(n) else {
                if key == "radius" { continue }
                return nil
            }
            out[key] = n
        }
        return out
    }

    /// Выход: rect — где логотип шапки сайта (солнце летит в него), nil — затухание.
    func leave(_ rect: [String: Double]?, site: WKWebView) {
        guard model?.splash == true else { return }
        guard let v = view else { return finish(animated: false) }
        guard !leaving else { return }
        leaving = true
        #if DEBUG
        NSLog("CC: splash %@", rect == nil ? "fade" : "logo")
        #endif
        timeout?.invalidate()
        timeout = nil
        let wait = max(0, minSeconds - Date().timeIntervalSince(shownAt))
        Task { @MainActor [weak self, weak site] in
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            guard let self, self.view === v else { return }
            let target = rect.flatMap { r in site.flatMap { self.target(r, site: $0, splash: v) } }
            // Картинка кадра 0 под заставкой — прочь: синий splash.html сворачивается в шапку, под ним — сайт и панель
            self.model?.splashBackdrop = false
            guard let target else {
                // Затухание — сами (Core Animation), не страницей: в момент ready() сайт занят, анимация страницы могла бы
                // начаться с задержкой (Android 10.12, «под конец просаживается»)
                return self.finish(animated: true, duration: self.fadeSeconds)
            }
            // Солнце → логотип — анимация страницы; последние 150 мс доводим затуханием слоя
            v.evaluateJavaScript("window.splashExit && window.splashExit(\(target))", completionHandler: nil)
            try? await Task.sleep(nanoseconds: UInt64((self.exitSeconds - self.tailSeconds) * 1_000_000_000))
            guard self.view === v else { return }
            self.finish(animated: true, duration: self.tailSeconds)
        }
    }

    /// Логотип — из CSS px сайта в точки заставки: заставка на весь экран, сайт — ниже строки состояния; при «Letra
    /// grande» страница сайта увеличена (W239) — множитель из её масштаба.
    private func target(_ r: [String: Double], site: WKWebView, splash: WKWebView) -> String? {
        guard let x = r["x"], let y = r["y"], let size = r["size"], let header = r["header"] else { return nil }
        let zoom = Double(site.scrollView.zoomScale)
        let k = (0.3...5).contains(zoom) ? zoom : 1
        let a = site.convert(CGPoint.zero, to: nil)
        let b = splash.convert(CGPoint.zero, to: nil)
        let dx = Double(a.x - b.x), dy = Double(a.y - b.y)
        var out: [String: Double] = ["x": x * k + dx, "y": y * k + dy, "size": size * k, "header": header * k + dy]
        if let radius = r["radius"] { out["radius"] = radius * k }
        guard let data = try? JSONSerialization.data(withJSONObject: out) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Заставку — прочь; animated — затуханием слоя за duration, иначе сразу. WKWebView заставки освобождаем, когда
    /// слой уже исчез: пока идёт затухание, SwiftUI ещё рисует его.
    func finish(animated: Bool, duration: TimeInterval = 0.2) {
        timeout?.invalidate()
        timeout = nil
        let v = view
        let release = { [weak self] in
            v?.stopLoading()
            v?.navigationDelegate = nil
            if self?.view === v { self?.view = nil }
        }
        guard model?.splash == true else { return release() }
        if animated {
            withAnimation(.easeOut(duration: duration)) { model?.splash = false }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64((duration + 0.3) * 1_000_000_000))
                release()
            }
        } else {
            model?.splash = false
            release()
        }
    }
}

/// Слой заставки поверх всего: кадр 0 картинкой (как LaunchScreen) и splash.html — оба на весь экран, по центру экрана.
struct SplashLayer: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ZStack {
            if model.splashBackdrop {
                Color("LaunchBg")
                Image("SplashIcon")
                    .resizable()
                    .frame(width: 240, height: 240)
                    .accessibilityHidden(true)
            }
            if let v = model.web.splash.view {
                SiteWebView(webView: v)
            }
        }
        .ignoresSafeArea()
    }
}
