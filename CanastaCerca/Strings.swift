import Foundation

/// Тексты приложения. Язык — тот, что выбран на сайте (localStorage canasta-cerca-v1 → lang): es, ru или en.
enum L: String {
    case offers, catalog, scan, basket, more
    case recipes, week, savings, payments, yourData
    case reminderHeader, reminderOn, reminderDay, reminderTime, reminderFooter, reminderTitle, reminderBody
    case shareApp, shareText, privacy, terms, contact, version, done, sectionApp, sectionSite
    case errorTitle, errorHint, retry
    case scanTitle, scanHint, manual, manualTitle, manualPlaceholder, manualInvalid, search, cancel
    case cameraDeniedTitle, cameraDeniedMessage, openSettings
    case notifDeniedTitle, notifDeniedMessage
    case priceTitle, priceGondola, priceHint, priceCloser, priceAsk, priceYes, priceFix, priceSkip
    case listenTitle, listenHint, listenDone, listenAgain, listenNoMatch, listenNoMatchHint, micDeniedTitle, micDeniedMessage, close
}

enum Strings {
    static func get(_ key: L, _ lang: String) -> String {
        let table = lang == "ru" ? ru : lang == "en" ? en : es
        return table[key] ?? es[key] ?? key.rawValue
    }

    private static let es: [L: String] = [
        .offers: "Ofertas", .catalog: "Categorías", .scan: "Escanear", .basket: "Canasta", .more: "Más",
        .recipes: "Recetas", .week: "¿Qué día conviene?", .savings: "Mi ahorro", .payments: "Con qué pagás",
        .yourData: "Tus datos y ayuda",
        .reminderHeader: "Recordatorio",
        .reminderOn: "Avisame una vez por semana",
        .reminderDay: "Día", .reminderTime: "Hora",
        .reminderFooter: "Un aviso por semana en este teléfono para mirar qué día te conviene ir al súper. Lo apagás acá o en Ajustes del teléfono.",
        .reminderTitle: "Canasta Cerca",
        .reminderBody: "Mirá qué día de esta semana te conviene ir al súper con tus medios de pago.",
        .shareApp: "Recomendar Canasta Cerca",
        .shareText: "Canasta Cerca: dónde y qué día te sale menos tu lista del súper, con tu banco o billetera.",
        .privacy: "Privacidad", .terms: "Términos y condiciones", .contact: "Escribinos",
        .version: "Versión", .done: "Listo", .sectionApp: "La app", .sectionSite: "Canasta Cerca",
        .errorTitle: "No pudimos abrir Canasta Cerca",
        .errorHint: "Revisá la conexión a internet y probá de nuevo.",
        .retry: "Reintentar",
        .scanTitle: "Escaneá el código", .scanHint: "Apuntá la cámara al código de barras del producto",
        .manual: "Escribir el código", .manualTitle: "Código de barras",
        .manualPlaceholder: "Por ejemplo, 7790070318183", .manualInvalid: "El código tiene de 8 a 14 números.",
        .search: "Buscar", .cancel: "Cancelar",
        .cameraDeniedTitle: "Sin acceso a la cámara",
        .cameraDeniedMessage: "Para escanear, permití la cámara para Canasta Cerca en Ajustes. También podés escribir el código.",
        .openSettings: "Abrir Ajustes",
        .notifDeniedTitle: "Los avisos están apagados",
        .notifDeniedMessage: "Para el recordatorio, permití las notificaciones de Canasta Cerca en Ajustes.",
        .priceTitle: "Apuntá al precio", .priceGondola: "Ahora apuntá al precio de la góndola",
        .priceHint: "El precio grande del cartel de la góndola, dentro del marco",
        .priceCloser: "No lo leo bien — acercate un poco", .priceAsk: "¿%@?", .priceYes: "Sí", .priceFix: "Corregir",
        .priceSkip: "Seguir sin precio",
        .listenTitle: "Te escucho…", .listenHint: "Decí tu lista: leche, yerba, 2 kilos de papa",
        .listenDone: "Listo", .listenAgain: "Otra vez", .listenNoMatch: "No te escuché",
        .listenNoMatchHint: "Hablá cerca del teléfono y probá otra vez",
        .micDeniedTitle: "Hace falta el micrófono",
        .micDeniedMessage: "Para dictar tu lista, permití el micrófono y el reconocimiento de voz para Canasta Cerca en Ajustes.",
        .close: "Cerrar",
    ]

    private static let ru: [L: String] = [
        .offers: "Скидки", .catalog: "Категории", .scan: "Скан", .basket: "Корзина", .more: "Ещё",
        .recipes: "Рецепты", .week: "Какой день выгоднее", .savings: "Моя экономия", .payments: "Чем я плачу",
        .yourData: "Мои данные и помощь",
        .reminderHeader: "Напоминание",
        .reminderOn: "Напоминать раз в неделю",
        .reminderDay: "День", .reminderTime: "Время",
        .reminderFooter: "Одно уведомление в неделю на этом телефоне — посмотреть, в какой день выгоднее идти в магазин. Выключается здесь или в настройках телефона.",
        .reminderTitle: "Canasta Cerca",
        .reminderBody: "Посмотрите, в какой день на этой неделе выгоднее идти в магазин с вашими картами.",
        .shareApp: "Посоветовать Canasta Cerca",
        .shareText: "Canasta Cerca: где и в какой день список покупок выйдет дешевле с вашей картой.",
        .privacy: "Конфиденциальность", .terms: "Условия", .contact: "Написать нам",
        .version: "Версия", .done: "Готово", .sectionApp: "Приложение", .sectionSite: "Canasta Cerca",
        .errorTitle: "Не удалось открыть Canasta Cerca",
        .errorHint: "Проверьте интернет и попробуйте ещё раз.",
        .retry: "Повторить",
        .scanTitle: "Сканируйте код", .scanHint: "Наведите камеру на штрихкод товара",
        .manual: "Ввести код", .manualTitle: "Штрихкод",
        .manualPlaceholder: "Например, 7790070318183", .manualInvalid: "В коде от 8 до 14 цифр.",
        .search: "Найти", .cancel: "Отмена",
        .cameraDeniedTitle: "Нет доступа к камере",
        .cameraDeniedMessage: "Чтобы сканировать, разрешите камеру для Canasta Cerca в настройках. Код можно ввести вручную.",
        .openSettings: "Открыть настройки",
        .notifDeniedTitle: "Уведомления выключены",
        .notifDeniedMessage: "Для напоминания разрешите уведомления Canasta Cerca в настройках.",
        .priceTitle: "Наведите на цену", .priceGondola: "Теперь наведите на цену на полке",
        .priceHint: "Крупная цена на ценнике полки — в рамку",
        .priceCloser: "Не получается прочитать — поднесите ближе", .priceAsk: "%@?", .priceYes: "Да", .priceFix: "Исправить",
        .priceSkip: "Без цены",
        .listenTitle: "Слушаю…", .listenHint: "Скажите список: молоко, мате, 2 кг картошки",
        .listenDone: "Готово", .listenAgain: "Ещё раз", .listenNoMatch: "Не расслышал",
        .listenNoMatchHint: "Говорите ближе к телефону и попробуйте ещё раз",
        .micDeniedTitle: "Нужен микрофон",
        .micDeniedMessage: "Чтобы надиктовать список, разрешите Canasta Cerca микрофон и распознавание речи в настройках.",
        .close: "Закрыть",
    ]

    private static let en: [L: String] = [
        .offers: "Deals", .catalog: "Categories", .scan: "Scan", .basket: "Basket", .more: "More",
        .recipes: "Recipes", .week: "Which day is best", .savings: "My savings", .payments: "How I pay",
        .yourData: "Your data and help",
        .reminderHeader: "Reminder",
        .reminderOn: "Remind me once a week",
        .reminderDay: "Day", .reminderTime: "Time",
        .reminderFooter: "One notification a week on this phone to check which day is best to shop. Turn it off here or in the phone's Settings.",
        .reminderTitle: "Canasta Cerca",
        .reminderBody: "Check which day this week is best to shop with your cards and wallets.",
        .shareApp: "Recommend Canasta Cerca",
        .shareText: "Canasta Cerca: where and on which day your grocery list costs less with your bank or wallet.",
        .privacy: "Privacy", .terms: "Terms", .contact: "Contact us",
        .version: "Version", .done: "Done", .sectionApp: "The app", .sectionSite: "Canasta Cerca",
        .errorTitle: "We couldn't open Canasta Cerca",
        .errorHint: "Check your internet connection and try again.",
        .retry: "Try again",
        .scanTitle: "Scan the barcode", .scanHint: "Point the camera at the product's barcode",
        .manual: "Type the code", .manualTitle: "Barcode",
        .manualPlaceholder: "For example, 7790070318183", .manualInvalid: "The code has 8 to 14 digits.",
        .search: "Search", .cancel: "Cancel",
        .cameraDeniedTitle: "No camera access",
        .cameraDeniedMessage: "To scan, allow the camera for Canasta Cerca in Settings. You can also type the code.",
        .openSettings: "Open Settings",
        .notifDeniedTitle: "Notifications are off",
        .notifDeniedMessage: "For the reminder, allow notifications for Canasta Cerca in Settings.",
        .priceTitle: "Point at the price", .priceGondola: "Now point at the shelf price",
        .priceHint: "The big price on the shelf tag, inside the frame",
        .priceCloser: "Can't read it — move closer", .priceAsk: "%@?", .priceYes: "Yes", .priceFix: "Correct",
        .priceSkip: "Continue without price",
        .listenTitle: "Listening…", .listenHint: "Say your list: milk, yerba, 2 kilos of potatoes",
        .listenDone: "Done", .listenAgain: "Try again", .listenNoMatch: "I didn’t catch that",
        .listenNoMatchHint: "Speak close to the phone and try again",
        .micDeniedTitle: "Microphone needed",
        .micDeniedMessage: "To dictate your list, allow the microphone and speech recognition for Canasta Cerca in Settings.",
        .close: "Close",
    ]
}
