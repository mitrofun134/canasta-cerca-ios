import SwiftUI
import UIKit

/// Пять разделов нижней панели. Как меню сайта на телефоне (Ofertas, Categorías, Escanear, Recetas, Canasta), только
/// «Recetas» — первым пунктом в «Más»: там же — неделя, «Mi ahorro», способы оплаты и настройки приложения.
enum AppTab: String, CaseIterable, Identifiable {
    case offers, catalog, scan, basket, more

    var id: String { rawValue }

    var title: L {
        switch self {
        case .offers: return .offers
        case .catalog: return .catalog
        case .scan: return .scan
        case .basket: return .basket
        case .more: return .more
        }
    }

    var symbol: String {
        switch self {
        case .offers: return "tag"
        case .catalog: return "square.grid.2x2"
        case .scan: return "barcode.viewfinder"
        case .basket: return "basket"
        case .more: return "ellipsis.circle"
        }
    }

    /// Раздел сайта, который открывает пункт (у «Escanear» и «Más» — свои экраны приложения).
    var path: String? {
        switch self {
        case .offers: return "/"
        case .catalog: return "/catalogo"
        case .basket: return "/canasta"
        case .scan, .more: return nil
        }
    }

    /// Какой пункт подсвечен на странице сайта.
    static func forPath(_ path: String) -> AppTab {
        if path == "/" || path.isEmpty || path.hasPrefix("/ofertas") { return .offers }
        if path.hasPrefix("/catalogo") || path.hasPrefix("/buscar") || path.hasPrefix("/p/") { return .catalog }
        if path.hasPrefix("/canasta") { return .basket }
        return .more
    }
}

struct ScanRequest: Identifiable {
    let id = UUID()
    /// Сканер попросил сайт (CanastaApp.scan): ответ — сайту. Иначе — с пункта «Escanear», когда сайт не ответил.
    let fromSite: Bool
    /// CanastaApp.scan({price: true}) — вместе с кодом читаем цену ценника полки (T15).
    var withPrice = false
}

struct AlertItem: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    var settingsButton = false
}

@MainActor
final class AppModel: ObservableObject {
    @Published var tab: AppTab = .offers
    @Published var badge = 0
    @Published var lang = "es"
    /// На сайте открыта панель (<dialog>): нижняя панель приложения прячется, как меню сайта под панелью.
    @Published var dialogOpen = false
    @Published var keyboard = false
    /// Сайт спрятал панель приложения — онбординг на весь экран (CanastaApp.tabs(false), T18). Новая страница — панель снова.
    @Published var tabsHidden = false
    /// Заставка с Firu (T13, Splash.swift) на экране — с запуска до выхода по ready() сайта.
    @Published var splash = true
    /// Под splash.html — её кадр 0 картинкой (как LaunchScreen), пока splash.html не начала выход: без мигания на старте.
    @Published var splashBackdrop = true
    @Published var failed = false
    @Published var showMore = false
    @Published var scan: ScanRequest?
    @Published var alert: AlertItem?
    /// «Leer el precio de la góndola» на экране (T15, PriceReader.swift).
    @Published var priceRead: PriceRequest?
    /// Панель голоса «Te escucho…» (T19, Listen.swift).
    @Published var listening: ListenRequest?

    let web: WebController
    private var scanReply: ((String?, PriceParser.Price?, Bool) -> Void)?
    private var priceReply: ((PriceParser.Price?, Bool, String?) -> Void)?
    private var listenReply: ((String?, String?) -> Void)?
    private var listenID: UUID?

    /// Во время выхода заставки панель уже на месте — под синим, который сворачивается в шапку.
    var barVisible: Bool { !dialogOpen && !keyboard && !tabsHidden && !(splash && splashBackdrop) && !failed }

    init() {
        web = WebController()
        web.model = self
        web.splash.model = self
        let center = NotificationCenter.default
        center.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.keyboard = true }
        }
        center.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.keyboard = false }
        }
        Router.shared.open = { [weak self] path in self?.open(path) }
    }

    func t(_ key: L) -> String { Strings.get(key, lang) }

    func start() {
        #if DEBUG
        SelfCheck.prepare(web) // проверка в симуляторе (-ccCheck): ловушка ошибок JS — до загрузки сайта
        #endif
        web.start()
        if let path = Router.shared.pending {
            Router.shared.pending = nil
            open(path)
        }
        #if DEBUG
        // Снимки экранов в CI (tools/ci-screens.sh): -ccScreen more | scan
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-ccScreen"), i + 1 < args.count {
            let screen = args[i + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
                if screen == "more" { self?.showMore = true }
                if screen == "scan" { self?.scan = ScanRequest(fromSite: false) }
            }
        }
        SelfCheck.start(self) // проверка в симуляторе: tools/ci-check.sh, запуск с -ccCheck
        #endif
    }

    /// Нажали пункт нижней панели.
    func tap(_ tab: AppTab) {
        UISelectionFeedbackGenerator().selectionChanged()
        switch tab {
        case .more:
            showMore = true
        case .scan:
            // Сканер сайта сам зовёт CanastaApp.scan → системный сканер (VisionKit); ответ и товар — на сайте
            web.openSiteScanner { [weak self] handled in
                if !handled { self?.scan = ScanRequest(fromSite: false) }
            }
        default:
            if tab == self.tab, let path = tab.path, AppTab.forPath(web.currentPath) == tab, web.currentPath == path {
                web.scrollToTop()
            } else if let path = tab.path {
                self.tab = tab
                web.go(path)
            }
        }
    }

    /// Наша ссылка canastacerca.com (Universal Links, T16): путь и параметры ссылки — в сайт. Чужие адреса — мимо.
    func openLink(_ url: URL) {
        guard url.host?.lowercased() == Site.linkHost else { return }
        var path = url.path.isEmpty ? "/" : url.path
        if let q = url.query { path += "?\(q)" }
        open(path)
    }

    /// Раздел сайта из «Más», уведомления или ссылки.
    func open(_ path: String, then js: String? = nil) {
        showMore = false
        web.go(path, then: js)
    }

    // MARK: Сканер

    /// Сайт попросил сканер (CanastaApp.scan); withPrice — и цену ценника полки (T15).
    func scanForSite(withPrice: Bool = false, reply: @escaping (String?, PriceParser.Price?, Bool) -> Void) {
        scanReply = reply
        scan = ScanRequest(fromSite: true, withPrice: withPrice)
    }

    /// Сканер закрылся: код (и цена, если просили) или nil (отмена). unavailable — на телефоне нет системного сканера.
    func scanFinished(_ request: ScanRequest, code: String?, price: PriceParser.Price? = nil, unavailable: Bool = false) {
        scan = nil
        if request.fromSite {
            scanReply?(code, price, unavailable)
            scanReply = nil
        } else if let code {
            web.go("/p/\(code)")
        }
    }

    // MARK: Цена с ценника (T15)

    /// Сайт попросил прочитать цену (CanastaApp.readPrice): ответ — цена и «Corregir» или ошибка (unavailable — нет
    /// VisionKit, iPhone 8 и X; denied — камера запрещена). Новый вызов отменяет прежний.
    func readPriceForSite(gondola: Bool, reply: @escaping (PriceParser.Price?, Bool, String?) -> Void) {
        priceReply?(nil, false, nil)
        priceReply = nil
        guard Scanner.nativeAvailable else { return reply(nil, false, "unavailable") }
        Scanner.cameraAccess { [weak self] ok in
            guard let self else { return }
            guard ok, Scanner.readyNow else {
                reply(nil, false, ok ? "unavailable" : "denied")
                if !ok { self.showCameraDenied() }
                return
            }
            self.priceReply = reply
            self.priceRead = PriceRequest(gondola: gondola)
        }
    }

    /// Экран цены закрылся: цена (edited — «Corregir») или nil (отмена).
    // MARK: Голос (T19)

    /// Сайт попросил продиктовать (CanastaApp.listen): ответ — текст или ошибка (unavailable — распознавания этого языка
    /// нет или оно сейчас недоступно, denied — микрофон или распознавание запрещены, nomatch — не разобрали). Новый вызов
    /// отменяет прежний.
    func listenForSite(lang: String, reply: @escaping (String?, String?) -> Void) {
        listenReply?(nil, nil)
        listenReply = nil
        guard Voice.available(lang) else { return reply(nil, "unavailable") }
        let request = ListenRequest(lang: lang)
        listenReply = reply
        listenID = request.id
        listening = request
    }

    /// Панель закрылась: текст или nil (отмена). Ответ — только своей панели (прежнюю могли закрыть уже после новой).
    func listenFinished(_ id: UUID, text: String?, error: String?) {
        guard listenID == id else { return }
        listenID = nil
        listening = nil
        listenReply?(text, error)
        listenReply = nil
    }

    func priceFinished(_ price: PriceParser.Price?, edited: Bool) {
        priceRead = nil
        priceReply?(price, edited, nil)
        priceReply = nil
    }

    // MARK: Сообщения сайта о себе

    func siteChrome(dialog: Bool, badge: Int, lang: String) {
        if dialogOpen != dialog {
            withAnimation(.easeOut(duration: 0.18)) { dialogOpen = dialog }
        }
        if self.badge != badge { self.badge = badge }
        if ["es", "ru", "en"].contains(lang), self.lang != lang { self.lang = lang }
    }

    /// CanastaApp.tabs(show) (T18): false — спрятать нижнюю панель, true — вернуть.
    func siteTabs(_ show: Bool) {
        guard tabsHidden == show else { return }
        withAnimation(.easeOut(duration: 0.18)) { tabsHidden = !show }
    }

    func pathChanged(_ path: String) {
        let t = AppTab.forPath(path)
        if tab != t { tab = t }
    }

    func showCameraDenied() {
        alert = AlertItem(title: t(.cameraDeniedTitle), message: t(.cameraDeniedMessage), settingsButton: true)
    }
}

/// Куда открыть раздел из уведомления: экран может ещё не существовать — тогда запоминаем.
@MainActor
final class Router {
    static let shared = Router()
    var open: ((String) -> Void)?
    var pending: String?

    func route(_ path: String) {
        if let open { open(path) } else { pending = path }
    }
}
