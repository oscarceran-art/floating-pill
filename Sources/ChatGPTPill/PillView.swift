import AppKit
import SwiftUI

struct PillView: View {
    @ObservedObject var model: PillModel
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.metalSampleTime) private var sampleTime
    @State private var dragging = false

    private var mode: PillMode { model.mode }
    private var width: CGFloat { PillMetrics.width(mode) }
    private var headerShape: UnevenRoundedRectangle { PillMetrics.headerShape(mode) }
    private var avatarX: CGFloat {
        let shape = model.avatarAppearance.id
        return PillMetrics.avatarX(mode, Personality.allCases.first { $0.avatarID == shape })
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            header.zIndex(1)
            Group {
                switch mode {
                case .response: ResponseCard(model: model)
                case .controls: ControlsCard(model: model)
                case .usage: UsageCard(model: model)
                case .avatarStudio: AvatarStudio(model: model)
                case .chats: RecentChatsCard(model: model)
                case .systemPrompt: SystemPromptCard(model: model)
                case .settings: ConnectionSettingsCard(model: model)
                default: EmptyView()
                }
            }
            .id(mode)
            .transition(cardTransition)
            .padding(.top, PillMetrics.cardY)
            if mode.hasField, let error = model.sendError {
                sendErrorBanner(error)
                    .padding(.top, mode == .response ? PillMetrics.cardY + model.responseHeight + 5 : PillMetrics.cardY)
                    .zIndex(1)
            }
        }
        .foregroundStyle(Color.pillInk)
        .tint(.white)
        .environment(\.colorScheme, .dark)
        .contextMenu {
            Button("Reasoning & Personality") { model.toggleOverlay(.controls) }
            Button("Weekly Usage") { model.toggleOverlay(.usage) }
            Button("Avatar Studio") { model.toggleOverlay(.avatarStudio) }
            Button("System Prompt") { model.toggleOverlay(.systemPrompt) }
            Button("Settings") { model.toggleOverlay(.settings) }
            Button("Recent Chats") { model.toggleOverlay(.chats) }
            Button("New Chat") { model.newChat() }
            Divider()
            Button("Quit ChatGPT") { NSApp.terminate(nil) }
        }
        .offset(x: model.offset.x, y: model.offset.y)
        .frame(width: PillMetrics.canvasSize.width, height: PillMetrics.canvasSize.height, alignment: .topLeading)

    }

    private func sendErrorBanner(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle")
            .font(.inter(12))
            .lineLimit(2)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(width: PillMetrics.inputWidth, alignment: .leading)
            .background { GlassShell(shape: RoundedRectangle(cornerRadius: 11)) }
            .allowsHitTesting(false)
    }

    private var cardTransition: AnyTransition {
        if reduced { return .opacity }
        return .scale(scale: 0.94, anchor: UnitPoint(x: 0.15, y: 0))
            .combined(with: .offset(y: -8)).combined(with: .opacity)
    }

    private var header: some View {
        Color.clear
            .frame(width: width, height: PillMetrics.height)
            .background { GlassShell(shape: headerShape) }
            .overlay {
                if mode == .responding {
                    let capsule = Capsule()
                    LiquidMetal()
                        .overlay {
                            LinearGradient(stops: [
                                .init(color: .black.opacity(0.70), location: 0),
                                .init(color: .black.opacity(0.55), location: 0.69),
                                .init(color: .clear, location: 1)
                            ], startPoint: .leading, endPoint: .trailing)
                        }
                        .clipShape(capsule)
                        .overlay { TintedGlass(shape: capsule, tint: .black.opacity(0.40)) }
                        .padding(PillMetrics.inset)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .leading) { inputSurface }
            .overlay(alignment: .leading) { identity }
            .clipShape(headerShape)
    }

    // The wordmark and avatar keep their identity through changes in width.
    private var identity: some View {
        let textX = PillMetrics.titleX(mode)
        let suffix = Text("GPT").font(.inter(PillMetrics.fontSize, bold: true))
        let hitWidth = mode.hasField ? PillMetrics.fieldX : width
        return Color.clear
            .frame(width: hitWidth, height: PillMetrics.height)
            .overlay(alignment: .leading) {
                Text("Chat\(suffix)")
                    .font(.inter(PillMetrics.fontSize))
                    .fixedSize()
                    .offset(x: textX)
            }
            .overlay(alignment: .leading) {
                OpenBotAvatarView(avatars: [model.avatarAppearance], pointer: model.avatarPointer,
                                  active: mode.hasAvatar, state: model.avatarState)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .frame(width: PillMetrics.avatarViewport, height: PillMetrics.avatarViewport)
                    .opacity(mode.hasAvatar ? 1 : 0)
                    .scaleEffect(mode.hasAvatar || reduced ? 1 : 0.74)
                    .offset(x: avatarX - (PillMetrics.avatarViewport - PillMetrics.avatar) / 2)
            }
            .overlay(alignment: .leading) {
                if mode == .responding {
                    Text(verbatim: PillMetrics.status)
                        .font(.inter(PillMetrics.fontSize))
                        .foregroundStyle(Color(white: 0.74))
                        .shadow(color: .black.opacity(0.65), radius: 3)
                        .fixedSize()
                        .offset(x: textX + PillMetrics.titleWidth)
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
            .gesture(headerGesture)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(mode == .responding ? "ChatGPT is responding" : "ChatGPT")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.tapHeader(avatar: false, modifiers: []) }
            .accessibilityAction(named: "Weekly usage") { model.toggleOverlay(.usage) }
            .accessibilityAction(named: "Reasoning and personality") { model.toggleOverlay(.controls) }
            .accessibilityAction(named: "Avatar Studio") { model.toggleOverlay(.avatarStudio) }
        .accessibilityAction(named: "Recent Chats") { model.toggleOverlay(.chats) }
        .help("Click to type · Avatar for usage · Option-click for controls · Command-click for recent chats")
    }

    private var headerGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                let delta = value.translation
                if dragging || hypot(delta.width, delta.height) >= 3 {
                    dragging = true
                    model.drag?(false)
                }
            }
            .onEnded { value in
                if dragging {
                    model.drag?(true)
                    dragging = false
                } else {
                    let avatar = mode.hasAvatar && mode != .responding && value.startLocation.x >= avatarX - 3
                    model.tapHeader(avatar: avatar, modifiers: NSEvent.modifierFlags)
                }
            }
    }

    // A single inset changes from a field to the orb, without replacing its rim.
    private var inputSurface: some View {
        let diameter = PillMetrics.fieldHeight
        let fieldWidth = mode.hasField ? PillMetrics.fieldWidth : diameter
        let x = mode == .responding ? width - diameter - PillMetrics.inset : PillMetrics.fieldX
        let radius = diameter / 2
        let shape = UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: radius,
            bottomTrailingRadius: PillMetrics.lowerRadius(mode) - PillMetrics.inset, topTrailingRadius: radius, style: .circular)
        let prompt = mode == .response ? "Follow up…" : "Type here…"

        return Color.clear
            .background {
                if mode != .responding { Recess(shape: shape, tint: Color(white: 0.19).opacity(0.76)) }
            }
            .frame(width: fieldWidth, height: diameter)
            .overlay {
                if mode == .responding {
                    TintedGlass(shape: Circle(), tint: .clear)
                        .overlay { PingPongVideoView().padding(3) }
                        .frame(width: diameter, height: diameter)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .leading) {
                if mode.hasField {
                    PillComposer(model: model, prompt: prompt, autoFocus: sampleTime == nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16)
                        .frame(width: PillMetrics.fieldWidth, height: diameter)
                        .transition(.opacity)
                }
            }
            .clipShape(shape)
            .opacity(mode.hasField || mode == .responding ? 1 : 0)
            .allowsHitTesting(mode.hasField)
            .offset(x: x)
    }
}

struct ResponseCard: View {
    @ObservedObject var model: PillModel
    @Environment(\.accessibilityReduceMotion) private var reduced

    private let buttonShape = RoundedRectangle(cornerRadius: PillMetrics.nestedRadius(
        PillMetrics.responseBodyInset + PillMetrics.responseButtonInset), style: .circular)

    var body: some View {
        MetalCard(height: model.responseHeight) {
            VStack(spacing: PillMetrics.responseSpacing) {
                HStack {
                    Text("Response")
                    Spacer()
                    Button(model.name(for: model.personality)) { model.toggleOverlay(.controls) }
                        .lineLimit(1)
                        .buttonStyle(GlassPress())
                        .help("Change personality and reasoning")
                }
                .font(.inter(20))
                .padding(.horizontal, 10)
                .frame(height: PillMetrics.responseHeaderHeight)
                ScrollView {
                    MarkdownReplyView(text: model.formattedReply, width: PillMetrics.responseTextWidth)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, PillMetrics.responseTextInset)
                        .padding(.top, PillMetrics.responseTextVerticalInset)
                        .padding(.bottom, PillMetrics.responseTextBottomInset)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .mask {
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .white, location: 0.065),
                        .init(color: .white, location: 0.89),
                        .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                }
                .background {
                    let shape = RoundedRectangle(cornerRadius: PillMetrics.nestedRadius(PillMetrics.responseBodyInset), style: .circular)
                    TintedGlass(shape: shape, tint: .graphite.opacity(0.42), recessed: true)
                }
                .overlay(alignment: .bottomTrailing) {
                    Button { model.newChat() } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 18, weight: .regular))
                            .frame(width: PillMetrics.responseButtonSize, height: PillMetrics.responseButtonSize)
                            .background {
                                TintedGlass(shape: buttonShape, tint: .graphite.opacity(0.60))
                                    .shadow(color: .black.opacity(0.28), radius: 3, y: 2)
                            }
                            .contentShape(buttonShape)
                    }
                    .accessibilityLabel("New chat")
                    .help("New chat")
                    .buttonStyle(GlassPress())
                    .padding(PillMetrics.responseButtonInset)
                }
            }
            .padding(PillMetrics.responseBodyInset)
        }
        .animation(reduced ? nil : PillMotion.morph, value: model.responseHeight)
    }
}
