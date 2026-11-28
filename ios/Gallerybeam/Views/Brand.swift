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
