import SwiftUI

/// The setup companion: a soft gradient face that follows the wizard and reacts
/// to how protected the iPhone is. Drawn in SwiftUI so it stays crisp at any size
/// and can change expression.
struct MascotFace: View {
    enum Mood {
        case happy
        case calm
        case worried
    }

    var mood: Mood = .happy
    var size: CGFloat = 64

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathing = false

    /// The pale blue of the shield in the app icon, a touch deeper when the
    /// phone needs attention.
    private var faceGradient: LinearGradient {
        switch mood {
        case .happy:
            LinearGradient(
                colors: [Color(red: 0.72, green: 0.85, blue: 1.00), Color(red: 0.30, green: 0.55, blue: 0.98)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .calm:
            LinearGradient(
                colors: [Color(red: 0.66, green: 0.80, blue: 1.00), Color(red: 0.24, green: 0.48, blue: 0.94)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .worried:
            LinearGradient(
                colors: [Color(red: 0.60, green: 0.74, blue: 0.98), Color(red: 0.18, green: 0.40, blue: 0.86)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var mouthDepth: CGFloat {
        switch mood {
        case .happy: 1
        case .calm: 0.55
        case .worried: -0.45
        }
    }

    private let ink = Color(red: 0.05, green: 0.09, blue: 0.24)

    /// A continuous-corner shape instead of a hard circle: same size, but the
    /// curve runs out further, which reads as a slightly rounder face.
    private var faceShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: size * 0.5, style: .continuous)
    }

    var body: some View {
        ZStack {
            faceShape
                .fill(faceGradient)

            HStack(spacing: size * 0.17) {
                ArcShape(depth: 0.9)
                    .stroke(ink, style: StrokeStyle(lineWidth: size * 0.07, lineCap: .round))
                    .frame(width: size * 0.19, height: size * 0.08)
                ArcShape(depth: 0.9)
                    .stroke(ink, style: StrokeStyle(lineWidth: size * 0.07, lineCap: .round))
                    .frame(width: size * 0.19, height: size * 0.08)
            }
            .offset(y: -size * 0.09)

            ArcShape(depth: mouthDepth)
                .stroke(ink, style: StrokeStyle(lineWidth: size * 0.08, lineCap: .round))
                .frame(width: size * 0.42, height: size * 0.18)
                .offset(y: size * 0.13)
        }
        .frame(width: size, height: size)
        .scaleEffect(breathing ? 1.03 : 0.98)
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 2.4).repeatForever(autoreverses: true),
            value: breathing
        )
        .onAppear { breathing = true }
        .accessibilityHidden(true)
    }
}

/// A single arc that bulges downward, used for the closed eyes and the mouth.
/// A positive depth smiles, a negative one frowns.
private struct ArcShape: Shape {
    var depth: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.midX, y: rect.minY + rect.height * 2 * depth)
        )
        return path
    }
}

/// A light band that travels across whatever it sits on, used to show the step
/// the wizard is currently on.
struct ShimmerOverlay: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var travelling = false

    var body: some View {
        GeometryReader { proxy in
            LinearGradient(
                colors: [.clear, .white.opacity(0.55), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: proxy.size.width * 0.55)
            .offset(x: travelling ? proxy.size.width : -proxy.size.width * 0.55)
            .animation(
                reduceMotion ? nil : .linear(duration: 2.4).repeatForever(autoreverses: false),
                value: travelling
            )
        }
        .clipped()
        .allowsHitTesting(false)
        .onAppear { travelling = true }
    }
}
