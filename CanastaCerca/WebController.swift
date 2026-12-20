import SwiftUI
import UIKit
import WebKit

/// Сайт Canasta Cerca в одном WKWebView (docs/specs/mobile.md §3.1–3.2, как Android-оболочка):
/// мост window.CanastaApp только на нашем адресе, чужие ссылки — в своих приложениях, камера — только нашему сайту,
/// «потянуть — обновить», свайп «назад», экран «не открылось» (в том числе когда первого кадра нет 30 с),
/// меню сайта внизу заменено нижней панелью приложения (AppModel, NativeTabBar).
@MainActor
final class WebController: NSObject, ObservableObject {
    let webView: WKWebView
    weak var model: AppModel?
    /// Заставка с Firu поверх сайта (T13, Splash.swift).
    let splash: SplashController

    private var urlObservation: NSKeyValueObservation?
    private var firstFrameTimer: Timer?
    private var failedURL: URL?
    private var backgroundSince: Date?
    private let refresh: UIRefreshControl

    /// Первый кадр сайта при запуске и после «Reintentar» — не дольше (как Android 0.3.5, W329 п. 5).
    private let firstFrameSeconds: TimeInterval = 30

    var currentPath: String { webView.url.map { $0.path.isEmpty ? "/" : $0.path } ?? "/" }

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true // сканер сайта (запасной) — камера в странице, не на весь экран
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default() // корзина, адрес, способы оплаты — localStorage сайта, между запусками
        // Системный User-Agent + метка: по ней сервер отличает приложение, по системной части — iOS
        config.applicationNameForUserAgent = "Mobile/15E148 CanastaCercaIOS/\(Site.version)"
        config.dataDetectorTypes = []
        webView = WKWebView(frame: .zero, configuration: config)
        refresh = UIRefreshControl()
        splash = SplashController()
        super.init()

        let ucc = config.userContentController
        ucc.addUserScript(WKUserScript(source: Self.bridgeScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        ucc.add(WeakMessageHandler(self), name: "canastaNative")

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true // кнопки «назад» нет — свайп от края
        webView.allowsLinkPreview = false // долгое нажатие на карточку — без превью ссылки
        webView.isOpaque = false
        webView.backgroundColor = Theme.uiBackground
        webView.scrollView.backgroundColor = Theme.uiBackground
        webView.underPageBackgroundColor = Theme.uiBackground
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true } // Safari → Разработка на Mac
        #endif

        refresh.addTarget(self, action: #selector(pulled), for: .valueChanged)
        webView.scrollView.refreshControl = refresh
        // T20: можно ли тянуть — спрашиваем страницу в момент касания (как PULL_OK на Android)
        webView.scrollView.panGestureRecognizer.addTarget(self, action: #selector(panned(_:)))
        KeyboardBar.hide(in: webView) // T21: без панели «˄ ˅ ✓» над клавиатурой

        urlObservation = webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in
                guard let self, let url = wv.url, Site.isSite(url) else { return }
                self.model?.pathChanged(url.path.isEmpty ? "/" : url.path)
            }
        }

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(didEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(willEnterForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    // MARK: Загрузка

    /// Первый запуск: адрес из сборки; ключ закрытого режима (?k=…) — если cookie с ним ещё нет.
    func start() {
        splash.ensure()
        refreshConfig()
        guard webView.url == nil else { return }
        startURL { [weak self] url in self?.load(url) }
    }

    private func startURL(_ done: @escaping (URL) -> Void) {
        let base = Site.base
        guard !Site.accessKey.isEmpty else { return done(base) }
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            let has = cookies.contains { $0.name == "cc_k" && Site.isSiteHost($0.domain.trimmingCharacters(in: CharacterSet(charactersIn: "."))) }
            var c = URLComponents(url: base, resolvingAgainstBaseURL: false)
            if !has { c?.queryItems = [URLQueryItem(name: "k", value: Site.accessKey)] }
            done(c?.url ?? base)
        }
    }

    private func load(_ url: URL) {
        failedURL = nil
        webView.load(URLRequest(url: url))
        watchFirstFrame()
    }

    /// Раздел сайта: на странице приложения сайта — его же переходом (без перезагрузки), иначе — загрузкой.
    func go(_ path: String, then follow: String? = nil) {
        if model?.failed == true || webView.url == nil || !Site.isSite(webView.url) {
            model?.failed = false
            startURL { [weak self] url in
                guard var c = URLComponents(url: Site.url(path), resolvingAgainstBaseURL: false) else { return }
                // ?k=… добавляем к параметрам ссылки, а не вместо них: корзина из ссылки (?b=…&s=…) — та же (T16, Q174)
                if let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems {
                    let own = c.queryItems ?? []
                    c.queryItems = own + q.filter { k in !own.contains { $0.name == k.name } }
                }
                self?.load(c.url ?? Site.url(path))
            }
            return
        }
        // then — что сделать на странице после перехода (например, прокрутить к «Borrar mis datos»)
        let then = follow.map { "setTimeout(function(){try{\($0)}catch(e){}},700);" } ?? ""
        // T25: высоту страницы решает сайт (W569): вкладка возвращает на место, где человек был в этом разделе, новая
        // страница по ссылке — сверху. Сами наверх не прокручиваем; повторное нажатие на открытую вкладку — scrollToTop()
        let js = "(function(p){if(typeof navigate==='function'&&document.querySelector('.tabbar')){navigate(p);\(then)return true}location.assign(p);return false})(\(jsString(path)))"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func scrollToTop() {
        webView.evaluateJavaScript("scrollTo({top:0,behavior:'smooth'})", completionHandler: nil)
    }

    /// Пункт «Escanear»: сканер сайта (он сам зовёт CanastaApp.scan → VisionKit). false — сайта на экране нет.
    func openSiteScanner(_ done: @escaping (Bool) -> Void) {
        guard model?.failed != true, Site.isSite(webView.url) else { return done(false) }
        webView.evaluateJavaScript("typeof openScanner==='function'?(openScanner('app-tab'),true):false") { result, _ in
            done((result as? Bool) == true)
        }
    }

    func retry() {
        model?.failed = false
        if let url = failedURL ?? webView.url, Site.isSite(url) { load(url) } else { startURL { [weak self] in self?.load($0) } }
    }

    @objc private func pulled() {
        if model?.failed == true { return retry() }
        // T20: в открытой панели сайта, под листом или приветствием, в поле или на карусели — не обновляем: страница
        // перезагрузилась бы вместе с тем, что человек отмечает (запись ГД на iPhone mini 16.12, 2:19: пропали 5 способов)
        guard pullOK, model?.dialogOpen != true else {
            refresh.endRefreshing()
            return
        }
        webView.reload()
    }

    /// Ответ страницы на касание этого жеста (T20): пока ответа нет — нельзя.
    private var pullOK = false

    /// T20 (`docs/specs/iphone-mini-2026-12-16.md` §2.7 п. 1, `mobile.md` §3.2): «потянуть — обновить» — только когда
    /// страница в самом верху, нет открытой панели (<dialog>), прокрутка страницы не заперта (лист, приветствие на весь
    /// экран), палец не в поле, не на карусели, не на карте и не в области со своей прокруткой. Решает страница (pullCheck,
    /// тот же код, что PULL_OK на Android) в момент касания; нельзя — индикатор на этот жест снимаем совсем.
    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            pullOK = false
            guard model?.failed != true, Site.isSite(webView.url) else { return }
            if model?.dialogOpen == true { return hideRefresh() }
            let scroll = webView.scrollView
            let p = pan.location(in: webView)
            let z = max(scroll.zoomScale, 0.01)
            let x = p.x / z, y = (p.y - scroll.adjustedContentInset.top) / z
            webView.evaluateJavaScript("\(Self.pullCheck)(\(x),\(y))") { [weak self] result, _ in
                let ok = (result as? Bool) == true
                Task { @MainActor in
                    guard let self else { return }
                    self.pullOK = ok
                    if !ok { self.hideRefresh() }
                }
            }
        case .ended, .cancelled, .failed:
            // Следующий жест — снова с индикатором (если этот не обновляет страницу прямо сейчас)
            if webView.scrollView.refreshControl == nil { webView.scrollView.refreshControl = refresh }
        default:
            break
        }
    }

    private func hideRefresh() {
        guard !refresh.isRefreshing, webView.scrollView.refreshControl != nil else { return }
        webView.scrollView.refreshControl = nil
    }

    private func watchFirstFrame() {
        firstFrameTimer?.invalidate()
        firstFrameTimer = Timer.scheduledTimer(withTimeInterval: firstFrameSeconds, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.stalled() }
        }
    }

    private func stalled() {
        guard model?.failed != true else { return }
        failedURL = webView.url
        webView.stopLoading()
        showError()
    }

    private func showError() {
        #if DEBUG
        NSLog("CC: error %@", failedURL?.absoluteString ?? "")
        #endif
        firstFrameTimer?.invalidate()
        refresh.endRefreshing()
        model?.failed = true
        splash.finish(animated: true)
    }

    /// Приложение долго было свёрнуто (iOS держит его в памяти сутками): сайт мог выйти заново — обновляем,
    /// если не открыта панель сайта. Корзина, адрес и оплата — в localStorage, не теряются.
    @objc private func didEnterBackground() { backgroundSince = Date() }

    @objc private func willEnterForeground() {
        refreshConfig()
        guard let since = backgroundSince, Date().timeIntervalSince(since) > 30 * 60, model?.dialogOpen == false else { return }
        backgroundSince = nil
        // Окно поверх страницы, не <dialog> (приветствие, «Modo cocina», поиск, фильтры), или курсор в поле — не трогаем:
        // перезагрузка закрыла бы его вместе с выбранным (как CAN_RELOAD на Android, 16.12)
        webView.evaluateJavaScript(Self.canReload) { [weak self] result, _ in
            let ok = (result as? Bool) == true
            Task { @MainActor in if ok { self?.webView.reload() } }
        }
    }

    /// Выключатели из /api/config (AppConfig, T17): поменялись — мост с новыми функциями со следующей загрузки страницы.
    private func refreshConfig() {
        AppConfig.refresh { [weak self] in
            guard let self else { return }
            let ucc = self.webView.configuration.userContentController
            ucc.removeAllUserScripts()
            ucc.addUserScript(WKUserScript(source: Self.bridgeScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true))
            #if DEBUG
            self.debugScripts.forEach { ucc.addUserScript(WKUserScript(source: $0, injectionTime: .atDocumentStart, forMainFrameOnly: true)) }
            #endif
        }
    }

    #if DEBUG
    /// Скрипты проверки в симуляторе (SelfCheck): с первой строки каждой страницы, переживают пересборку моста.
    private var debugScripts: [String] = []

    func addDebugScript(_ source: String) {
        debugScripts.append(source)
        webView.configuration.userContentController.addUserScript(
            WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }
    #endif

    /// Можно ли «потянуть — обновить» из точки касания (x, y в CSS px) — тот же код, что PULL_OK в Android
    /// (`MainActivity.kt`, T3): страница в самом верху, нет открытой панели (<dialog>), страница не увеличена пальцами,
    /// прокрутка страницы не заперта (лист, приветствие), под пальцем нет карусели, карты, поля ввода, своей прокрутки и
    /// touch-action без вертикали. Меняется — в обоих приложениях сразу.
    static let pullCheck =
        "(function(x,y){try{var d=document,se=d.scrollingElement||d.documentElement,b=d.body,vv=window.visualViewport;" +
        "if(!b||window.scrollY>0||(se&&se.scrollTop>0)||d.querySelector('dialog[open]'))return false;" +
        "if(vv&&vv.width*1.02<d.documentElement.clientWidth)return false;" +
        "var oh=function(e){var s=getComputedStyle(e);return s.overflowY==='hidden'||s.overflow==='hidden';};" +
        "if(oh(b)||oh(d.documentElement))return false;" +
        "for(var el=d.elementFromPoint(x,y);el&&el!==b&&el!==d.documentElement;el=el.parentElement){" +
        "var t=el.tagName;if(t==='CANVAS'||t==='INPUT'||t==='TEXTAREA'||t==='SELECT'||el.isContentEditable)return false;" +
        "var c=el.classList;if(c&&(c.contains('maplibregl-map')||c.contains('leaflet-container')))return false;" +
        "var s=getComputedStyle(el),ta=s.touchAction||'';" +
        "if(ta==='none'||(ta.indexOf('pan-x')>=0&&ta.indexOf('pan-y')<0))return false;" +
        "if((s.overflowX==='auto'||s.overflowX==='scroll')&&el.scrollWidth>el.clientWidth+1)return false;" +
        "if((s.overflowY==='auto'||s.overflowY==='scroll')&&el.scrollHeight>el.clientHeight+1)return false;}" +
        "return true;}catch(e){return false;}})"

    /// Можно ли перезагрузить страницу сейчас — тот же код, что CAN_RELOAD в Android: нет <dialog>, курсора в поле и
    /// слоя поверх страницы (он всегда запирает прокрутку: onb-lock, ck-on, srch-on, cm-lock, map-big-on).
    static let canReload =
        "(function(){var d=document,a=d.activeElement,t=a&&a.tagName,b=d.body;" +
        "var oh=function(e){if(!e)return false;var s=getComputedStyle(e);return s.overflowY==='hidden'||s.overflow==='hidden';};" +
        "return !d.querySelector('dialog[open]')&&!oh(d.documentElement)&&!oh(b)&&" +
        "!(t==='INPUT'||t==='TEXTAREA'||t==='SELECT'||(a&&a.isContentEditable));})()"

    // MARK: Мост window.CanastaApp (docs/specs/mobile.md §3.2)

    fileprivate func onMessage(_ message: WKScriptMessage) {
        // Только наша страница в главном окне: на чужих страницах моста нет
        guard message.frameInfo.isMainFrame, Site.isSiteHost(message.frameInfo.securityOrigin.host) else { return }
        guard let body = message.body as? [String: Any], let call = body["call"] as? String else { return }
        let arg = body["arg"] as? [String: Any] ?? [:]
        switch call {
        case "chrome":
            model?.siteChrome(
                dialog: arg["dialog"] as? Bool ?? false,
                badge: (arg["badge"] as? NSNumber)?.intValue ?? 0,
                lang: arg["lang"] as? String ?? "es"
            )
        case "tabs":
            // T18: tabs(false) — онбординг на весь экран, нижняя панель приложения уходит; tabs(true) — возвращается
            model?.siteTabs(arg["show"] as? Bool ?? true)
        case "haptic":
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case "share":
            share(arg)
        case "scan":
            // {price: true} — и цена ценника полки (T15): data {code, price, sure}; цены не нашлось — только code
            model?.scanForSite(withPrice: (arg["price"] as? Bool ?? false) && AppConfig.flagOn("readPrice")) { [weak self] code, price, unavailable in
                if let code {
                    var data: [String: Any] = ["code": code]
                    if let price {
                        data["price"] = price.value
                        data["sure"] = price.sure
                    }
                    self?.reply("scan", ok: true, data: data)
                } else if unavailable {
                    self?.reply("scan", ok: false, data: ["error": "unavailable"])
                } else {
                    self?.reply("scan", ok: false)
                }
            }
        case "openSettings":
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        case "listen":
            // T19: {lang: 'es-AR' | 'ru-RU' | 'en-US'}; ответ {text} или {error: denied | unavailable | nomatch}.
            // Выключатель — флаг listen в /api/config (§3.6)
            guard AppConfig.flagOn("listen") else { return reply("listen", ok: false, data: ["error": "unavailable"]) }
            let lang = (arg["lang"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? Voice.defaultLang
            model?.listenForSite(lang: lang) { [weak self] text, error in
                if let text {
                    self?.reply("listen", ok: true, data: ["text": text])
                } else {
                    self?.reply("listen", ok: false, data: error.map { ["error": $0] as [String: Any] } ?? [:])
                }
            }
        case "readPrice":
            // T15: {gondola: true} — после сканера; ответ {price, edited, sure} или {error: 'unavailable' | 'denied'}.
            // Выключатель readPrice: false (T17) — сразу «нет», не дожидаясь новой страницы без функции
            guard AppConfig.flagOn("readPrice") else { return reply("readPrice", ok: false, data: ["error": "unavailable"]) }
            model?.readPriceForSite(gondola: arg["gondola"] as? Bool ?? false) { [weak self] price, edited, error in
                if let price {
                    self?.reply("readPrice", ok: true, data: ["price": price.value, "edited": edited, "sure": price.sure])
                } else {
                    self?.reply("readPrice", ok: false, data: error.map { ["error": $0] as [String: Any] } ?? [:])
                }
            }
        case "ready":
            // Сайт нарисовал каркас (W398): заставка уходит; rect — где логотип шапки (W419), без него — затухание
            splash.leave(SplashController.rect(arg["rect"]), site: webView)
        default:
            break
        }
    }

    /// Ответ сайту — событием «canastaapp» на window: {call, ok, data} (public/app.js → appCall).
    private func reply(_ call: String, ok: Bool, data: [String: Any]? = nil) {
        var payload: [String: Any] = ["call": call, "ok": ok]
        if let data { payload["data"] = data }
        guard let json = try? JSONSerialization.data(withJSONObject: payload), let text = String(data: json, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.dispatchEvent(new CustomEvent('canastaapp',{detail:\(jsString(text))}))", completionHandler: nil)
    }

    /// Системное меню «Compartir»: CanastaApp.share({text, url, image}), image — data:image/…;base64,…
    private func share(_ arg: [String: Any]) {
        let text = (arg["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let link = (arg["url"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var items: [Any] = []
        if let image = Self.image(fromDataURL: arg["image"] as? String) { items.append(image) }
        let body = link.isEmpty || text.contains(link) ? text : (text.isEmpty ? link : "\(text) \(link)")
        if !body.isEmpty { items.append(body) }
        guard !items.isEmpty else { return reply("share", ok: false, data: ["error": "empty"]) }
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        sheet.completionWithItemsHandler = { [weak self] _, completed, _, _ in
            Task { @MainActor in self?.reply("share", ok: completed) }
        }
        Presenter.present(sheet, from: webView)
    }

    private static func image(fromDataURL s: String?) -> UIImage? {
        guard let s, s.hasPrefix("data:image/"), let comma = s.firstIndex(of: ",") else { return nil }
        guard let data = Data(base64Encoded: String(s[s.index(after: comma)...]), options: .ignoreUnknownCharacters) else { return nil }
        return UIImage(data: data)
    }

    /// Что видит сайт: window.CanastaApp с info(), share(), scan(), haptic(), openSettings(), ready() — только на нашем адресе.
    /// И нижняя панель: меню сайта (.tabbar) скрыто, на его месте — панель приложения той же высоты (66 px + отступ
    /// снизу), поэтому полосы сайта над меню (корзина, «Agregar») остаются на своих местах. Сайт сообщает приложению:
    /// открыта ли панель (<dialog>), сколько в корзине (значок меню сайта) и язык.
    private static func bridgeScript() -> String {
        let info: [String: Any] = [
            "platform": "ios",
            "version": "\(Site.version)+\(Site.build)",
            "push": "off",
            "fontScale": Site.fontScale,
            "scan": Scanner.nativeAvailable,
            // T15: scan({price: true}) читает и цену ценника (в Android — нет: там scan(), затем readPrice({gondola: true}));
            // выключатель readPrice в /api/config (T17) убирает и это, и readPrice
            "scanPrice": Scanner.nativeAvailable && AppConfig.flagOn("readPrice"),
        ]
        let infoText = (try? JSONSerialization.data(withJSONObject: info)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        // location.host страницы: хост и порт, если он не стандартный (демо на localhost:3000)
        let hostPort = Site.base.port.map { Site.host + ":" + String($0) } ?? Site.host
        return """
        (function () {
          if (location.host !== \(jsString(hostPort))) return;
          if (window.CanastaApp) return;
          var h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.canastaNative;
          if (!h) return;
          var INFO = \(jsString(infoText));
          function post(call, arg) { try { h.postMessage({ call: call, arg: arg || {} }); } catch (e) {} }
          // T18: на какой странице сайт спрятал панель; ушёл с неё (переход внутри сайта) — панель вернуть самим
          var hidPath = null;
          window.CanastaApp = {
            info: function () { return INFO; },
            share: function (d) { post('share', d || {}); },
            scan: function (o) { post('scan', o || {}); },
            haptic: function (k) { post('haptic', { kind: String(k || 'tap') }); },
            openSettings: function () { post('openSettings'); },
            tabs: function (show) {
              var s = show !== false;
              hidPath = s ? null : location.pathname;
              post('tabs', { show: s });
            },
            \(Scanner.nativeAvailable && AppConfig.flagOn("readPrice") ? "readPrice: function (o) { post('readPrice', o || {}); }," : "")
            \(Voice.available() && AppConfig.flagOn("listen") ? "listen: function (o) { post('listen', o || {}); }," : "")
            ready: function (info) {
              var r = info;
              if (typeof r === 'string') { try { r = JSON.parse(r); } catch (e) { r = null; } }
              post('ready', { rect: r && typeof r === 'object' ? r : null });
            }
          };
          var root = document.documentElement;
          root.classList.add('cc-app-ios');
          var css = document.createElement('style');
          css.textContent = '.tabbar{visibility:hidden!important;pointer-events:none!important}';
          root.appendChild(css);
          var last = '';
          function report() {
            var badge = 0, lang = 'es';
            try {
              var b = document.querySelector('.tabbar [data-basket-badge]');
              if (b && !b.hidden) badge = parseInt(b.textContent, 10) || 0;
              var s = JSON.parse(localStorage.getItem('canasta-cerca-v1') || '{}');
              if (s && s.lang) lang = String(s.lang);
            } catch (e) {}
            var cur = { dialog: !!document.querySelector('dialog[open]'), badge: badge, lang: lang };
            var key = JSON.stringify(cur);
            if (key !== last) { last = key; post('chrome', cur); }
            if (hidPath !== null && location.pathname !== hidPath) { hidPath = null; post('tabs', { show: true }); }
          }
          function ready() {
            // Страницы без меню сайта (политика, условия): отступ снизу под панель приложения
            if (!document.querySelector('.tabbar')) {
              var pad = document.createElement('style');
              pad.textContent = 'body{padding-bottom:calc(66px + env(safe-area-inset-bottom))!important}';
              root.appendChild(pad);
            }
            report();
            try { new MutationObserver(report).observe(root, { subtree: true, childList: true, attributes: true, attributeFilter: ['open', 'hidden'] }); } catch (e) {}
          }
          if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', ready); else ready();
          setInterval(report, 1500);
        })();
        """
    }
}

// MARK: - Навигация и окна

extension WebController: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        let scheme = url.scheme?.lowercased() ?? ""
        // Окна внутри страницы (карта, рамки) — как есть; служебные адреса — тоже
        if action.targetFrame?.isMainFrame == false || ["about", "blob", "data", "javascript"].contains(scheme) {
            return decisionHandler(.allow)
        }
        if Site.isSite(url) { return decisionHandler(.allow) }
        // Наша ссылка canastacerca.com (в отладочной сборке сайт может быть на другом адресе) — на адрес из сборки
        if (scheme == "https" || scheme == "http"), url.host?.lowercased() == Site.linkHost, !Site.isSiteHost(Site.linkHost) {
            decisionHandler(.cancel)
            var c = URLComponents(url: url, resolvingAgainstBaseURL: false)
            c?.scheme = Site.base.scheme
            c?.host = Site.base.host
            c?.port = Site.base.port
            if let u = c?.url { load(u) }
            return
        }
        // WhatsApp, «Cómo llegar», сайты сетей, tel:, mailto: — в своих приложениях
        decisionHandler(.cancel)
        UIApplication.shared.open(url)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        // 401 — ключ закрытого режима не тот; 5xx — сервер не отвечает. Свою 404 сайт рисует сам
        if response.isForMainFrame, let http = response.response as? HTTPURLResponse, http.statusCode == 401 || http.statusCode >= 500 {
            failedURL = response.response.url
            decisionHandler(.cancel)
            showError()
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        firstFrameTimer?.invalidate()
        KeyboardBar.hide(in: webView) // T21: вид страницы мог смениться (новый процесс страницы)
        // Новая страница (не переход внутри сайта) — панель снова видна, даже если прежняя её спрятала (T18)
        model?.siteTabs(true)
        // Заставка ждёт ready() сайта не дольше 8 с после первого кадра
        splash.siteCommitted(webView)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        #if DEBUG
        NSLog("CC: loaded %@", webView.url?.path ?? "")
        #endif
        refresh.endRefreshing()
        failedURL = nil
        splash.siteFinished(webView)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        refresh.endRefreshing()
    }

    private func failed(_ error: Error) {
        let e = error as NSError
        // Отменённый переход (новый поверх старого) и переход, который мы сами отдали другому приложению, — не ошибка
        if e.code == NSURLErrorCancelled || (e.domain == "WebKitErrorDomain" && e.code == 102) { return }
        failedURL = (e.userInfo[NSURLErrorFailingURLErrorKey] as? URL) ?? webView.url
        showError()
    }

    /// Процесс страницы завершился (мало памяти): открываем сайт заново — корзина и адрес в localStorage.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    /// window.open и target=_blank: наш адрес — здесь же, чужой — в своём приложении.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            if Site.isSite(url) { webView.load(URLRequest(url: url)) } else { UIApplication.shared.open(url) }
        }
        return nil
    }

    /// Камера (запасной сканер сайта) — только нашему сайту.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(Site.isSiteHost(origin.host) && type == .camera ? .grant : .deny)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        if !Presenter.present(alert, from: webView) { completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: model?.t(.cancel) ?? "Cancelar", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        if !Presenter.present(alert, from: webView) { completionHandler(false) }
    }
}

/// WKUserContentController держит обработчик сильной ссылкой — через прокладку, чтобы не было цикла.
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WebController?
    init(_ target: WebController) { self.target = target }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let target = self.target
        Task { @MainActor in target?.onMessage(message) }
    }
}

/// Показать системное окно (меню «Compartir», alert) поверх того, что сейчас на экране.
@MainActor
enum Presenter {
    @discardableResult
    static func present(_ vc: UIViewController, from view: UIView) -> Bool {
        guard var top = view.window?.rootViewController ?? UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow?.rootViewController }).first else { return false }
        while let next = top.presentedViewController { top = next }
        if let pop = vc.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 80, width: 1, height: 1)
        }
        top.present(vc, animated: true)
        return true
    }
}
