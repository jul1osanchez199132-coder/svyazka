import SwiftUI
import SvyazkaCore

enum Theme {
    static let accentNames = ["Изумруд", "Океан", "Фиолет", "Коралл", "Янтарь", "Графит"]
    static let accents: [Color] = [rgb(15, 138, 108), rgb(36, 112, 196), rgb(120, 86, 200),
                                   rgb(214, 85, 78), rgb(188, 120, 20), rgb(90, 100, 112)]
    static let wallpaperNames = ["Чистый", "Мята", "Небо", "Песок", "Сумерки"]
    private static let lightWalls: [Color] = [rgb(255, 255, 255), rgb(225, 242, 232), rgb(224, 236, 250),
                                              rgb(246, 238, 220), rgb(236, 228, 244)]
    private static let darkWalls: [Color] = [rgb(14, 18, 20), rgb(14, 34, 28), rgb(15, 27, 44),
                                             rgb(36, 31, 22), rgb(30, 24, 42)]

    static func rgb(_ r: Int, _ g: Int, _ b: Int) -> Color {
        Color(red: Double(r) / 255.0, green: Double(g) / 255.0, blue: Double(b) / 255.0)
    }

    static func accent(_ settings: SvyazkaCore.Settings) -> Color {
        accents[min(max(settings.accent, 0), accents.count - 1)]
    }

    static func wallpaper(_ index: Int, dark: Bool) -> Color {
        let list = dark ? darkWalls : lightWalls
        return list[min(max(index, 0), list.count - 1)]
    }

    static func bubble(outgoing: Bool, dark: Bool) -> Color {
        if outgoing { return dark ? rgb(38, 82, 72) : rgb(204, 238, 222) }
        return dark ? rgb(40, 46, 52) : rgb(240, 242, 244)
    }
}

struct AvatarView: View {
    let id: String
    let name: String
    var size: CGFloat = 48
    var saved = false

    var body: some View {
        ZStack {
            Circle().fill(Theme.accents[Format.colorIndex(id, count: Theme.accents.count)])
            if saved {
                Image(systemName: "star.fill").foregroundStyle(Color.white)
            } else {
                Text(Format.initials(name))
                    .font(.system(size: size * 0.36, weight: .semibold))
                    .foregroundStyle(Color.white)
            }
        }
        .frame(width: size, height: size)
    }
}
