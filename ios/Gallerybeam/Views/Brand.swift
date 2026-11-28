import SwiftUI

/// Gallerybeam's mark: a photo grid with one tile beaming out.
struct AppMark: View {
    var size: CGFloat = 44

    var body: some View {
        Image("BrandMark")
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// The two-tone wordmark: "Gallery" in the text colour, "beam" in brand violet.
struct Wordmark: View {
    var size: CGFloat = 17

    var body: some View {
        (Text("Gallery").foregroundColor(.primary) + Text("beam").foregroundColor(Color("BrandViolet")))
            .font(.system(size: size, weight: .bold))
            .tracking(-0.3)
            .accessibilityLabel("Gallerybeam")
    }
}

/// Mark and wordmark side by side, for navigation bars.
struct BrandTitle: View {
    var body: some View {
        HStack(spacing: 8) {
            AppMark(size: 24)
            Wordmark(size: 17)
        }
    }
}

/// A soft moving highlight over a placeholder shape, for skeleton loaders.
/// Still when the person has asked for reduced motion.
struct Shimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -1

    func body(content: Content) -> some View {
        content
            .overlay(
                GeometryReader { geo in
                    LinearGradient(colors: [.clear, Color.white.opacity(0.28), .clear],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: geo.size.width * 0.8)
                        .offset(x: phase * geo.size.width * 1.4)
                        .blendMode(.plusLighter)
                }
                .allowsHitTesting(false)
                .opacity(reduceMotion ? 0 : 1)
            )
            .clipped()
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: false)) { phase = 1 }
            }
    }
}

extension View {
    func shimmering() -> some View { modifier(Shimmer()) }
}

/// A grey shape standing in for content that's loading.
struct SkeletonBlock: View {
    var cornerRadius: CGFloat = 0

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color(.secondarySystemBackground))
            .shimmering()
            .accessibilityHidden(true)
    }
}
