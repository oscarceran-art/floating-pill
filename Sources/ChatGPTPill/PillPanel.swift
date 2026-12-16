import AppKit
import Combine
import SwiftUI

enum PillMode: CaseIterable {
    case collapsed, input, responding, response, controls, usage, avatarStudio, chats, systemPrompt, settings

    var hasField: Bool { self == .input || self == .response }
    var hasAvatar: Bool { self != .controls }
    var isOverlay: Bool { self == .controls || self == .usage || self == .avatarStudio || self == .chats || self == .systemPrompt || self == .settings }
}

enum Reasoning: String, CaseIterable {
    case max = "Max", medium = "Medium", low = "Low", none = "None"

    var index: Int { Self.allCases.firstIndex(of: self)! }
    static func at(_ index: Int) -> Self {
        allCases[min(maxIndex, Swift.max(0, index))]
    }
    private static var maxIndex: Int { allCases.count - 1 }
}

enum Personality: String, CaseIterable, Codable {
    case direct = "Direct", friendly = "Friendly", creative = "Creative", relaxed = "Relaxed"

    var defaultPrompt: String {
        switch self {
        case .direct: return "Answer directly and concisely. Lead with the answer and add essential details."
        case .friendly: return "Be warm and clear. Give practical, concrete steps when they help."
        case .creative: return "Think creatively. Offer distinctive ideas and make them concrete."
        case .relaxed: return "Use a calm, casual tone. Keep explanations simple and take things one step at a time."
        }
    }
}

enum AvatarState: String {
    case idle, working, done, waiting, blocked
}

private enum AvatarNames {
    static func load(from defaults: UserDefaults) -> [String: String] {
        let key = "avatarNames"
        let stored = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
        var names = stored
        var pool = ["Pip", "Nova", "Milo", "Wren", "Cleo", "Remy", "Fern", "Basil",
                    "Ollie", "Nico", "Poppy", "Sunny", "Coco", "Finn", "Kit", "Rory"]
            .filter { !stored.values.contains($0) }.shuffled()
        var used = Set<String>()
        for avatar in Personality.allCases {
            let id = avatar.avatarID
            if let value = stored[id], !value.isEmpty, used.insert(value).inserted { continue }
            names[id] = pool.popLast() ?? avatar.rawValue
        }
        if names != stored { defaults.set(names, forKey: key) }
        return names
    }
}

enum PillMetrics {
    static let height: CGFloat = 51
    static let leading: CGFloat = 21
    static let compactLeading: CGFloat = 18
    static let compactTrailing: CGFloat = 12
    static let avatar: CGFloat = 37
    static let avatarViewport: CGFloat = height
    static let gap: CGFloat = 7
    static let inset: CGFloat = 4
    static let fieldHeight = height - 2 * inset
    static let fieldWidth: CGFloat = 192
    static let fontSize = PillTypography.size
    static let status = " is responding…"
    static let canvasSize = CGSize(width: 580, height: 460)
    static let cardSize = CGSize(width: 534, height: 269)
    static let cardY = height + gap
    static let railGap: CGFloat = 6
    static let railHeight: CGFloat = 262

    static let outerRadius: CGFloat = 30
    static let responseBezelInset: CGFloat = 9.5
    static let responseBodyInset: CGFloat = 16
    static let responseTextInset: CGFloat = 18
    static let responseTextWidth = cardSize.width - 2 * (responseBodyInset + responseTextInset)
    static let responseTextSize: CGFloat = 16
    static let responseTextVerticalInset: CGFloat = 15
    static let responseButtonSize: CGFloat = 34
    static let responseButtonInset: CGFloat = 5
    static let responseTextBottomInset = responseButtonSize + responseButtonInset + 3
    static let responseHeaderHeight: CGFloat = 30
    static let responseSpacing: CGFloat = 6
    static let responseMinimumHeight: CGFloat = 156
    static let usageBezelInset: CGFloat = 11
    static let usageTileInset: CGFloat = 19
    static let studioButtonHeight: CGFloat = 36
    static let trackInset: CGFloat = 7
    static let thumbInset: CGFloat = 1.5
    static let outerShape = RoundedRectangle(cornerRadius: outerRadius, style: .circular)

    static func nestedRadius(_ inset: CGFloat) -> CGFloat {
        max(0, outerRadius - inset)
    }

    static func lowerRadius(_ mode: PillMode) -> CGFloat {
        (mode.isOverlay || mode == .response) ? 14 : height / 2
    }

    static func headerShape(_ mode: PillMode) -> UnevenRoundedRectangle {
        let bottom = lowerRadius(mode)
        return UnevenRoundedRectangle(topLeadingRadius: height / 2, bottomLeadingRadius: bottom,
            bottomTrailingRadius: bottom, topTrailingRadius: height / 2, style: .circular)
    }

    static func titleX(_ mode: PillMode) -> CGFloat {
        switch mode {
        case .controls: return (collapsedWidth - titleWidth) / 2
        default: return compactLeading
        }
    }

    static func avatarX(_ mode: PillMode, _ personality: Personality?) -> CGFloat {
        titleX(mode) + titleWidth + (mode == .responding ? statusWidth : 0) + gap
            + (personality?.opticalOffset ?? 0)
    }

    private static func measure(_ text: String, bold: Bool = false) -> CGFloat {
        let font = PillTypography.inter(bold: bold)
        return (text as NSString).size(withAttributes: [.font: font]).width
    }

    // Measure the two weights independently, once the bundled fonts are registered.
    static let titleWidth = ceil(measure("Chat") + measure("GPT", bold: true))
    static let fieldX = leading + titleWidth + gap + avatar + gap
    static let collapsedWidth = compactLeading + titleWidth + gap + avatar + compactTrailing
    static let railWidth = (collapsedWidth - railGap) / 2
    static let inputWidth = fieldX + fieldWidth + inset
    static let statusWidth = ceil(measure(status))
    static let respondingWidth = compactLeading + titleWidth + statusWidth + gap + avatar + gap + fieldHeight + inset

    static func width(_ mode: PillMode) -> CGFloat {
        switch mode {
        case .input, .response: return inputWidth
        case .responding: return respondingWidth
        default: return collapsedWidth
        }
    }

    static func responseHeight(for text: NSAttributedString) -> CGFloat {
        let chrome = 2 * responseBodyInset + responseTextVerticalInset + responseTextBottomInset
            + responseHeaderHeight + responseSpacing
        return min(cardSize.height, max(responseMinimumHeight, ReplyMarkdown.height(of: text, at: responseTextWidth) + chrome + 6))
    }

    static func size(_ mode: PillMode, responseHeight: CGFloat = cardSize.height) -> CGSize {
        switch mode {
        case .response: return CGSize(width: cardSize.width, height: cardY + responseHeight)
        case .usage, .avatarStudio, .chats, .systemPrompt, .settings: return CGSize(width: cardSize.width, height: cardY + cardSize.height)
        case .controls: return CGSize(width: collapsedWidth, height: cardY + railHeight + 3 * (railGap + studioButtonHeight))
        default: return CGSize(width: width(mode), height: height)
        }
    }

    // The user's preferred anchor can be near a display edge. Only the visible
    // layout shifts when a wider card opens, leaving the saved anchor unchanged.
    static func offset(for mode: PillMode, anchor: CGPoint, responseHeight: CGFloat = cardSize.height) -> CGPoint {
        let extent = size(mode, responseHeight: responseHeight)
        return CGPoint(x: min(anchor.x, canvasSize.width - extent.width),
                       y: min(anchor.y, canvasSize.height - extent.height))
    }

    static func contains(_ point: CGPoint, in mode: PillMode, responseHeight: CGFloat = cardSize.height) -> Bool {
        let header = CGRect(x: 0, y: 0, width: width(mode), height: height)
        if header.contains(point) { return headerShape(mode).path(in: header).contains(point) }
        func inside(_ rect: CGRect) -> Bool {
            rect.contains(point) && outerShape.path(in: rect).contains(point)
        }
        switch mode {
        case .response:
            return inside(CGRect(x: 0, y: cardY, width: cardSize.width, height: responseHeight))
        case .usage, .avatarStudio, .chats, .systemPrompt, .settings:
            return inside(CGRect(origin: CGPoint(x: 0, y: cardY), size: cardSize))
        case .controls:
            let rail = CGRect(x: 0, y: cardY, width: railWidth, height: railHeight)
            if inside(rail) || inside(rail.offsetBy(dx: railWidth + railGap, dy: 0)) { return true }
            return (0..<3).contains { index in
                let y = cardY + railHeight + railGap + CGFloat(index) * (railGap + studioButtonHeight)
                let button = CGRect(x: 0, y: y, width: collapsedWidth, height: studioButtonHeight)
                return Capsule().path(in: button).contains(point)
            }
        default: return false
        }
    }
}

enum PillMotion {
    static let expand = Animation.spring(duration: 0.34, bounce: 0.10)
    static let morph = Animation.spring(duration: 0.42, bounce: 0.045)
    static let reveal = Animation.spring(duration: 0.46, bounce: 0.085)
    static let usage = Animation.spring(duration: 0.44, bounce: 0.07)
    static let selection = Animation.spring(duration: 0.32, bounce: 0.11)
    static let close = Animation.spring(duration: 0.28, bounce: 0.025)
    static let fade = Animation.easeInOut(duration: 0.16)

    static func transition(to mode: PillMode) -> Animation {
        switch mode {
        case .collapsed: return close
        case .input: return expand
        case .responding: return morph
        case .response, .controls, .avatarStudio, .chats, .systemPrompt, .settings: return reveal
        case .usage: return usage
        }
    }
}

final class PillPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // Accessory applications have no Edit menu to forward shortcuts to the field editor.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        performEditingKeyEquivalent(event, pasteboard: .general) || super.performKeyEquivalent(with: event)
    }

    func performEditingKeyEquivalent(_ event: NSEvent, pasteboard: NSPasteboard) -> Bool {
        guard let editor = firstResponder as? NSTextView, editor.isEditable,
              event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command else {
            return false
        }
        let secure = editor.delegate is NSSecureTextField
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "a": editor.selectAll(nil)
        case "c" where !secure: editor.copy(nil)
        case "x" where !secure: editor.cut(nil)
        case "v":
            guard let text = pasteboard.string(forType: .string) else { return false }
            let inserted = (editor.delegate as AnyObject?) is ComposerField ? ComposerField.singleLine(text) : text
            editor.insertText(inserted, replacementRange: editor.selectedRange())
        default: return false
        }
        return true
    }

    override func sendEvent(_ event: NSEvent) {
        if (event.type == .leftMouseDown || event.type == .rightMouseDown) && !isKeyWindow {
            makeKey()
        }
        super.sendEvent(event)
    }
}

final class PillHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct ChatExchange: Codable {
    let prompt: String
    let reply: String
}

struct SavedChat: Codable, Identifiable {
    var id = UUID()
    var updatedAt = Date()
    var exchanges: [ChatExchange]
    var profile: ChatProfile?

    var title: String { exchanges.first?.prompt ?? "Chat" }
}

@MainActor
final class PillModel: ObservableObject {
    @Published private(set) var mode: PillMode = .collapsed
    @Published var anchor: CGPoint = .zero
    @Published var input = ""
    @Published private(set) var reply: String? {
        didSet {
            formattedReply = ReplyMarkdown.format(reply ?? "", size: PillMetrics.responseTextSize)
            responseHeight = PillMetrics.responseHeight(for: formattedReply)
        }
    }
    @Published private(set) var personality: Personality
    @Published private(set) var reasoning: Reasoning
    @Published private var avatarProfiles: [String: AvatarProfile]
    @Published private var savedChats: [SavedChat]
    @Published private(set) var chatProfile: ChatProfile?
    let archivedChats: [SavedChat]

    var chats: [SavedChat] {
        guard let chatProfile else { return [] }
        return savedChats.filter { $0.profile == chatProfile }
    }
    @Published private(set) var usage: [RecordedUsage]
    @Published private(set) var sendError: String?
    @Published private(set) var avatarState: AvatarState = .idle
    let connection: OpenAIConnection

    let avatarPointer = CurrentValueSubject<CGPoint?, Never>(nil)
    private let names: [String: String]
    func defaultAvatar(for slot: Personality) -> AvatarProfile {
        AvatarProfile(name: names[slot.avatarID] ?? slot.rawValue, shape: slot.avatarID, color: slot.avatarColor)
    }

    func avatar(for slot: Personality) -> AvatarProfile { avatarProfiles[slot.avatarID] ?? defaultAvatar(for: slot) }
    func name(for slot: Personality) -> String { avatar(for: slot).name }
    var avatarAppearance: AvatarAppearance { avatar(for: personality).appearance }
    private(set) var formattedReply = NSAttributedString(string: "")
    private(set) var responseHeight = PillMetrics.responseMinimumHeight
    private(set) var currentChatID: UUID?

    var drag: ((_ finished: Bool) -> Void)?
    var onModeChange: (() -> Void)?
    private let defaults: UserDefaults
    private let replyHandler: ((ReplyRequest, ConnectionMode) async throws -> CompletedReply)?
    private var promptOverrides: [String: String]
    private var requestID: UUID?
    private var reactionTask: Task<Void, Never>?
    private var underlying: PillMode?
    private var pending: Task<Void, Never>?
    private var submitted: (text: String, from: PillMode)?

    init(defaults: UserDefaults = .standard, connection: OpenAIConnection? = nil,
         replyHandler: ((ReplyRequest, ConnectionMode) async throws -> CompletedReply)? = nil) {
        self.defaults = defaults
        self.replyHandler = replyHandler
        self.connection = connection ?? OpenAIConnection(defaults: defaults, loadCredentials: replyHandler == nil)
        names = AvatarNames.load(from: defaults)
        promptOverrides = defaults.dictionary(forKey: "avatarPrompts") as? [String: String] ?? [:]
        if !defaults.bool(forKey: "liveReasoningInitialized") {
            defaults.set(Reasoning.none.rawValue, forKey: "reasoning")
            defaults.set(true, forKey: "liveReasoningInitialized")
        }
        personality = Personality(rawValue: defaults.string(forKey: "personality") ?? "") ?? .friendly
        reasoning = Reasoning(rawValue: defaults.string(forKey: "reasoning") ?? "") ?? .none
        let decoder = JSONDecoder()
        archivedChats = defaults.data(forKey: "recentChats").flatMap { try? decoder.decode([SavedChat].self, from: $0) } ?? []
        savedChats = defaults.data(forKey: "profileChats").flatMap { try? decoder.decode([SavedChat].self, from: $0) } ?? []
        chatProfile = self.connection.chatProfile
        usage = defaults.data(forKey: "recordedUsage").flatMap { try? decoder.decode([RecordedUsage].self, from: $0) } ?? []
        avatarProfiles = defaults.data(forKey: "avatarProfiles").flatMap {
            try? decoder.decode([String: AvatarProfile].self, from: $0)
        } ?? [:]
        self.connection.onChatProfileChange = { [weak self] in self?.updateChatProfile() }
    }

    var offset: CGPoint {
        let offset = PillMetrics.offset(for: mode, anchor: anchor, responseHeight: responseHeight)
        guard sendError != nil, mode.hasField else { return offset }
        return CGPoint(x: offset.x, y: min(offset.y, PillMetrics.canvasSize.height - (mode == .response
                           ? PillMetrics.cardY + responseHeight + 50 : 120)))
    }

    func systemPrompt(for slot: Personality) -> String { promptOverrides[slot.avatarID] ?? slot.defaultPrompt }

    func saveSystemPrompt(_ prompt: String, for slot: Personality) {
        promptOverrides[slot.avatarID] = prompt == slot.defaultPrompt ? nil : prompt
        defaults.set(promptOverrides, forKey: "avatarPrompts")
        dismiss()
    }

    private func react(_ state: AvatarState, returningToIdle: Bool = false) {
        reactionTask?.cancel()
        avatarState = state
        guard returningToIdle else { return }
        reactionTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1.4)) } catch { return }
            self?.avatarState = .idle
        }
    }

    func choose(_ value: Personality) {
        guard value != personality else { return }
        personality = value
        defaults.set(value.rawValue, forKey: "personality")
    }

    func saveAvatar(_ avatar: AvatarProfile, for slot: Personality) {
        avatarProfiles[slot.avatarID] = avatar == defaultAvatar(for: slot) ? nil : avatar
        if let data = try? JSONEncoder().encode(avatarProfiles) {
            defaults.set(data, forKey: "avatarProfiles")
        }
        dismiss()
    }

    func choose(_ value: Reasoning) {
        guard value != reasoning else { return }
        reasoning = value
        defaults.set(value.rawValue, forKey: "reasoning")
    }

    private func show(_ next: PillMode, closing: Bool = false) {
        guard next != mode else { return }
        let animation = closing ? PillMotion.close : PillMotion.transition(to: next)
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduced ? PillMotion.fade : animation) { mode = next }
        onModeChange?()
    }

    func tapHeader(avatar: Bool, modifiers: NSEvent.ModifierFlags) {
        if modifiers.contains(.option) { toggleOverlay(.controls) }
        else if modifiers.contains(.command) { toggleOverlay(.chats) }
        else if avatar { toggleOverlay(.usage) }
        else if mode == .collapsed { show(.input) }
        else { dismiss() }
    }

    func toggleOverlay(_ overlay: PillMode) {
        guard overlay.isOverlay else { return }
        if mode == overlay {
            dismiss()
            return
        }
        if !mode.isOverlay { underlying = mode }
        show(overlay)
    }

    func dismiss() {
        if let previous = underlying {
            underlying = nil
            if mode == .settings && connection.ready && avatarState == .waiting { react(.idle) }
            show(previous, closing: true)
        } else if mode == .responding, let cancelled = submitted {
            clearComposer()
            input = cancelled.text
            show(cancelled.from, closing: true)
        } else if mode == .response {
            closeResponse()
        } else {
            react(.idle)
            show(.collapsed, closing: true)
        }
    }

    func closeResponse() {
        guard mode == .response else { return }
        clearComposer()
        currentChatID = nil
        reply = nil
        show(.collapsed, closing: true)
    }

    private func updateChatProfile() {
        let next = connection.chatProfile
        guard chatProfile != next else { return }
        chatProfile = next
        clearComposer()
        currentChatID = nil
        reply = nil
        if mode.isOverlay {
            underlying = .input
        } else if mode != .collapsed {
            show(.input, closing: true)
        }
    }

    func newChat() {
        clearComposer()
        currentChatID = nil
        reply = nil
        show(.input, closing: true)
    }

    func openChat(_ id: UUID) {
        guard let chat = chats.first(where: { $0.id == id }), let last = chat.exchanges.last else { return }
        if id != currentChatID { clearComposer() }
        underlying = nil
        if pending != nil {
            show(.responding)
            return
        }
        currentChatID = id
        reply = last.reply
        show(.response)
    }

    func deleteChat(_ id: UUID) {
        guard chats.contains(where: { $0.id == id }) else { return }
        if currentChatID == id {
            let previous = underlying
            clearComposer()
            currentChatID = nil
            reply = nil
            if mode.isOverlay {
                underlying = previous == .response || previous == .responding ? .input : previous
            } else if mode == .response || mode == .responding {
                show(.input, closing: true)
            }
        }
        savedChats.removeAll { $0.id == id && $0.profile == chatProfile }
        saveChats()
    }

    private func saveChats() {
        if let data = try? JSONEncoder().encode(savedChats) {
            defaults.set(data, forKey: "profileChats")
        }
    }

    private func clearComposer() {
        pending?.cancel()
        pending = nil
        underlying = nil
        submitted = nil
        requestID = nil
        sendError = nil
        input = ""
        react(.idle)
    }

    func send() {
        let message = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard mode.hasField, !message.isEmpty, pending == nil else { return }
        guard let profile = chatProfile, connection.chatProfile == profile else {
            sendError = nil
            react(.waiting)
            toggleOverlay(.settings)
            return
        }
        let origin = mode
        submitted = (input, origin)
        input = ""
        sendError = nil
        let chat = origin == .response ? chats.first { $0.id == currentChatID } : nil
        let request = ReplyRequest(prompt: message, history: chat?.exchanges ?? [],
                                   instructions: systemPrompt(for: personality), reasoning: reasoning)
        let source = profile.mode
        let id = UUID()
        requestID = id
        react(.working)
        show(.responding)
        pending = Task { [weak self] in
            guard let self else { return }
            do {
                try Task.checkCancellation()
                guard self.connection.chatProfile == profile else { return }
                let answer: CompletedReply
                if let handler = self.replyHandler {
                    answer = try await handler(request, source)
                } else {
                    let bearer = try await self.connection.bearer(for: profile)
                    answer = try await OpenAIClient.reply(to: request, bearer: bearer)
                }
                try Task.checkCancellation()
                guard self.requestID == id, self.connection.chatProfile == profile else { return }
                self.finishRequest()
                var updated = chat ?? SavedChat(exchanges: [], profile: profile)
                updated.exchanges.append(ChatExchange(prompt: message, reply: answer.text))
                updated.updatedAt = Date()
                self.savedChats.removeAll { $0.id == updated.id && $0.profile == profile }
                self.savedChats.insert(updated, at: 0)
                self.currentChatID = updated.id
                self.saveChats()
                if let counts = answer.usage {
                    self.usage.append(RecordedUsage(date: Date(), source: source, counts: counts))
                    if let data = try? JSONEncoder().encode(self.usage) {
                        self.defaults.set(data, forKey: "recordedUsage")
                    }
                }
                self.reply = answer.text
                self.react(.done, returningToIdle: true)
                self.returnFromRequest(to: .response)
            } catch {
                guard self.requestID == id, !Task.isCancelled else { return }
                self.input = self.submitted?.text ?? message
                self.finishRequest()
                self.sendError = error.localizedDescription
                self.react(.blocked)
                self.returnFromRequest(to: origin)
            }
        }
    }

    private func finishRequest() {
        pending = nil
        requestID = nil
        submitted = nil
    }

    private func returnFromRequest(to next: PillMode) {
        if underlying == .responding { underlying = next }
        else { show(next) }
    }
}
