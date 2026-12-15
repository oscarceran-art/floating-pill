import SwiftUI

extension Color {
    static let pillInk = Color(white: 0.88)
    static let graphite = Color(white: 54.0 / 255)
    static let pillRim = LinearGradient(stops: [
        .init(color: .white.opacity(0.54), location: 0),
        .init(color: .white.opacity(0.12), location: 0.36),
        .init(color: .black.opacity(0.16), location: 0.62),
        .init(color: .white.opacity(0.32), location: 1)
    ], startPoint: .topLeading, endPoint: .bottomTrailing)
}

struct TintedGlass<S: InsettableShape>: View {
    let shape: S
    let tint: Color
    var recessed = false
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.metalSampleTime) private var sampleTime

    var body: some View {
        surface
            .overlay {
                if recessed {
                    shape.strokeBorder(.black.opacity(0.55), lineWidth: 5)
                        .blur(radius: 4)
                        .offset(x: 2, y: 3)
                        .clipShape(shape)
                }
            }
            .overlay { shape.strokeBorder(Color.pillRim, lineWidth: 0.65) }
            .allowsHitTesting(false)
    }

    @ViewBuilder private var surface: some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *), !opaque, sampleTime == nil {
            Color.clear.glassEffect(.clear.tint(tint), in: shape)
        } else {
            fallback
        }
        #else
        fallback
        #endif
    }

    private var fallback: some View {
        shape.fill(opaque ? .black : tint)
    }
}

extension Font {
    static func inter(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "Inter-Bold" : "Inter-Regular", fixedSize: size)
    }
}

/// The outer shell is transparent to the desktop. Interior panes use a separate
/// dark tint so the reflection stays visible without washing out their labels.
struct GlassShell<S: InsettableShape>: View {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.metalSampleTime) private var sampleTime

    var body: some View {
        ZStack {
            if opaque || sampleTime != nil {
                shape.fill(Color(red: 0.074, green: 0.107, blue: 0.155).opacity(opaque ? 1 : 0.90))
            } else {
                #if compiler(>=6.2)
                if #available(macOS 26, *) {
                    Color.clear.glassEffect(.clear.tint(.black.opacity(0.74)), in: shape)
                } else {
                    material
                }
                #else
                material
                #endif
            }
            shape.fill(LinearGradient(
                colors: [.white.opacity(0.045), .clear, Color.blue.opacity(0.036)],
                startPoint: .top, endPoint: .bottom
            ))
            shape.strokeBorder(Color.pillRim, lineWidth: 0.75).opacity(0.65)
        }
        .allowsHitTesting(false)
    }

    private var material: some View {
        ZStack {
            shape.fill(.ultraThinMaterial)
            shape.fill(.black.opacity(0.70))
        }
    }
}

struct Recess<S: InsettableShape>: View {
    let shape: S
    var tint = Color(white: 0.205).opacity(0.76)
    var lineWidth: CGFloat = 0.75

    var body: some View {
        shape.fill(tint.shadow(.inner(color: .black.opacity(0.38), radius: 4, x: 2, y: 3)))
            .overlay { shape.strokeBorder(Color.pillRim, lineWidth: lineWidth) }
            .allowsHitTesting(false)
    }
}

struct MetalCard<Content: View>: View {
    var isUsage = false
    var height = PillMetrics.cardSize.height
    @ViewBuilder let content: () -> Content

    var body: some View {
        let outside = PillMetrics.outerShape
        let inset = isUsage ? PillMetrics.usageBezelInset : PillMetrics.responseBezelInset
        let inside = RoundedRectangle(cornerRadius: PillMetrics.nestedRadius(inset), style: .circular)
        ZStack {
            GlassShell(shape: outside)
            LiquidMetal()
                .overlay {
                    LinearGradient(stops: [
                        .init(color: Color(red: 0.05, green: 0.09, blue: 0.14).opacity(0.93), location: 0),
                        .init(color: Color(white: 0.09).opacity(0.78), location: 0.28),
                        .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                }
                .clipShape(inside)
                .overlay { inside.strokeBorder(Color.pillRim, lineWidth: 0.75) }
                .padding(inset)
                .allowsHitTesting(false)
            content()
        }
        .frame(width: PillMetrics.cardSize.width, height: height)
        .clipShape(outside)
    }
}

struct GlassPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduced ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.68 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
