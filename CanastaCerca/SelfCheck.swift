#if DEBUG
import SwiftUI
import WebKit

/// Проверка приложения в симуляторе (CI «iOS — сборка» → tools/ci-check.sh): debug-сборка, запущенная с аргументом
/// -ccCheck, сама проходит путь человека по сайту в приложении и пишет в журнал:
///   «CC: check ok <что>» / «CC: check FAIL <что> — <как вышло>»; «CC: check shot <имя>» — снимок экрана сейчас
///   (скрипт снимает, приложение ждёт 2,5 с); «CC: check done <прошло>/<всего>» — конец.
/// Что проверяет: заставка уходит, мост window.CanastaApp и info(), приветствие на весь экран без нижней панели и
/// «Ahora no» (T18, W450), пункты панели ведут в разделы, <dialog> сайта прячет панель, tabs(false) и уход со страницы,
/// «потянуть — обновить» только где можно (T20), подпись «Categorías» (T22), ссылки canastacerca.com в открытом
/// приложении и с нуля (параметры ссылки не теряются, T16), ошибки JS на страницах.
/// Только в debug-сборке: в TestFlight и App Store этого кода нет.
@MainActor
final class SelfCheck {
    static var asked: Bool { ProcessInfo.processInfo.arguments.contains("-ccCheck") }
    private static var current: SelfCheck?

    /// До загрузки сайта: ошибки JS всех страниц — в sessionStorage «ccErr» (с первой строки каждой страницы).
    static func prepare(_ web: WebController) {
        guard asked else { return }
        web.addDebugScript("""
        (function () {
          function add(s) {
            try {
              var a = JSON.parse(sessionStorage.getItem('ccErr') || '[]');
              a.push(location.pathname + ': ' + s);
              sessionStorage.setItem('ccErr', JSON.stringify(a.slice(-20)));
            } catch (e) {}
          }
          addEventListener('error', function (e) {
            if (!e.message) return; // не загрузилась картинка — не ошибка скрипта
            add(String(e.message) + ' @ ' + String(e.filename || '').split('/').pop() + ':' + (e.lineno || 0));
          });
          addEventListener('unhandledrejection', function (e) {
            add('promise: ' + String(e.reason && e.reason.message || e.reason));
          });
        })();
        """)
    }

    static func start(_ model: AppModel) {
        guard asked, current == nil else { return }
        let check = SelfCheck(model)
        current = check
        Task { await check.run() }
    }

    private let model: AppModel
    private var web: WKWebView { model.web.webView }
    private var passed = 0
    private var total = 0
    private var urls: [String] = []
    private var urlObservation: NSKeyValueObservation?

    private init(_ model: AppModel) {
        self.model = model
        // Какие адреса открывал WebView: ссылка с нуля должна прийти со своими параметрами (T16)
        urlObservation = model.web.webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in
                if let u = wv.url?.absoluteString { self?.urls.append(u) }
            }
        }
    }

    // MARK: Ход проверки

    private func run() async {
        let t0 = Date()
        log("start \(Site.version)+\(Site.build) \(Site.base.absoluteString)")
        check("заставка при запуске (T13)", model.splash, "заставки нет")
        let site = await wait(30) { await self.isTrue("document.readyState==='complete'&&!!document.querySelector('.appbar')") }
        check("сайт открылся", site, "нет шапки сайта за 30 с: \(web.url?.absoluteString ?? "без адреса"), экран ошибки: \(model.failed)")
        guard site else { return finish() }
        let gone = await wait(15) { !self.model.splash }
        check("заставка ушла (T11, T13)", gone, "заставка на экране и через 15 с после загрузки сайта")
        log("info заставка ушла через \(String(format: "%.1f", Date().timeIntervalSince(t0))) с после запуска")

        await bridge()
        await onboarding()
        await tabsAndPages()
        await dialog()
        await tabsBackOnNewPage()
        await pullAndTitles()
        await links()

        let errs = await json("JSON.parse(sessionStorage.getItem('ccErr')||'[]')") as? [String] ?? []
        check("без ошибок JS на страницах", errs.isEmpty, errs.prefix(5).joined(separator: " | "))
        finish()
    }

    /// Мост (docs/specs/mobile.md §3.2): функции, info(), сайт видит приложение и прячет своё меню.
    private func bridge() async {
        let keys = await json("Object.keys(window.CanastaApp||{}).sort()") as? [String] ?? []
        let need = ["haptic", "info", "openSettings", "ready", "scan", "share", "tabs"]
        let missing = need.filter { !keys.contains($0) }
        check("мост window.CanastaApp: \(need.joined(separator: ", "))", missing.isEmpty,
              "нет: \(missing.joined(separator: ", ")); есть: \(keys.joined(separator: ", "))")
        let price = Scanner.nativeAvailable && AppConfig.flagOn("readPrice")
        check("readPrice — только если телефон умеет (T15, T17)", keys.contains("readPrice") == price,
              "readPrice в мосте: \(keys.contains("readPrice")), сканер: \(Scanner.nativeAvailable)")

        let info = await json("JSON.parse(CanastaApp.info())") as? [String: Any] ?? [:]
        check("info(): platform ios", info["platform"] as? String == "ios", "\(info)")
        check("info(): версия сборки", info["version"] as? String == "\(Site.version)+\(Site.build)", "\(info["version"] ?? "нет")")
        check("info(): fontScale — 1 при обычном шрифте (T5)", (info["fontScale"] as? NSNumber)?.doubleValue == 1,
              "\(info["fontScale"] ?? "нет")")
        check("info(): scan и scanPrice — как у телефона", (info["scan"] as? Bool) == Scanner.nativeAvailable && (info["scanPrice"] as? Bool) == price,
              "scan: \(info["scan"] ?? "нет"), scanPrice: \(info["scanPrice"] ?? "нет")")
        let inApp = await isTrue("typeof inApp==='function'&&inApp()&&appInfo().platform==='ios'")
        let inAppRaw = await json("typeof inApp==='function'?[inApp(),appInfo()]:'нет inApp'")
        check("сайт видит приложение: inApp(), appInfo().platform", inApp, "\(inAppRaw ?? "нет ответа")")
        let menuHidden = await isTrue("(function(){var t=document.querySelector('.tabbar');return !t||getComputedStyle(t).visibility==='hidden'})()")
        // Сама панель приложения здесь ещё может быть спрятана: при первом запуске сверху уже приветствие (T18) — её
        // возвращение проверяет onboarding() («приветствие закрыто — панель вернулась»)
        check("меню сайта (.tabbar) спрятано — на его месте панель приложения", menuHidden,
              "меню сайта спрятано: \(menuHidden), barVisible: \(model.barVisible), tabsHidden: \(model.tabsHidden)")
        _ = await json("(CanastaApp.haptic('tap'),true)") // без ответа; в симуляторе не чувствуется — только «не падает»
    }

    /// Приветствие первого запуска (W428) — на весь экран, без нижней панели приложения (T18, W450), «Ahora no» дважды.
    private func onboarding() async {
        let shown = await wait(15) { await self.isTrue("!!document.querySelector('#onb-app .onb-s1 [data-onb=later]')") }
        let what = await json("(function(){var e=document.querySelector('#onb-app .onb');return e?e.className:'нет #onb-app'})()")
        check("приветствие на весь экран при первом запуске («1 de 2»)", shown, "\(what ?? "нет ответа")")
        guard shown else { return }
        let hidden = await wait(3) { self.model.tabsHidden && !self.model.barVisible }
        check("T18: под приветствием нижней панели приложения нет", hidden, "tabsHidden: \(model.tabsHidden), barVisible: \(model.barVisible)")
        let pullOnb = await pull(40, 300)
        check("T20: под приветствием «потянуть — обновить» нельзя", !pullOnb, "страница разрешила жест")
        await shot("onb-1")

        await click("#onb-app [data-onb=later]")
        let step2 = await wait(15) { await self.isTrue("!!document.querySelector('#onb-app .onb-s2 [data-onb=later]')") }
        let what2 = await json("(function(){var e=document.querySelector('#onb-app .onb');return e?e.className:'нет #onb-app'})()")
        check("«Ahora no» → «2 de 2» (способы оплаты)", step2, "\(what2 ?? "нет ответа")")
        check("T18: на шаге 2 панели нет", !model.barVisible, "barVisible: \(model.barVisible)")
        await shot("onb-2")

        await click("#onb-app [data-onb=later]")
        let closed = await wait(10) { await self.isTrue("!document.getElementById('onb-app')&&!document.documentElement.classList.contains('onb-lock')") }
        check("«Ahora no» на шаге 2 закрывает приветствие", closed, "#onb-app ещё на странице")
        let back = await wait(5) { !self.model.tabsHidden && self.model.barVisible }
        check("T18: приветствие закрыто — панель вернулась", back, "tabsHidden: \(model.tabsHidden), barVisible: \(model.barVisible)")
        await shot("onb-closed")
    }

    /// Пункты нижней панели ведут в свои разделы сайта, подсветка — по странице; «Recetas» — из «Más».
    private func tabsAndPages() async {
        let items: [(AppTab, String)] = [(.catalog, "/catalogo"), (.basket, "/canasta"), (.offers, "/")]
        for (tab, path) in items {
            model.tap(tab)
            let ok = await wait(10) {
                await self.isTrue("location.pathname===\(jsString(path))&&document.readyState==='complete'&&!!document.querySelector('.appbar')")
                    && self.model.tab == tab
            }
            check("панель: «\(tab.rawValue)» → \(path)", ok, "адрес: \(web.url?.path ?? "нет"), пункт: \(model.tab.rawValue)")
            if ok { await shot("tab-\(tab.rawValue)") }
        }
        model.open("/recetas")
        let ok = await wait(10) { await self.isTrue("location.pathname==='/recetas'&&document.readyState==='complete'") && self.model.tab == .more }
        check("«Más» → Recetas: раздел открылся, подсвечен «Más»", ok, "адрес: \(web.url?.path ?? "нет"), пункт: \(model.tab.rawValue)")
    }

    /// Открыта панель сайта (<dialog>) — панель приложения прячется, закрыта — возвращается.
    private func dialog() async {
        model.tap(.offers)
        _ = await wait(10) { await self.isTrue("location.pathname==='/'&&!!document.getElementById('dlg-loc')") }
        _ = await json("(function(){var d=document.getElementById('dlg-loc');if(d&&!d.open)d.showModal();return !!d})()")
        let hid = await wait(5) { self.model.dialogOpen && !self.model.barVisible }
        check("<dialog> сайта открыт — панели приложения нет", hid, "dialogOpen: \(model.dialogOpen), barVisible: \(model.barVisible)")
        let pullDlg = await pull(40, 300)
        check("T20: в открытой панели сайта «потянуть — обновить» нельзя", !pullDlg, "страница разрешила жест")
        await shot("dialog")
        _ = await json("(function(){var d=document.querySelector('dialog[open]');if(d)d.close();return true})()")
        let back = await wait(5) { !self.model.dialogOpen && self.model.barVisible }
        check("<dialog> закрыт — панель приложения на месте", back, "dialogOpen: \(model.dialogOpen), barVisible: \(model.barVisible)")
    }

    /// T20: на обычной странице в самом верху «потянуть — обновить» можно (проверка не запретила жест совсем); T22 — подпись.
    private func pullAndTitles() async {
        model.open("/privacidad")
        let ok = await wait(10) { await self.isTrue("location.pathname==='/privacidad'&&document.readyState==='complete'") }
        _ = await json("(scrollTo(0,0),true)")
        try? await Task.sleep(nanoseconds: 300_000_000)
        let pullPlain = await pull(40, 200)
        check("T20: на обычной странице в самом верху «потянуть» можно", ok && pullPlain, "страница открылась: \(ok), жест: \(pullPlain)")
        let content = web.scrollView.subviews.first { String(describing: type(of: $0)).hasPrefix("WKContent") }
        let cls = content.map { NSStringFromClass(type(of: $0)) } ?? "нет WKContentView"
        check("T21: панели «˄ ˅ ✓» над клавиатурой нет (свой класс вида страницы)", cls.hasSuffix("_CCNoAccessory") && content?.inputAccessoryView == nil, cls)
        let title = model.t(AppTab.catalog.title)
        check("T22: вкладка панели — «Categorías»", model.lang != "es" || title == "Categorías", "«\(title)»")
    }

    /// T18: tabs(false) прячет панель; сайт ушёл на другую страницу — панель возвращается сама.
    private func tabsBackOnNewPage() async {
        _ = await json("(CanastaApp.tabs(false),true)")
        let off = await wait(3) { self.model.tabsHidden && !self.model.barVisible }
        check("tabs(false) прячет панель", off, "tabsHidden: \(model.tabsHidden)")
        _ = await json("(navigate('/catalogo'),true)")
        let on = await wait(6) { !self.model.tabsHidden }
        check("T18: другая страница сайта — панель вернулась сама", on, "tabsHidden: \(model.tabsHidden), адрес: \(web.url?.path ?? "нет")")
    }

    /// Ссылки canastacerca.com (Universal Links, T16) — тем же кодом, что и onOpenURL.
    private func links() async {
        // В открытом приложении — переходом сайта
        model.openLink(URL(string: "https://canastacerca.com/recetas?src=ccwarm")!)
        let warm = await wait(10) { await self.isTrue("location.pathname==='/recetas'&&document.readyState==='complete'") }
        check("ссылка в открытом приложении → /recetas", warm, "адрес: \(web.url?.absoluteString ?? "нет")")

        // С нуля (на экране не сайт): параметры ссылки остаются, ключ ?k=… только добавляется (T16, 1.0.1)
        _ = web.load(URLRequest(url: URL(string: "about:blank")!))
        _ = await wait(5) { self.web.url?.absoluteString == "about:blank" }
        urls.removeAll()
        model.openLink(URL(string: "https://canastacerca.com/recetas?src=cccold&b=abc&s=2")!)
        let cold = await wait(15) {
            await self.isTrue("location.pathname==='/recetas'&&document.readyState==='complete'&&!!document.querySelector('.appbar')")
        }
        let asked = urls.first { $0.contains("/recetas") } ?? "нет"
        let keep = ["src=cccold", "b=abc", "s=2"].allSatisfy { asked.contains($0) }
        let key = Site.accessKey.isEmpty || asked.contains("k=")
        check("ссылка с нуля → /recetas с параметрами ссылки\(Site.accessKey.isEmpty ? "" : " и ключом")", cold && keep && key,
              "открылась: \(cold), адрес загрузки: \(asked)")
    }

    // MARK: Помощники

    private func finish() {
        log("done \(passed)/\(total)")
        urlObservation = nil
    }

    private func log(_ s: String) { NSLog("CC: check %@", s) }

    private func check(_ name: String, _ ok: Bool, _ detail: String) {
        total += 1
        if ok { passed += 1 }
        log(ok ? "ok \(name)" : "FAIL \(name) — \(detail)")
    }

    /// Снимок экрана: скрипт видит строку в журнале и снимает; ждём, пока снимет.
    private func shot(_ name: String) async {
        log("shot \(name)")
        try? await Task.sleep(nanoseconds: 2_500_000_000)
    }

    private func click(_ selector: String) async {
        _ = await json("(function(){var b=document.querySelector(\(jsString(selector)));if(b)b.click();return !!b})()")
        try? await Task.sleep(nanoseconds: 300_000_000)
    }

    /// Выражение JS на странице → значение через JSON (числа, строки, true/false, массивы, объекты); ошибка — nil.
    private func json(_ expr: String) async -> Any? {
        let script = "(function(){try{return JSON.stringify(\(expr))}catch(e){return null}})()"
        let wv = web
        let text: String? = await withCheckedContinuation { cont in
            wv.evaluateJavaScript(script) { result, _ in cont.resume(returning: result as? String) }
        }
        guard let text, let data = text.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
    }

    /// Разрешила бы страница «потянуть — обновить» из точки (x, y) — тот же вызов, что в WebController.panned (T20).
    private func pull(_ x: Double, _ y: Double) async -> Bool {
        await isTrue("\(WebController.pullCheck)(\(x),\(y))")
    }

    private func isTrue(_ expr: String) async -> Bool {
        (await json("!!(\(expr))") as? Bool) == true
    }

    private func wait(_ seconds: Double, _ ok: @escaping @MainActor () async -> Bool) async -> Bool {
        let until = Date().addingTimeInterval(seconds)
        while Date() < until {
            if await ok() { return true }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return await ok()
    }
}
#endif
