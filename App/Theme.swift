// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Colours and shared pieces. Icons are green; amber is only for warnings and red for deleting.
enum Theme {
    static let panel = Color(red: 0.055, green: 0.067, blue: 0.075)
    static let card = Color(red: 0.098, green: 0.118, blue: 0.133)
    static let key = Color(red: 0.165, green: 0.192, blue: 0.216)
    static let soft = Color(red: 0.765, green: 0.8, blue: 0.827)
    static let dim = Color(red: 0.663, green: 0.706, blue: 0.737)
    static let go = Color(red: 0.239, green: 0.863, blue: 0.518)
    static let podCard = Color(red: 0.071, green: 0.2, blue: 0.122)
    static let podKey = Color(red: 0.129, green: 0.314, blue: 0.184)
    static let warn = Color(red: 1, green: 0.69, blue: 0.125)
    static let warnText = Color(red: 0.11, green: 0.075, blue: 0)
    static let love = Color(red: 1, green: 0.353, blue: 0.431)
}

struct RoundButton: View {
    let icon: String
    let name: String
    var size: CGFloat = 60
    var fill = Theme.panel
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Theme.go)
                .frame(width: size, height: size)
                .background(fill, in: Circle())
        }
        .accessibilityLabel(name)
    }
}

/// Text with a green icon. The colour is set on the icon itself, because lists can ignore the page's tint and use blue.
struct IconLabel: View {
    let title: String
    let icon: String

    init(_ title: String, _ icon: String) {
        self.title = title
        self.icon = icon
    }

    var body: some View {
        Label { Text(title) } icon: { Image(systemName: icon).foregroundStyle(Theme.go) }
    }
}

/// Title and close button shared by the sheets.
struct SheetHeader: View {
    let title: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 32, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            RoundButton(icon: "xmark", name: "Close", size: 48, fill: Theme.key) { dismiss() }
        }
    }
}

struct WideButtonStyle: ButtonStyle {
    var fill = Theme.go
    var text = Theme.panel

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(text)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(fill, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
