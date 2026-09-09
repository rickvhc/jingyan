import AppKit
import SwiftUI

enum JingyanSurfaceStyle {
    static var contentBackground: Color {
        Color(nsColor: .textBackgroundColor)
    }

    static var activeBackground: Color {
        Color.orange.opacity(0.16)
    }

    static var appKitContentBackground: NSColor {
        .textBackgroundColor
    }
}

extension View {
    @ViewBuilder
    func jingyanGlassSurface<S: Shape>(in shape: S) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(in: shape)
        } else {
            background(shape.fill(.ultraThinMaterial))
                .clipShape(shape)
        }
    }
}

struct JingyanWindowBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(
                colors: colorScheme == .dark
                    ? [
                        Color(red: 0.07, green: 0.08, blue: 0.10),
                        Color(red: 0.10, green: 0.08, blue: 0.06),
                    ]
                    : [
                        Color(red: 0.97, green: 0.98, blue: 0.99),
                        Color(red: 1.00, green: 0.97, blue: 0.92),
                    ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .opacity(colorScheme == .dark ? 0.74 : 0.82)
            RadialGradient(
                colors: [Color.orange.opacity(colorScheme == .dark ? 0.10 : 0.14), .clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 520
            )
        }
        .ignoresSafeArea()
    }
}
