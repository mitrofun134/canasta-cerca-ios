import SwiftUI
import UserNotifications

/// Напоминание раз в неделю — локальное уведомление на телефоне, без сервера: в выбранный день и час «Mirá qué día te
/// conviene ir al súper», нажатие открывает «¿Qué día conviene?» (/descuentos). Не чаще раза в неделю (`CONCEPTS.md` К3:
/// не больше 2 сообщений в неделю), только с согласия — системный запрос, когда человек сам включил переключатель.
/// Пуши с сервера (B88, «Hoy es tu día») — позже, отдельной сборкой.
@MainActor
final class Reminder: ObservableObject {
    static let shared = Reminder()
    static let id = "cc-weekly"
    static let path = "/descuentos"

    private let defaults = UserDefaults.standard

    @Published var enabled: Bool
    /// 1 — воскресенье … 7 — суббота (Calendar). По умолчанию — среда: день скидок многих банков.
    @Published var weekday: Int
    @Published var time: Date

    private init() {
        enabled = defaults.bool(forKey: "reminder.on")
        let day = defaults.integer(forKey: "reminder.weekday")
        weekday = (1...7).contains(day) ? day : 4
        let minutes = defaults.object(forKey: "reminder.minutes") as? Int ?? 10 * 60
        time = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }

    var minutes: Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        return (c.hour ?? 10) * 60 + (c.minute ?? 0)
    }

    /// Включили переключатель: спрашиваем разрешение; не дали — выключаем обратно и подсказываем Ajustes.
    func setEnabled(_ on: Bool, model: AppModel) {
        guard on else {
            enabled = false
            save()
            return
        }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            Task { @MainActor in
                self.enabled = granted
                self.save()
                if !granted {
                    model.alert = AlertItem(title: model.t(.notifDeniedTitle), message: model.t(.notifDeniedMessage), settingsButton: true)
                }
            }
        }
    }

    func save(lang: String? = nil) {
        defaults.set(enabled, forKey: "reminder.on")
        defaults.set(weekday, forKey: "reminder.weekday")
        defaults.set(minutes, forKey: "reminder.minutes")
        if let lang { defaults.set(lang, forKey: "reminder.lang") }
        schedule()
    }

    private func schedule() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.id])
        guard enabled else { return }
        let lang = defaults.string(forKey: "reminder.lang") ?? "es"
        let content = UNMutableNotificationContent()
        content.title = Strings.get(.reminderTitle, lang)
        content.body = Strings.get(.reminderBody, lang)
        content.sound = .default
        content.userInfo = ["path": Self.path]
        var when = DateComponents()
        when.weekday = weekday
        when.hour = minutes / 60
        when.minute = minutes % 60
        let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: true)
        center.add(UNNotificationRequest(identifier: Self.id, content: content, trigger: trigger))
    }

    struct Day: Identifiable {
        let id: Int
        let name: String
    }

    /// Названия дней на языке сайта, с понедельника.
    static func days(_ lang: String) -> [Day] {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: lang == "ru" ? "ru_RU" : lang == "en" ? "en_US" : "es_AR")
        let names = cal.weekdaySymbols
        return [2, 3, 4, 5, 6, 7, 1].map { Day(id: $0, name: names[$0 - 1].capitalized(with: cal.locale)) }
    }
}
