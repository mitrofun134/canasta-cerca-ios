import SwiftUI
import UIKit

/// «Más»: разделы сайта, которых нет в нижней панели (рецепты, неделя, «Mi ahorro», способы оплаты, «Tus datos»), и
/// настройки самого приложения: напоминание раз в неделю, «Recomendar», политика, условия, связь, версия.
struct MoreView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var reminder = Reminder.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row("fork.knife", .recipes, "/recetas")
                    row("calendar", .week, "/descuentos")
                    row("chart.line.uptrend.xyaxis", .savings, "/ahorro")
                    row("creditcard", .payments, "/cuenta/pagos")
                    // «Tus datos y ayuda» — последняя карточка «Mi ahorro»: там «Borrar mis datos» (с телефона и на сервере)
                    row("person.text.rectangle", .yourData, "/ahorro", then: "var e=document.querySelector('[data-op-del]');if(e)e.scrollIntoView({block:'center',behavior:'smooth'})")
                } header: {
                    Text(model.t(.sectionSite))
                }

                Section {
                    Toggle(model.t(.reminderOn), isOn: Binding(
                        get: { reminder.enabled },
                        set: { reminder.setEnabled($0, model: model) }
                    ))
                    if reminder.enabled {
                        Picker(model.t(.reminderDay), selection: $reminder.weekday) {
                            ForEach(Reminder.days(model.lang)) { day in
                                Text(day.name).tag(day.id)
                            }
                        }
                        DatePicker(model.t(.reminderTime), selection: $reminder.time, displayedComponents: .hourAndMinute)
                    }
                } header: {
                    Text(model.t(.reminderHeader))
                } footer: {
                    Text(model.t(.reminderFooter))
                }
                .onChange(of: reminder.weekday) { _ in reminder.save(lang: model.lang) }
                .onChange(of: reminder.time) { _ in reminder.save(lang: model.lang) }

                Section {
                    Button {
                        shareApp()
                    } label: {
                        Label(model.t(.shareApp), systemImage: "square.and.arrow.up")
                    }
                    row("hand.raised", .privacy, "/privacidad")
                    row("doc.text", .terms, "/terminos")
                    row("envelope", .contact, "/contacto")
                } header: {
                    Text(model.t(.sectionApp))
                } footer: {
                    Text("\(model.t(.version)) \(Site.version) (\(Site.build))")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(model.t(.more))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(model.t(.done)) { dismiss() }.bold()
                }
            }
        }
        .tint(Theme.celeste)
        .onAppear { reminder.save(lang: model.lang) }
    }

    private func row(_ symbol: String, _ title: L, _ path: String, then: String? = nil) -> some View {
        Button {
            model.open(path, then: then)
        } label: {
            HStack {
                Label(model.t(title), systemImage: symbol)
                    .foregroundColor(Theme.ink)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Theme.muted.opacity(0.6))
            }
        }
    }

    private func shareApp() {
        let sheet = UIActivityViewController(activityItems: [model.t(.shareText), URL(string: "https://canastacerca.com")!], applicationActivities: nil)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard var top = scenes.compactMap({ $0.keyWindow?.rootViewController }).first else { return }
        while let next = top.presentedViewController { top = next }
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = top.view
            pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
        }
        top.present(sheet, animated: true)
    }
}
