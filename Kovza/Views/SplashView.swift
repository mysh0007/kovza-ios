import SwiftUI

/// شاشة بداية كوفزا — من ملف الهوية المرفق، بخط ثمانية.
struct SplashView: View {
    var onFinished: () -> Void
    @State private var wingsOffset: CGFloat = 28
    @State private var wingsOpacity: Double = 0
    @State private var glowOpacity: Double = 0
    @State private var textOpacity: Double = 0
    @State private var textOffset: CGFloat = 14

    var body: some View {
        ZStack {
            Color.kovzaObsidian.ignoresSafeArea()
            RadialGradient(colors: [Color.kovzaAmber.opacity(0.28 * glowOpacity), .clear],
                           center: .center, startRadius: 10, endRadius: 210)
                .offset(y: -36)
                .allowsHitTesting(false)
            VStack(spacing: 28) {
                KovzaEmblem()
                    .frame(width: 140, height: 152)
                    .offset(x: wingsOffset * 0.4)
                    .opacity(max(wingsOpacity, 0.001))
                VStack(spacing: 8) {
                    Text("KOVZA")
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .tracking(7.5)
                        .foregroundStyle(Color.kovzaSilver)
                    Text("كُوفزا").kovzaFont(30).foregroundStyle(Color.kovzaAmber)
                }
                .opacity(textOpacity)
                .offset(y: textOffset)
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.65).delay(0.18)) {
                wingsOffset = 0; wingsOpacity = 1
            }
            withAnimation(.easeInOut(duration: 0.9).delay(0.15)) { glowOpacity = 1 }
            withAnimation(.easeOut(duration: 0.55).delay(0.45)) {
                textOpacity = 1; textOffset = 0
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.85) { onFinished() }
        }
    }
}
