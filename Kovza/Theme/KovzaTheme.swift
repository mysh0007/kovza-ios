import SwiftUI

/// Kovza (كُوفزا) — هوية السينما الخاصة.
/// الألوان من حزمة الهوية المرفقة حرفيًا.
extension Color {
    init(hex: String) {
        let v = UInt64(hex.dropFirst(), radix: 16) ?? 0
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }
    static let kovzaObsidian = Color(hex: "#0B0C0F")
    static let kovzaPlaster  = Color(hex: "#16181F")
    static let kovzaAmber    = Color(hex: "#E5A95C")
    static let kovzaGold     = Color(hex: "#F2C98A")
    static let kovzaSilver   = Color(hex: "#E8E6E1")
    static let kovzaSlate    = Color(hex: "#8C8B88")
}

extension Font {
    /// خط ثمانية — خط التطبيق الوحيد.
    /// الاسم الداخلي للملف المضمّن Fonts/thmanyah.otf
    static func kovza(_ size: CGFloat) -> Font {
        .custom("thmanyahseriftext-Medium", size: size)
    }
    /// أرقام المشغّل فقط: متساوية العرض حتى لا يتحرك التوقيت.
    static func kovzaTime(_ size: CGFloat) -> Font {
        .system(size: size, weight: .medium, design: .monospaced)
    }
}

extension View {
    func kovzaFont(_ size: CGFloat) -> some View { font(.kovza(size)) }
    func kovzaScreen() -> some View {
        background(Color.kovzaObsidian.ignoresSafeArea())
            .foregroundStyle(Color.kovzaSilver)
    }
}
