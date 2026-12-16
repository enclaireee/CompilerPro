import SwiftUI

/// Liquid Glass surface primitives for Proof.
/// Uses native macOS 26+ `.glassEffect(...)` and `GlassEffectContainer` when available,
/// with an optically tuned translucent material + specular rim fallback on macOS 15.
enum LiquidGlass {
    static let pillRadius: CGFloat = 999
    static let panelRadius: CGFloat = 16
    static let cardRadius: CGFloat = 12
    static let controlRadius: CGFloat = 9
}

/// Groups sibling glass elements so native macOS 26+ Liquid Glass can merge/morph them smoothly.
struct GlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 10, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

/// Applies a Liquid Glass capsule or rounded-rectangle surface with optical rim and soft depth.
struct GlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    let shadowRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(resolvedGlass, in: shape)
        } else {
            content
                .background(
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        if let tint {
                            shape.fill(tint.opacity(colorScheme == .dark ? 0.16 : 0.10))
                        }
                    }
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.24 : 0.65),
                                Color.white.opacity(colorScheme == .dark ? 0.06 : 0.18)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
                )
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.10),
                    radius: shadowRadius,
                    y: max(2, shadowRadius * 0.35)
                )
        }
    }

    @available(macOS 26.0, *)
    private var resolvedGlass: Glass {
        var g: Glass = .regular
        if let tint {
            g = g.tint(tint)
        }
        if interactive {
            g = g.interactive()
        }
        return g
    }
}

extension View {
    func liquidGlass<S: InsettableShape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = false,
        shadowRadius: CGFloat = 12
    ) -> some View {
        modifier(GlassSurfaceModifier(shape: shape, tint: tint, interactive: interactive, shadowRadius: shadowRadius))
    }

    func liquidGlassCapsule(
        tint: Color? = nil,
        interactive: Bool = false,
        shadowRadius: CGFloat = 10
    ) -> some View {
        liquidGlass(in: Capsule(), tint: tint, interactive: interactive, shadowRadius: shadowRadius)
    }

    func liquidGlassPanel(
        cornerRadius: CGFloat = LiquidGlass.panelRadius,
        tint: Color? = nil,
        interactive: Bool = false,
        shadowRadius: CGFloat = 16
    ) -> some View {
        liquidGlass(
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            tint: tint,
            interactive: interactive,
            shadowRadius: shadowRadius
        )
    }

    @ViewBuilder
    func glassProminentButtonStyle() -> some View {
        if #available(macOS 26.0, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self.buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    func glassButtonStyle() -> some View {
        if #available(macOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.bordered)
        }
    }
}

/// Tactile interactive icon/label button designed to sit cleanly inside a Liquid Glass pill.
struct GlassIconButton: View {
    let systemImage: String
    let help: String
    var isActive: Bool = false
    var tint: Color = .accentColor
    var disabled: Bool = false
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isActive ? tint : (disabled ? Color.secondary.opacity(0.45) : Color.primary))
                .frame(width: 24, height: 22)
                .background(
                    Capsule()
                        .fill(
                            isActive
                                ? tint.opacity(0.16)
                                : (isHovering && !disabled ? Color.primary.opacity(0.08) : Color.clear)
                        )
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.14), value: isHovering)
        .help(help)
        .accessibilityLabel(help)
    }
}
