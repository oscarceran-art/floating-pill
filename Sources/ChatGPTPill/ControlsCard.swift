import SwiftUI

struct ControlsCard: View {
    @ObservedObject var model: PillModel
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var dragIndex: CGFloat?
    @State private var thumbIndex: CGFloat
    @State private var label: Reasoning
    @State private var labelVisible = true
    @State private var fadingLabel = false
    @State private var movement = 0

    init(model: PillModel) {
        self.model = model
        _thumbIndex = State(initialValue: CGFloat(model.reasoning.index))
        _label = State(initialValue: model.reasoning)
    }

    private let inset = PillMetrics.trackInset
    private let thumbInset = PillMetrics.thumbInset
    private let trackRadius = PillMetrics.nestedRadius(PillMetrics.trackInset)
    private var trackHeight: CGFloat { PillMetrics.railHeight - inset * 2 }
    private var trackWidth: CGFloat { PillMetrics.railWidth - inset * 2 }
    private var step: CGFloat { trackHeight / 4 }
    private var thumbTop: CGFloat { thumbIndex * step + thumbInset }
    private var snap: Animation { reduced ? PillMotion.fade : PillMotion.selection }

    var body: some View {
        VStack(spacing: PillMetrics.railGap) {
            HStack(spacing: PillMetrics.railGap) {
                rail { reasoning }
                rail { personalities }
            }
            menuButton("Avatar Studio", icon: "person.crop.circle", mode: .avatarStudio)
            menuButton("System Prompt", icon: "text.alignleft", mode: .systemPrompt)
            menuButton("Settings", icon: "gearshape", mode: .settings)
        }
        .fixedSize()
    }

    private func menuButton(_ title: String, icon: String, mode: PillMode) -> some View {
        Button { model.toggleOverlay(mode) } label: {
            Label(title, systemImage: icon)
                .font(.inter(13, bold: true))
                .frame(width: PillMetrics.collapsedWidth, height: PillMetrics.studioButtonHeight)
                .background { GlassShell(shape: Capsule()) }
                .contentShape(Capsule())
        }
        .buttonStyle(GlassPress())
    }

    private func rail<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let track = RoundedRectangle(cornerRadius: trackRadius, style: .circular)
        return ZStack {
            GlassShell(shape: PillMetrics.outerShape)
            ZStack {
                Recess(shape: track, tint: Color(white: 0.36).opacity(0.76))
                content()
                track.strokeBorder(Color.pillRim, lineWidth: 0.65).allowsHitTesting(false)
            }
            .frame(width: trackWidth, height: trackHeight)
            .clipShape(track)
        }
        .frame(width: PillMetrics.railWidth, height: PillMetrics.railHeight)
    }

    private var thumb: some View {
        let shape = RoundedRectangle(cornerRadius: trackRadius - thumbInset, style: .circular)
        return shape.fill(.white.opacity(0.12))
            .background { shape.fill(Color(white: 0.24).opacity(0.6)) }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.44), .white.opacity(0.12),
                                                            .white.opacity(0.32)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing),
                                   lineWidth: 2.5)
            }
            .shadow(color: .black.opacity(0.4), radius: 5, y: 5)
            .frame(width: trackWidth - 2 * thumbInset, height: step - 2 * thumbInset)
    }

    private var reasoning: some View {
        ZStack(alignment: .top) {
            LiquidMetal()
                .overlay {
                    TintedGlass(shape: RoundedRectangle(cornerRadius: trackRadius, style: .circular),
                                tint: Color(white: 116.0 / 255).opacity(0.10))
                        .frame(height: trackHeight - thumbTop)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .mask(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: trackRadius, style: .circular)
                        .frame(height: trackHeight - thumbTop)
                }
            VStack(spacing: 0) {
                Image(systemName: "plus").frame(height: step).opacity(thumbIndex < 0.5 ? 0 : 1)
                Spacer(minLength: 0)
                Image(systemName: "minus").frame(height: step).opacity(thumbIndex > 2.5 ? 0 : 1)
            }
            .font(.system(size: 22, weight: .semibold))
            .shadow(color: .black.opacity(0.45), radius: 3)
            .allowsHitTesting(false)
            thumb.overlay {
                Text(label.rawValue)
                    .font(.inter(11, bold: true))
                    .opacity(labelVisible ? 1 : 0)
            }
            .offset(y: thumbTop)
        }
        .frame(width: trackWidth, height: trackHeight)
        .contentShape(Rectangle())
        .gesture(slide)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Reasoning")
        .accessibilityValue(model.reasoning.rawValue)
        .accessibilityAdjustableAction { direction in
            model.choose(Reasoning.at(model.reasoning.index + (direction == .increment ? -1 : 1)))
        }
        .help("Use + or −, drag the slider, or use the arrow keys")
        .onChange(of: model.reasoning) { _, _ in moveReasoningThumb() }
    }

    private func moveReasoningThumb() {
        guard !fadingLabel else { return }
        movement += 1
        if labelVisible {
            fadingLabel = true
            withAnimation(.easeOut(duration: 0.09), completionCriteria: .removed) {
                labelVisible = false
            } completion: {
                fadingLabel = false
                moveReasoningThumb()
            }
        } else if let dragIndex {
            thumbIndex = dragIndex
        } else {
            let target = model.reasoning
            let request = movement
            withAnimation(reduced ? nil : snap, completionCriteria: .removed) {
                thumbIndex = CGFloat(target.index)
            } completion: {
                guard movement == request, dragIndex == nil, model.reasoning == target else { return }
                label = target
                withAnimation(.easeIn(duration: 0.14)) { labelVisible = true }
            }
        }
    }

    private var slide: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard abs(value.translation.height) > 2 else { return }
                let initial = CGFloat(model.reasoning.index)
                let start = value.startLocation.y / step - 0.5
                let origin = abs(start - initial) <= 0.5 ? initial : start
                dragIndex = min(3, max(0, origin + value.translation.height / step))
                moveReasoningThumb()
            }
            .onEnded { value in
                let target: Int
                if let dragIndex {
                    target = Int(dragIndex.rounded())
                } else {
                    switch Int(value.startLocation.y / step) {
                    case 0: target = model.reasoning.index - 1
                    case 3: target = model.reasoning.index + 1
                    default: target = Int(value.startLocation.y / step)
                    }
                }
                let wasDragging = dragIndex != nil
                dragIndex = nil
                let next = Reasoning.at(target)
                if next != model.reasoning { model.choose(next) }
                else if wasDragging { moveReasoningThumb() }
            }
    }

    private var personalities: some View {
        let options = Personality.allCases
        let selected = options.firstIndex(of: model.personality) ?? 0
        return ZStack(alignment: .top) {
            thumb.offset(y: CGFloat(selected) * step + thumbInset)
                .animation(snap, value: selected)
            OpenBotAvatarView(avatars: options.map { model.avatar(for: $0).appearance }, pointer: model.avatarPointer)
                .frame(width: trackWidth, height: trackHeight)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                ForEach(options, id: \.self) { option in
                    let name = "\(model.name(for: option)) · \(option.rawValue)"
                    Button { model.choose(option) } label: {
                        Color.clear.frame(width: trackWidth, height: step)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(GlassPress())
                    .accessibilityLabel(name)
                    .accessibilityAddTraits(option == model.personality ? .isSelected : [])
                    .help(name)
                }
            }
        }
    }
}
