# Canasta Cerca — iOS

Приложение для iPhone (T2, `docs/specs/mobile.md` в веб-проекте): сайт Canasta Cerca в WKWebView и вокруг него —
нативное: нижняя панель, экран «Más» с настройками, системный сканер штрихкодов, напоминание раз в неделю, меню
«Compartir», экраны запуска и «не открылось». Так Apple не считает приложение «просто сайтом» (правило 4.2): у человека
есть то, чего нет в Safari. Всё остальное — сайт, и правки сайта приходят в приложение без новой сборки.

Репозиторий `canasta-cerca-ios` (папка `~/StudioProjects/canasta-cerca-ios`; Android — свой, `canasteCercaAndroid`):
`CanastaCerca.xcodeproj`, код —
`CanastaCerca/` (папка синхронизируется с проектом: новые файлы Xcode подхватывает сам), настройки — `Config/`.
Минимум — iOS 16 (G30), только iPhone, только портрет, светлая тема (сайт светлый).

## Что приложение добавляет к сайту

- **Нижняя панель** (`NativeTabBar.swift`) — вместо меню сайта на телефоне, той же высоты: Ofertas, Catálogo,
  Escanear, Canasta (со счётчиком корзины сайта), **Más**. Меню сайта (`.tabbar`) в приложении скрыто, его место
  (66 px) сайт оставляет как раньше — полосы корзины и «Agregar» над панелью. Повторное нажатие — наверх страницы.
  Пока на сайте открыта панель (`<dialog>`) или клавиатура — панель приложения спрятана, как меню сайта.
- **«Más»** (`MoreView.swift`, свой экран): Recetas, «¿Qué día conviene?», Mi ahorro, способы оплаты, «Tus datos y
  ayuda» (там «Borrar mis datos» сайта — с телефона и с сервера); **напоминание раз в неделю** (день и час —
  локальное уведомление, без сервера; нажатие открывает `/descuentos`); «Recomendar Canasta Cerca» (меню
  «Compartir»); политика, условия, «Escribinos»; версия.
- **Сканер** (`Scanner.swift`) — системный VisionKit на iPhone XS и новее: пункт «Escanear» открывает сканер сайта, а он
  через мост — системный (`CanastaApp.scan`), товар показывает сайт. На iPhone 8 и X (`info().scan = false`) — сканер
  сайта; без сайта на экране или без камеры — ввод кода руками.
- **Мост `window.CanastaApp`** (§3.2) — только на страницах нашего сайта: `info()` (`platform: 'ios'`, версия,
  `fontScale` для «Letra grande», `scan`), `share()` — системное меню, картинка «Compartir mi ahorro» уходит картинкой,
  `scan()`, `haptic()`, `openSettings()`. Пушей с сервера пока нет (`push: 'off'`, B88).
- **Ссылки:** чужие (WhatsApp, «Cómo llegar», сайты сетей) — в своих приложениях; камера — только нашему сайту.
- **Как в Safari:** свайп от края — «назад», «потянуть вниз — обновить», без превью ссылок по долгому нажатию,
  User-Agent системный + `CanastaCercaIOS/<версия>`.
- **Заставка с Firu** (с 1.0.1, T13, `design/specs/ARRANQUE.md`, `Splash.swift`): кадр 0 — `UILaunchScreen` (синий
  `LaunchBg`, `SplashIcon` 240 pt по центру экрана), дальше `splash.html` дизайнера в прозрачном WKWebView на весь экран.
  Уходит по `CanastaApp.ready(info)` сайта (солнце летит в логотип шапки), не раньше 0,9 с; старый сайт без `ready()` —
  когда загрузился; `ready()` нет 8 с после первого кадра — затухание; экран ошибки — сразу; из фона — без заставки;
  **«No pudimos abrir…»** с «Reintentar» — нет сети, сеть «висит» 30 с, 401 или 5xx.
- **Свежий сайт:** приложение свёрнуто больше 30 минут — при возврате страница обновляется (если не открыта панель).

## Сборка (на Mac)

1. **Xcode 26** из App Store (для App Store нужна сборка с iOS 26 SDK). Один раз открыть, согласиться с условиями.
2. **Ключ закрытого режима** — двойной клик `tools/secrets.command`: берёт `canasta.accessKey` из
   `~/.gradle/gradle.properties` (как у Android) и пишет `Config/Secrets.xcconfig` (не в git). Пока сайт закрыт
   ключом, он нужен: с ним тестеры и проверка Apple открывают приложение без ссылки. После публичного запуска — убрать.
3. Открыть `CanastaCerca.xcodeproj` → слева «CanastaCerca» → вкладка **Signing & Capabilities** → **Team** — ваша
   команда (Apple Developer). Bundle Identifier — `ar.canastacerca` (как у Android), подпись — автоматически.
4. Проверка на своём iPhone: подключить кабелем → выбрать его сверху → ▶ (Run). Первый раз на iPhone: Настройки →
   Конфиденциальность → Режим разработчика → включить.

## В TestFlight без Xcode (с GitHub, ГД 5.12)

Сборку для App Store делает и загружает GitHub: `.github/workflows/testflight.yml` (Xcode 26 на машине GitHub, подпись
— автоматически через ключ App Store Connect API). Один раз:

1. **developer.apple.com** → Certificates, Identifiers & Profiles → **Identifiers** → «+» → App IDs → App → Description
   «Canasta Cerca», Bundle ID **Explicit** `ar.canastacerca` → Continue → Register.
2. **App Store Connect** → Apps → «+» → **New App**: iOS, имя **Canasta Cerca**, язык Spanish (Mexico), Bundle ID
   `ar.canastacerca`, SKU `canastacerca-ios`, доступ — полный.
3. **App Store Connect** → Users and Access → **Integrations** → App Store Connect API → **Team Keys** → «+»: имя
   «GitHub», доступ **Admin** → Generate. Скачать `AuthKey_….p8` (скачивается **один раз**), записать **Key ID** и
   **Issuer ID** (над списком ключей).
4. **developer.apple.com/account** → Membership details → **Team ID** (10 знаков).
5. **GitHub** → этот репозиторий → Settings → Secrets and variables → Actions → New repository secret, пять штук:
   `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (открыть .p8 в TextEdit, скопировать весь текст), `APPLE_TEAM_ID`,
   `CANASTA_ACCESS_KEY` (ключ сайта — `grep canasta.accessKey ~/.gradle/gradle.properties`, значение после «=»).

Каждая сборка: GitHub → **Actions** → «iOS — TestFlight» → **Run workflow**. Через 10–30 минут после зелёного прогона
сборка — в App Store Connect → TestFlight. Номер сборки — номер запуска, поднимать руками не нужно. Ошибка подписи или
загрузки — отметкой на странице прогона.

**На iPhone:** App Store Connect → TestFlight → Internal Testing → «+» группа (например, «Equipo») → добавить себя (и
команду — их Apple ID должны быть в Users and Access) → в группе — сборку. На iPhone — приложение **TestFlight** из App
Store, вход тем же Apple ID → «Canasta Cerca» → **Instalar**. Внутренним тестерам проверка Apple не нужна.

## Выкладка в TestFlight и App Store (через Xcode на Mac)

1. **App Store Connect** → Apps → «+» → New App: iOS, имя **Canasta Cerca**, язык Spanish (Mexico), Bundle ID
   `ar.canastacerca`, SKU `canastacerca-ios`, доступ — полный.
2. **Xcode:** сверху вместо телефона — **Any iOS Device (arm64)** → Product → **Archive** → в Organizer —
   **Distribute App** → **App Store Connect** → Upload. Через 10–30 минут сборка появится в TestFlight.
   Каждая новая загрузка — номер сборки (Build, `CURRENT_PROJECT_VERSION`) на 1 больше: Xcode при Distribute
   предлагает поднять сам.
3. **TestFlight** → Internal Testing — добавить себя и команду (без проверки Apple). Внешние тестеры — после короткой
   проверки (Beta App Review).
4. **На проверку:** карточка — `docs/specs/fichas-tiendas.md` §2 (название, подзаголовок, описание, ключевые слова,
   категории, сайт поддержки, политика), скриншоты 6,9″ — `design/tiendas/app-store/`, **App Privacy** — как в Play
   (`docs/specs/opiniones-y-privacidad.md` §7), но **без Crashlytics** (в iOS-сборке Firebase нет): Usage Data (Product
   Interaction), Identifiers (Device ID — случайный id сайта), Financial Info (Other — выбранные способы оплаты), всё —
   «Not linked to you», «Not used for tracking». Возраст — 4+, цена — бесплатно, страны — Аргентина. Экспортное
   шифрование — уже в `Info.plist` (`ITSAppUsesNonExemptEncryption = NO`), вопрос не появится.
5. **App Review Information → Notes** (на английском, как читают проверяющие):

```
Canasta Cerca compares grocery prices across supermarket chains in Buenos Aires, Argentina. The user marks which bank, wallet or card they pay with, and the app shows where and on which day their whole shopping list costs less, including the store's own offers and the discount of the user's payment method.

No login and no account. The app never asks for card numbers or bank credentials, does not process payments and does not offer financial services. Prices come from the chains' public online stores; payment discounts come from the banks' and wallets' public terms.

Native features in this build:
- Native tab bar navigation (Ofertas, Catálogo, Escanear, Canasta, Más).
- Barcode scanner with VisionKit: tab "Escanear" (on devices without VisionKit, manual code entry).
- Weekly reminder with local notifications: "Más" > "Recordatorio" (the user picks the day and time; no server push).
- System share sheet for the shopping list, products, recipes and the savings image ("Compartir").
- "Más" screen: app settings, privacy policy, terms, contact, and data deletion ("Tus datos y ayuda" > "Borrar mis datos").
- Offline screen with retry, pull to refresh, swipe back.

How to test: allow location or type an address in Buenos Aires (for example "Av. Cabildo 2000, CABA"), add 3–4 products (search "leche", "yerba", "arroz"), open "Canasta" and tap "Calcular". All features are enabled; nothing is hidden behind a flag or a code.

Contact: canastacerca@gmail.com
```

## Проверка

- **CI** — `.github/workflows/ios.yml` на каждый пуш: сборка для симулятора без подписи (ошибки — отметкой на
  странице прогона, видно без входа в GitHub), потом сайт из `canasteCercaWeb` в демо-режиме и снимки в симуляторе:
  главная с нижней панелью, «Más», ввод кода (`tools/ci-screens.sh`, артефакт `ios-screens`). В отладочной сборке
  `-ccScreen more|scan` при запуске открывает «Más» или сканер — для снимков.
- **Safari на Mac** → Разработка → iPhone → страница: сайт в отладочной сборке виден в инспекторе (`isInspectable`).
- **На телефоне** (QA, `mobile.md` §6): Firu при запуске, потом сайт; панель внизу, счётчик корзины; «Escanear» —
  системный сканер, товар находится; «Más» — разделы, напоминание (системный запрос, уведомление в выбранный день),
  «Recomendar»; «Compartir canasta» и «Compartir mi ahorro» — меню телефона; в режиме полёта — Firu и «Reintentar»;
  ссылка WhatsApp открывает WhatsApp; свайп от края — назад.

## Чего пока нет

Пуши с сервера (FCM/APNs, B88), Universal Links (`apple-app-site-association` на сервере — B88, нужен Team ID),
«Actualizá la app» по `minVersion.ios` (нужен id приложения в App Store — появится после создания в App Store Connect).
