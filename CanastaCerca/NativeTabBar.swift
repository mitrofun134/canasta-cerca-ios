import SwiftUI

/// Нижняя панель приложения — на месте меню сайта (.tabbar, `design/specs/MOVIL.md`): та же высота (4 + 52 + 6 pt над
/// отступом снизу), белый фон с линией сверху, подпись под значком, выбранный — синий; «Escanear» — синяя плашка.
/// Сайт под ней оставляет место под своё меню (66 px), поэтому его полосы (корзина, «Agregar») — над панелью.
struct NativeTabBar: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                Button {
                    model.tap(tab)
                } label: {
                    item(tab)
                }
                .buttonStyle(TabPressStyle())
                .accessibilityLabel(model.t(tab.title))
                .accessibilityAddTraits(model.tab == tab ? .isSelected : [])
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 6)
        .frame(height: 62)
        .background(
            Color.white
                .shadow(color: Color(hex: 0x10243D).opacity(0.06), radius: 8, x: 0, y: -4)
                .ignoresSafeArea(edges: .bottom)
        )
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.line).frame(height: 1)
        }
    }

    @ViewBuilder
    private func item(_ tab: AppTab) -> some View {
        let selected = model.tab == tab && tab != .scan
        VStack(spacing: 2) {
            if tab == .scan {
                Image(systemName: tab.symbol)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 30)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.celeste))
            } else {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: selected ? "\(tab.symbol).fill" : tab.symbol)
                        .font(.system(size: 21, weight: .semibold))
                        .frame(width: 30, height: 30)
                    if tab == .basket && model.badge > 0 {
                        Text("\(model.badge)")
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundColor(.white)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Capsule().fill(Theme.bad))
                            .offset(x: 10, y: -4)
                    }
                }
            }
            Text(model.t(tab.title))
                .font(.system(size: 12, weight: selected ? .heavy : .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundColor(selected ? Theme.celeste : Theme.muted)
        .frame(maxWidth: .infinity, minHeight: 52)
        .contentShape(Rectangle())
    }
}

/// Нажатие — лёгкое затемнение, как у системной панели.
private struct TabPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.55 : 1)
    }
}
