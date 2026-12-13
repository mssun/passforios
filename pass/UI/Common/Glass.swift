import SwiftUI

extension View {
    // Glass needs the iOS 26 SDK (Xcode 26), so older compilers only get the material fallback.
    @ViewBuilder
    func glassBackground(in shape: some Shape, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
        #else
        background(.regularMaterial, in: shape)
        #endif
    }

    func glassCapsule(interactive: Bool = false) -> some View {
        glassBackground(in: Capsule(), interactive: interactive)
    }

    func glassCircle(interactive: Bool = false) -> some View {
        glassBackground(in: Circle(), interactive: interactive)
    }

    func glassCard(cornerRadius: CGFloat = 20, interactive: Bool = false) -> some View {
        glassBackground(in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), interactive: interactive)
    }
}

// Sibling glass shapes need one container, otherwise each samples the others and a flat layer shows through.
struct GlassGrouping: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: 12) { content }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

extension View {
    // Each button is its own system glass shape, so no shared container that could merge neighbours.
    @ViewBuilder
    func glassActionButtonStyle() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            buttonStyle(.glass).buttonBorderShape(.roundedRectangle(radius: 18))
        } else {
            buttonStyle(.plain).glassCard(cornerRadius: 18, interactive: true)
        }
        #else
        buttonStyle(.plain).glassCard(cornerRadius: 18, interactive: true)
        #endif
    }
}

struct GlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassCapsule(interactive: true)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension ButtonStyle where Self == GlassButtonStyle {
    static var glassCapsule: GlassButtonStyle { GlassButtonStyle() }
}

#Preview("Glass") {
    VStack(spacing: 24) {
        Button("Sync now") {}
            .buttonStyle(.glassCapsule)
        Image(systemName: "plus")
            .font(.title2)
            .frame(width: 48, height: 48)
            .glassCircle()
    }
    .padding(40)
    .background(LinearGradient(colors: [.blue, .purple], startPoint: .top, endPoint: .bottom))
}
