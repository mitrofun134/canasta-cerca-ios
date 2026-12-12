import SwiftUI
import WebKit

/// Экран приложения: сайт на весь экран (под строкой состояния — цвет шапки сайта), снизу — панель приложения,
/// поверх — заставка с Firu при запуске (Splash.swift) и экран «не открылось». «Más» — лист, сканер — на весь экран.
struct ContentView: View {
    @StateObject private var model = AppModel()

    var body: some View {
        ZStack(alignment: .bottom) {
            Theme.celeste.ignoresSafeArea() // строка состояния — в цвет шапки сайта (.appbar)

            SiteWebView(webView: model.web.webView)
                .ignoresSafeArea(.container, edges: .bottom)

            if model.barVisible {
                NativeTabBar(model: model)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if model.failed {
                ErrorScreen(model: model)
                    .transition(.opacity)
            }

            if model.splash {
                SplashLayer(model: model)
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea(.keyboard)
        .animation(.easeOut(duration: 0.2), value: model.barVisible)
        .sheet(isPresented: $model.showMore) {
            MoreView(model: model)
        }
        .fullScreenCover(item: $model.scan) { request in
            ScannerScreen(model: model, request: request)
        }
        // Экран цены — на своём слое: два fullScreenCover на одном виде SwiftUI показывает ненадёжно
        .background(
            Color.clear.fullScreenCover(item: $model.priceRead) { request in
                PriceReaderScreen(model: model, request: request)
            }
        )
        // Голос (T19): панель снизу — на своём слое, как камера цены
        .background(
            Color.clear.sheet(item: $model.listening) { request in
                ListenScreen(model: model, request: request)
            }
        )
        .alert(item: $model.alert) { item in
            if item.settingsButton {
                return Alert(
                    title: Text(item.title),
                    message: Text(item.message),
                    primaryButton: .default(Text(model.t(.openSettings))) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    },
                    secondaryButton: .cancel(Text("OK"))
                )
            }
            return Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text("OK")))
        }
        .onAppear { model.start() }
        .onOpenURL { url in
            // Наша ссылка canastacerca.com — Universal Links (Config/CanastaCerca.entitlements, сервер — B356, T16)
            guard url.host?.lowercased() == Site.linkHost else { return }
            var path = url.path.isEmpty ? "/" : url.path
            if let q = url.query { path += "?\(q)" }
            model.open(path)
        }
    }
}

/// WKWebView сайта — один на всё приложение (WebController), здесь только показываем его.
struct SiteWebView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }

    func updateUIView(_ view: WKWebView, context: Context) {}
}

/// Сайт не открылся: нет сети, сеть «висит» 30 с, сервер не отвечает или ключ закрытого режима не тот.
struct ErrorScreen: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 10) {
                Image("LaunchFiru")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 140, height: 140)
                    .accessibilityHidden(true)
                Text(model.t(.errorTitle))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(Theme.ink)
                    .multilineTextAlignment(.center)
                Text(model.t(.errorHint))
                    .font(.system(size: 16))
                    .foregroundColor(Theme.muted)
                    .multilineTextAlignment(.center)
                Button {
                    model.web.retry()
                } label: {
                    Text(model.t(.retry))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 32)
                        .frame(minHeight: 48)
                        .background(Capsule().fill(Theme.celeste))
                }
                .padding(.top, 10)
            }
            .padding(24)
        }
    }
}
