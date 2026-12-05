import SwiftUI
import UIKit

enum ClozeColor {
    static let lightDefault = "005CC5"
    static let darkDefault = "7CB7FF"

    static func validated(_ hex: String, fallback: String) -> String {
        guard hex.count == 6, hex.allSatisfy({ $0.isHexDigit && $0.isASCII }) else {
            return fallback
        }
        return hex
    }

    static func color(_ hex: String) -> Color {
        let rgb = UInt32(hex, radix: 16) ?? 0
        return Color(.sRGB, red: Double((rgb >> 16) & 255) / 255,
                     green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255, opacity: 1)
    }

    static func hex(_ color: Color) -> String {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return lightDefault
        }
        func channel(_ value: CGFloat) -> Int { Int((min(1, max(0, value)) * 255).rounded()) }
        return String(format: "%02X%02X%02X", channel(red), channel(green), channel(blue))
    }
}

struct AppearanceSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("clozeColorLight") private var lightHex = ClozeColor.lightDefault
    @AppStorage("clozeColorDark") private var darkHex = ClozeColor.darkDefault
    @AppStorage("reviewGestures") private var reviewGestures = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Review gestures", isOn: $reviewGestures)
                } header: {
                    Text("Review")
                } footer: {
                    Text("Tap anywhere to reveal. After revealing: tap the outer left edge (20%) for Again, or the outer right edge (20%) for Good. Middle taps do nothing. Hard and Easy stay available as buttons.")
                }
                Section("Light mode") {
                    ColorPicker("Cloze text", selection: colorBinding($lightHex), supportsOpacity: false)
                    preview(color: ClozeColor.color(lightHex), dark: false)
                }
                Section("Dark mode") {
                    ColorPicker("Cloze text", selection: colorBinding($darkHex), supportsOpacity: false)
                    preview(color: ClozeColor.color(darkHex), dark: true)
                }
                Section {
                    Button("Reset cloze colors") {
                        lightHex = ClozeColor.lightDefault
                        darkHex = ClozeColor.darkDefault
                    }
                } footer: {
                    Text("Applies to cloze deletions on all cards, overriding the deck's cloze text color. Colors follow your iPhone's Light or Dark appearance.")
                }
            }
            .navigationTitle("Appearance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func colorBinding(_ value: Binding<String>) -> Binding<Color> {
        Binding(get: { ClozeColor.color(value.wrappedValue) },
                set: { value.wrappedValue = ClozeColor.hex($0) })
    }

    private func preview(color: Color, dark: Bool) -> some View {
        (Text("The capital of France is ").foregroundColor(dark ? .white : .black)
         + Text("Paris").foregroundColor(color).bold())
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(dark ? Color.black : Color.white, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityLabel("Preview: The capital of France is Paris")
    }
}
