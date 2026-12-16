import AppKit
import Combine
import SwiftUI
import MetalKit
import WebKit

final class ResponsesFixture: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let authorized = request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture"
        let endpoint = request.url == URL(string: "https://api.openai.com/v1/responses")
        let status = authorized && endpoint && request.httpMethod == "POST" ? 200 : 400
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "text/event-stream"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("data: {\"type\":\"response.output_text.delta\",\"delta\":\"Part\"}\n\n".utf8))
        if request.value(forHTTPHeaderField: "X-Fixture-Drop") == nil {
            let completion = #"{"type":"response.completed","response":{"output":[{"type":"message","content":[{"type":"output_text","text":"Complete reply"}]}]}}"#
            client?.urlProtocol(self, didLoad: Data("data: \(completion)\n\n".utf8))
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@main
@MainActor
struct PillChecks {
    static func main() async throws {
        _ = NSApplication.shared
        for weight in ["Regular", "Bold"] {
            let font = URL(fileURLWithPath: "Fonts/Inter-\(weight).ttf")
            CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil)
        }
        let suite = "ChatGPTPill.tests.\(UUID().uuidString)"
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        var sent: [ReplyRequest] = []
        let model = PillModel(defaults: preferences, connection: mockConnection(preferences)) { request, _ in
            sent.append(request)
            try await Task.sleep(for: .milliseconds(35))
            let prompt = request.input.last!.content
            if prompt == "Fail this request" { throw ConnectionError.interrupted }
            let text: String
            if request.input.count > 1 {
                text = Array(repeating: "A third version of A tiny project has more room for a detailed explanation.", count: 18)
                    .joined(separator: "\n\n")
            } else if prompt == "A tiny project" {
                text = """
                ## A tiny project

                Start **small**, take *one* step, and [read more](https://example.org).

                1. Make a plan.
                2. Try it.

                > Keep the first version simple.

                ~~~swift
                let answer = 42
                ~~~
                """
            } else {
                text = "Reply for " + prompt
            }
            return CompletedReply(text: text, usage: ReplyUsage(inputTokens: 100, outputTokens: 30, inputTokensDetails: nil))
        }
        precondition(model.mode == .collapsed && model.personality == .friendly && model.reasoning == .none)
        precondition(model.connection.mode == .subscription)
        model.tapHeader(avatar: false, modifiers: .command)
        precondition(model.mode == .chats && model.chats.isEmpty)
        try capture(model, suffix: "-empty")
        model.dismiss()
        let names = Personality.allCases.map(model.name(for:))
        precondition(Set(names).count == 4)
        precondition(PillTypography.inter().fontName == "Inter-Regular" && PillTypography.inter().pointSize == 20)
        precondition(PillTypography.inter(bold: true).fontName == "Inter-Bold")
        await OrbClip.shared.prepare()
        let frames = OrbClip.shared.frames
        precondition(frames.count > 2)
        let period = 2 * frames.count - 2
        let path = (0...period).map { OrbClip.index(frame: $0, count: frames.count) }
        precondition(path == Array(frames.indices) + Array(frames.indices.dropLast().reversed()))
        print("Loading loop", frames.count, "frames, no duplicate endpoints")
        let metrics = PillMetrics.self
        precondition(metrics.nestedRadius(metrics.responseBezelInset) == 20.5)
        precondition(metrics.nestedRadius(metrics.responseBodyInset) == 14)
        precondition(metrics.nestedRadius(metrics.trackInset) == 23)
        precondition(metrics.lowerRadius(.response) - metrics.inset == 10)
        print("Widths", metrics.collapsedWidth, metrics.inputWidth, metrics.respondingWidth)
        for mode in PillMode.allCases {
            let size = metrics.size(mode)
            precondition(metrics.canvasSize.width >= size.width && metrics.canvasSize.height >= size.height)
            let edge = metrics.offset(for: mode, anchor: CGPoint(x: 420, y: 329))
            precondition(edge.x + size.width <= metrics.canvasSize.width && edge.y + size.height <= metrics.canvasSize.height)
            precondition(metrics.contains(CGPoint(x: 35, y: 20), in: mode))
            precondition(!metrics.contains(CGPoint(x: 35, y: 54), in: mode))
            precondition(!metrics.contains(CGPoint(x: size.width + 2, y: 20), in: mode))
        }
        let gap = CGPoint(x: metrics.collapsedWidth / 2, y: 140)
        precondition(!metrics.contains(gap, in: .controls))
        precondition(metrics.contains(gap, in: .response))
        precondition(metrics.contains(gap, in: .usage))
        precondition(Reasoning.at(-1) == .max && Reasoning.at(4) == .none)
        precondition(metrics.titleX(.collapsed) == metrics.titleX(.input))
        for personality in Personality.allCases {
            precondition(metrics.avatarX(.collapsed, personality) == metrics.avatarX(.input, personality))
            let avatar = metrics.avatarX(.responding, personality)
            precondition(avatar > metrics.titleX(.responding) + metrics.titleWidth + metrics.statusWidth)
            precondition(avatar + metrics.avatar < metrics.respondingWidth - metrics.fieldHeight - metrics.inset)
        }
        try capture(model)
        model.tapHeader(avatar: false, modifiers: [])
        precondition(model.mode == .input)
        try capture(model)
        model.input = "Actual text"
        try capture(model, suffix: "-typed")
        model.input = "   "
        model.send()
        precondition(model.mode == .input)
        model.input = "A tiny project"
        model.send()
        precondition(model.mode == .responding && model.avatarState == .working && model.mode.hasAvatar)
        try capture(model)
        model.dismiss()
        precondition(model.mode == .input && model.input == "A tiny project")
        model.tapHeader(avatar: true, modifiers: [])
        precondition(model.mode == .usage)
        try capture(model)
        model.tapHeader(avatar: true, modifiers: .option)
        precondition(model.mode == .controls)
        try capture(model)
        model.dismiss()
        precondition(model.mode == .input && model.input == "A tiny project")
        model.send()
        model.toggleOverlay(.controls)
        try await Task.sleep(for: .milliseconds(110))
        precondition(model.mode == .controls)
        model.dismiss()
        precondition(model.mode == .response && model.reply?.contains("A tiny project") == true && model.avatarState == .done)
        precondition(model.formattedReply.string.hasPrefix("A tiny project\n") && model.formattedReply.string.contains("1.\tMake a plan."))
        precondition(sent.last?.reasoning.effort == "none" && sent.last?.input.count == 1)
        try capture(model)
        model.choose(Personality.creative)
        model.choose(Reasoning.max)
        model.saveSystemPrompt("Use a short practical example.", for: .creative)
        precondition(model.systemPrompt(for: .friendly) == Personality.friendly.defaultPrompt)
        model.openChat(model.chats[0].id)
        let restored = testModel(preferences)
        precondition(restored.personality == .creative && restored.reasoning == .max)
        precondition(Personality.allCases.map(restored.name(for:)) == names)
        model.input = "Can we try another approach?"
        model.send()
        try await Task.sleep(for: .milliseconds(110))
        precondition(model.reply?.contains("A tiny project") == true && model.reply?.contains("third version") == true)
        try capture(model, suffix: "-long")
        precondition(sent.last?.input.map(\.role) == ["user", "assistant", "user"])
        precondition(sent.last?.instructions == "Use a short practical example." && sent.last?.reasoning.effort == "max")
        let firstChat = model.chats[0]
        precondition(firstChat.exchanges.count == 2)
        precondition(model.responseHeight == PillMetrics.cardSize.height)
        model.dismiss()
        model.tapHeader(avatar: false, modifiers: .command)
        precondition(model.mode == .chats)
        try capture(model)
        model.openChat(firstChat.id)
        precondition(model.mode == .response && model.reply == firstChat.exchanges.last?.reply)
        model.closeResponse()
        precondition(model.mode == .collapsed && model.currentChatID == nil && model.reply == nil)
        model.tapHeader(avatar: false, modifiers: [])
        precondition(model.mode == .input)
        model.choose(Reasoning.none)
        model.input = "Another chat"
        model.send()
        try await Task.sleep(for: .milliseconds(110))
        precondition(model.chats.count == 2 && model.chats.last?.id == firstChat.id)
        precondition(model.mode == .response && model.responseHeight < PillMetrics.cardSize.height)
        precondition(!PillMetrics.contains(CGPoint(x: 300, y: PillMetrics.cardY + model.responseHeight + 5),
                                           in: .response, responseHeight: model.responseHeight))
        try capture(model, suffix: "-short")
        precondition(testModel(preferences).chats.map(\.id) == model.chats.map(\.id))
        model.input = "Preserve this follow-up"
        model.send()
        model.dismiss()
        precondition(model.mode == .response && model.input == "Preserve this follow-up")
        model.newChat()
        model.input = "Fail this request"
        model.send()
        try await Task.sleep(for: .milliseconds(110))
        precondition(model.mode == .input && model.input == "Fail this request" && model.avatarState == .blocked)
        precondition(model.chats.count == 2 && model.usage.count == 3)
        precondition(UsageWeek.local(model.usage, source: .subscription).tokens == 390)
        precondition(UsageWeek.local(model.usage, source: .apiKey).tokens == 0)
        model.toggleOverlay(.systemPrompt)
        try capture(model)
        model.dismiss()
        model.toggleOverlay(.settings)
        try capture(model)
        model.dismiss()
        for _ in 0..<20 {
            model.input = "Stale"
            model.send()
            model.dismiss()
            model.toggleOverlay(.usage)
            model.dismiss()
        }
        model.newChat()
        try await Task.sleep(for: .milliseconds(110))
        precondition(model.mode == .input && model.reply == nil)
        model.toggleOverlay(.avatarStudio)
        try capture(model)
        precondition(AvatarShape.catalog.count == 23)
        model.choose(Personality.friendly)
        let avatar = AvatarProfile(name: "Test Sprout", shape: "lightbulb", color: .pink, material: .glass, eyes: .large)
        model.saveAvatar(avatar, for: .friendly)
        precondition(model.mode == .input && model.personality == .friendly)
        precondition(model.avatarAppearance == avatar.appearance && model.name(for: .friendly) == avatar.name)
        let reopened = testModel(preferences)
        precondition(reopened.avatar(for: .friendly) == avatar)
        reopened.choose(Personality.direct)
        precondition(reopened.avatarAppearance == Personality.direct.appearance)
        reopened.choose(Personality.friendly)
        precondition(reopened.avatarAppearance == avatar.appearance)
        reopened.saveAvatar(reopened.defaultAvatar(for: .friendly), for: .friendly)
        precondition(testModel(preferences).avatarAppearance == Personality.friendly.appearance)
        model.openChat(firstChat.id)
        model.input = "This follow-up must not restore the deleted chat"
        model.send()
        model.toggleOverlay(.chats)
        model.deleteChat(firstChat.id)
        try await Task.sleep(for: .milliseconds(110))
        precondition(model.mode == .chats && model.currentChatID == nil && model.reply == nil)
        precondition(model.chats.count == 1 && model.chats[0].id != firstChat.id)
        precondition(testModel(preferences).chats.map(\.id) == model.chats.map(\.id))
        model.dismiss()
        precondition(model.mode == .input)
        print("Deleting the active chat persists and cancels its pending follow-up.")
        if let engine = MetalEngine.shared {
            for size in [CGSize(width: 515, height: 250), CGSize(width: 63, height: 248), CGSize(width: 313, height: 43), CGSize(width: 179, height: 34)] {
                let a = engine.snapshot(size: size, time: 0)!
                let b = engine.snapshot(size: size, time: 1)!
                precondition(!CFEqual(a.dataProvider!.data, b.dataProvider!.data))
            }
            print("All liquid metal surfaces change over time.")
            measureGPU(engine)
        } else {
            print("Metal unavailable. Rendered fallback gradients.")
        }
        try await checkEditor()
        checkMarkdown()
        try await checkAvatars()
        try await checkConnectionProtocols()
        try await checkProfileSeparation()
        print("Pill interaction and layout checks passed.")
    }

    static func mockConnection(_ defaults: UserDefaults) -> OpenAIConnection {
        let tokens = OAuthTokens(accessToken: "synthetic-token", refreshToken: nil, idToken: nil,
                                 scope: "chatgpt.tokens.use.direct", expiresIn: 3600, receivedAt: Date())
        let accounts = ["synthetic-a", "synthetic-b"].map {
            ChatGPTAccount(id: $0, subject: "subject-" + $0, email: nil, tokens: tokens)
        }
        let connection = OpenAIConnection(defaults: defaults, loadCredentials: false,
                                          mockAccounts: accounts, mockAPIKey: "synthetic-project-key")
        if connection.activeAccountID == nil { connection.activeAccountID = accounts[0].id }
        return connection
    }

    static func checkProfileSeparation() async throws {
        let suite = "FloatingPill.profile-test.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let archived = SavedChat(exchanges: [ChatExchange(prompt: "Unknown owner", reply: "Archived reply")])
        let original = try JSONEncoder().encode([archived])
        defaults.set(original, forKey: "recentChats")
        let connection = mockConnection(defaults)
        var requests: [ReplyRequest] = []
        let model = PillModel(defaults: defaults, connection: connection) { request, _ in
            requests.append(request)
            if request.input.last?.content == "Pending A" {
                // Simulate a transport that can complete after its caller cancels.
                _ = try? await Task.sleep(for: .seconds(1))
            }
            return CompletedReply(text: "Synthetic response", usage: nil)
        }

        model.openChat(archived.id)
        model.deleteChat(archived.id)
        precondition(model.mode == .collapsed && model.archivedChats.map(\.id) == [archived.id])
        model.newChat()
        model.input = "Private A"
        model.send()
        await Task.yield()
        await Task.yield()
        try await Task.sleep(for: .milliseconds(20))
        let firstChat = model.chats[0]
        model.input = "Pending A"
        model.send()
        try await Task.sleep(for: .milliseconds(20))
        model.toggleOverlay(.settings)
        connection.activeAccountID = "synthetic-b"
        precondition(model.chats.isEmpty && model.input.isEmpty && model.reply == nil)
        model.dismiss()
        precondition(model.mode == .input)
        model.openChat(firstChat.id)
        model.deleteChat(firstChat.id)
        model.input = "First B"
        model.send()
        try await Task.sleep(for: .milliseconds(20))
        precondition(requests.last?.input.map(\.content) == ["First B"])
        precondition(model.chats.map(\.title) == ["First B"])

        connection.mode = .apiKey
        precondition(model.mode == .input && model.chats.isEmpty)
        model.input = "Project message"
        model.send()
        try await Task.sleep(for: .milliseconds(20))
        precondition(requests.last?.input.map(\.content) == ["Project message"])

        connection.activeAccountID = "synthetic-a"
        connection.mode = .subscription
        precondition(model.chats.map(\.id) == [firstChat.id])
        precondition(model.chats[0].exchanges.count == 1)
        model.openChat(firstChat.id)
        model.input = "Follow up A"
        model.send()
        try await Task.sleep(for: .milliseconds(20))
        precondition(requests.last?.input.map(\.content) == ["Private A", "Synthetic response", "Follow up A"])
        precondition(defaults.data(forKey: "recentChats") == original)
        let reloaded = testModel(defaults)
        precondition(reloaded.chats.map(\.id) == [firstChat.id] && reloaded.archivedChats.map(\.id) == [archived.id])
        print("Mock account and API profile isolation, cancelled follow-up, and read-only archive passed.")
    }

    static func testModel(_ defaults: UserDefaults) -> PillModel {
        let connection = mockConnection(defaults)
        return PillModel(defaults: defaults, connection: connection)
    }

    static func checkMarkdown() {
        let formatted = ReplyMarkdown.format("""
        # Title

        **Bold**, *italic*, ~~gone~~, and [Example](https://example.org).

        | One | Two |
        | --- | --- |
        | x | y |

        ~~~swift
        let x = 1
        let y = 2
        ~~~
        """, size: 16)
        let visible = formatted.string as NSString
        func attribute(_ key: NSAttributedString.Key, at text: String) -> Any? {
            let location = visible.range(of: text).location
            precondition(location != NSNotFound)
            return formatted.attribute(key, at: location, effectiveRange: nil)
        }
        precondition((attribute(.font, at: "Title") as? NSFont)?.pointSize ?? 0 > 16)
        precondition((attribute(.font, at: "Bold") as? NSFont)?.fontName.contains("Bold") == true)
        precondition((attribute(.font, at: "italic") as? NSFont)?.fontDescriptor.symbolicTraits.contains(.italic) == true)
        precondition((attribute(.link, at: "Example") as? URL)?.absoluteString == "https://example.org")
        precondition((attribute(.paragraphStyle, at: "Two") as? NSParagraphStyle)?.textBlocks.first is NSTextTableBlock)
        precondition(visible.contains("let x = 1\nlet y = 2"))
        precondition(ReplyMarkdown.height(of: formatted, at: 320) > 110)
        print("Markdown headings, emphasis, links, lists, tables and fenced code render locally.")
    }

    static func checkConnectionProtocols() async throws {
        let replyJSON = Data(#"{"type":"response.completed","response":{"output":[{"type":"message","content":[{"type":"output_text","text":"Finished"}]}],"usage":{"input_tokens":100,"output_tokens":20,"input_tokens_details":{"cached_tokens":50}}}}"#.utf8)
        let result = try OpenAIClient.decoder.decode(ResponseEvent.self, from: replyJSON).completedReply()
        precondition(result?.text == "Finished" && result?.usage?.total == 120)
        precondition(result?.usage?.lunaEstimate == Decimal(string: "0.0000155"))
        let progressJSON = Data(#"{"type":"response.output_text.delta","delta":"Partial"}"#.utf8)
        let progress = try OpenAIClient.decoder.decode(ResponseEvent.self, from: progressJSON).completedReply()
        precondition(progress == nil)
        let input = ReplyRequest(prompt: "Fixture", history: [], instructions: "Answer briefly.", reasoning: .none)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ResponsesFixture.self]
        let stream = try await OpenAIClient.reply(to: input, bearer: "fixture", using: URLSession(configuration: config))
        precondition(stream.text == "Complete reply")
        config.httpAdditionalHeaders = ["X-Fixture-Drop": "1"]
        do {
            _ = try await OpenAIClient.reply(to: input, bearer: "fixture", using: URLSession(configuration: config))
            preconditionFailure("An interrupted stream returned a reply")
        } catch ConnectionError.interrupted {}

        let callback = try LoopbackCallback(state: "fixture-state")
        defer { callback.cancel() }
        let redirect = try await callback.redirectURI()
        var url = URLComponents(string: redirect)!
        url.queryItems = [URLQueryItem(name: "state", value: "wrong")]
        let (_, rejected) = try await OpenAIClient.session.data(from: url.url!)
        precondition((rejected as? HTTPURLResponse)?.statusCode == 400)
        url.queryItems = [URLQueryItem(name: "state", value: "fixture-state"),
                          URLQueryItem(name: "code", value: "fixture-code")]
        let (_, accepted) = try await OpenAIClient.session.data(from: url.url!)
        precondition((accepted as? HTTPURLResponse)?.statusCode == 200)
        let resultCallback = try await callback.result()
        precondition(resultCallback["code"] == "fixture-code")
        print("Responses completion, usage totals, and OAuth loopback state validation passed.")
    }

    static func capture(_ model: PillModel, suffix: String = "") throws {
        let size = PillMetrics.size(model.mode, responseHeight: model.responseHeight)
        let view = PillView(model: model)
            .environment(\.metalSampleTime, 1.75)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped().padding(10)
            .background(LinearGradient(colors: [Color(red: 0.55, green: 0.65, blue: 0.82),
                                               Color(red: 0.19, green: 0.41, blue: 0.66)],
                                       startPoint: .top, endPoint: .bottom))
        let rect = NSRect(origin: .zero, size: CGSize(width: size.width + 20, height: size.height + 20))
        let window = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        let hosting = NSHostingView(rootView: view)
        window.contentView = hosting
        hosting.frame = rect
        hosting.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        if let field = composer(in: hosting) {
            let frame = field.convert(field.bounds, to: hosting)
            precondition(abs(frame.midY - (10 + PillMetrics.height / 2)) <= 0.5)
            precondition(field.font == PillTypography.inter() && field.maximumNumberOfLines == 1)
            precondition(field.placeholderAttributedString?.string == (model.mode == .input ? "Type here…" : "Follow up…"))
        }
        let bitmap = hosting.bitmapImageRepForCachingDisplay(in: rect)!
        hosting.cacheDisplay(in: rect, to: bitmap)
        let hosted = bitmap.representation(using: .png, properties: [:])!
        try hosted.write(to: URL(fileURLWithPath: ".build/checks/\(model.mode)\(suffix).png"))

        // Mount the live content without ordering the window onto the desktop.
        if MetalEngine.shared != nil {
            let live = NSHostingView(rootView: PillView(model: model))
            window.setContentSize(PillMetrics.canvasSize)
            window.contentView = live
            live.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let sizes = surfaces(in: live).map { $0.bounds.size }
            let count: Int
            switch model.mode {
            case .input, .collapsed: count = 0
            case .usage, .responding, .controls, .response, .avatarStudio, .chats, .systemPrompt, .settings: count = 1
            }
            precondition(sizes.count == count && sizes.allSatisfy { $0.width > 0 && $0.height > 0 })
            print(model.mode, "Metal views", sizes)
        }
    }

    static func composer(in view: NSView) -> ComposerField? {
        if let field = view as? ComposerField { return field }
        return view.subviews.compactMap(composer).first
    }

    static func surfaces(in view: NSView) -> [MTKView] {
        if let surface = view as? MTKView { return [surface] }
        return view.subviews.flatMap(surfaces)
    }

    static func checkEditor() async throws {
        precondition(ComposerField.singleLine("A\r\nB\nC 😀") == "A B C 😀")
        let rect = CGRect(x: 0, y: 0, width: 160, height: 26)
        let window = PillPanel(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        let field = ComposerField(frame: rect)
        window.contentView = field
        field.setPrompt("Type here…")
        precondition((field.placeholderAttributedString?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont) == field.font)
        field.stringValue = "Short"
        window.makeFirstResponder(field)
        guard let editor = field.editor else { preconditionFailure("No native field editor") }
        precondition(editor.font?.fontName == "Inter-Regular" && editor.font?.pointSize == 20)
        precondition(field.fadeWidth == 0)
        editor.insertText("A long input with spaces, punctuation and emoji 😀 at the very end", replacementRange: NSRange(location: 0, length: 5))
        editor.scrollRangeToVisible(editor.selectedRange())
        try await Task.sleep(for: .milliseconds(40))
        print("Editor", editor.visibleRect, "fade", field.fadeWidth)
        precondition(field.fadeWidth == 14)
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        editor.scrollRangeToVisible(editor.selectedRange())
        try await Task.sleep(for: .milliseconds(40))
        precondition(field.fadeWidth == 0)
        window.makeFirstResponder(nil)

        var key = ""
        let host = NSHostingView(rootView: SecureField("API key", text: Binding(get: { key }, set: { key = $0 })))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        func secureField(in view: NSView) -> NSSecureTextField? {
            if let field = view as? NSSecureTextField { return field }
            return view.subviews.compactMap(secureField).first
        }
        guard let secure = secureField(in: host), window.makeFirstResponder(secure) else {
            preconditionFailure("No native SecureField editor")
        }
        let fixture = "fixture-api-key"
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString(fixture, forType: .string)
        let paste = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                    windowNumber: window.windowNumber, context: nil,
                                    characters: "v", charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9)!
        precondition(window.performEditingKeyEquivalent(paste, pasteboard: pasteboard))
        window.makeFirstResponder(nil)
        precondition(key == fixture)
        print("Command-V pastes into a masked SwiftUI SecureField.")
    }

    static func checkAvatars() async throws {
        let frame = CGRect(x: 0, y: 0, width: 63, height: 248)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        // Drive the local renderer deterministically even when the test window is offscreen.
        let config = WKWebViewConfiguration()
        config.userContentController.addUserScript(WKUserScript(source: """
            Object.defineProperty(document, 'hidden', { value: false });
            window.IntersectionObserver = undefined;
            window.matchMedia = () => ({matches:false, addEventListener() {}});
            let now = 0, nextFrame;
            performance.now = () => now;
            window.requestAnimationFrame = fn => { nextFrame = fn; return 1; };
            window.materialContexts = 0;
            const getContext = HTMLCanvasElement.prototype.getContext;
            HTMLCanvasElement.prototype.getContext = function(type, ...options) {
                const context = getContext.call(this, type, ...options);
                if (type === 'webgl2' && context) window.materialContexts++;
                return context;
            };
            window.sampleFaces = () => {
                for (let i = 0; i < 24; ++i) {
                    const draw = nextFrame;
                    nextFrame = null;
                    if (draw) draw(now += 34);
                }
                return Array.from(document.querySelectorAll('canvas'), c => {
                    const {width:w, height:h} = c;
                    const data = c.getContext('2d').getImageData(0,0,w,h).data;
                    let x = 0, n = 0, min = w, max = 0;
                    for (let i = 0; i < w*h; i++) {
                        if (data[4*i+3] < 128) continue;
                        min = Math.min(min, i % w);
                        max = Math.max(max, i % w);
                        if (data[4*i+1] < 70) { x += i % w; n++; }
                    }
                    return (x / n - min) / (max - min);
                });
            };
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let web = AvatarWebView(frame: frame, configuration: config)
        let pointer = CurrentValueSubject<CGPoint?, Never>(nil)
        web.track(pointer)
        window.contentView = web
        web.navigationDelegate = web
        web.configure(Personality.allCases.map(\.appearance), active: true, reduced: false)
        web.loadRenderer()
        for _ in 0..<80 {
            try await Task.sleep(for: .milliseconds(50))
            let ready = try? await web.evaluateJavaScript("document.querySelectorAll('.mascot').length")
            if (ready as? Int) == 4 { break }
        }
        let labels = try await web.evaluateJavaScript("Array.from(document.querySelectorAll('.mascot'), m => m.getAttribute('aria-label'))") as? [String]
        print("Open Bot avatars", labels ?? [])
        precondition(labels == ["Chat", "Sprout", "Lightbulb", "Mug"])
        func sample(_ x: CGFloat?) async throws -> [Double] {
            pointer.send(x.map { CGPoint(x: $0, y: frame.midY) })
            let positions = try await web.evaluateJavaScript("sampleFaces()") as! [Double]
            precondition(positions.count == 4 && positions.allSatisfy { (0...1).contains($0) })
            return positions
        }
        let left = try await sample(-50)
        let right = try await sample(80)
        let rest = try await sample(nil)
        print("Face positions", left, right, rest)
        for i in 0..<4 {
            precondition(right[i] > left[i] + 0.05 && rest[i] < right[i])
        }
        web.configure([Personality.friendly.appearance], active: true, reduced: false, state: .working)
        let working = try await web.evaluateJavaScript("sampleFaces()") as? [Double] ?? []
        precondition(working.count == 1 && (0...1).contains(working[0]))
        web.configure([Personality.friendly.appearance], active: true, reduced: true, state: .working)
        let reducedWorking = try await web.evaluateJavaScript("sampleFaces()") as? [Double] ?? []
        precondition(reducedWorking.count == 1 && (0...1).contains(reducedWorking[0]))
        web.configure([AvatarAppearance(id: "lightbulb", color: .pink, material: .glass),
                       AvatarAppearance(id: "rocket", color: .mint, material: .fluffy)],
                      active: false, reduced: true)
        let finishes = try await web.evaluateJavaScript("""
            sampleFaces();
            Array.from(document.querySelectorAll('.mascot'), m => m.getAttribute('aria-label'));
            """) as? [String]
        precondition(finishes == ["Lightbulb", "Rocket"])
        let materialContexts = try await web.evaluateJavaScript("window.materialContexts") as? Int ?? 0
        print("Open Bot material WebGL contexts", materialContexts)
        web.configure([AvatarAppearance(id: "chat", color: .blue, eyes: .small),
                       AvatarAppearance(id: "chat", color: .blue, eyes: .large)],
                      active: false, reduced: true)
        let eyeWidths = try await web.evaluateJavaScript("""
            sampleFaces();
            Array.from(document.querySelectorAll('.mascot'), mascot =>
                Number(mascot.querySelector('rect[fill="#17211D" i]')?.getAttribute('width')));
            """) as? [Double] ?? []
        precondition(eyeWidths.count == 2 && eyeWidths[0] > 0 && eyeWidths[1] > eyeWidths[0], "Eye widths: \(eyeWidths)")
        window.setContentSize(CGSize(width: PillMetrics.avatarViewport, height: PillMetrics.avatarViewport))
        web.configure([AvatarAppearance(id: "watering-can", color: .mint)], active: true, reduced: false, state: .working)
        let minimumMargin = try await web.evaluateJavaScript("""
            (() => {
                let margin = Infinity;
                for (let i = 0; i < 180; i++) {
                    const draw = nextFrame;
                    nextFrame = null;
                    if (draw) draw(now += 34);
                    const c = document.querySelector('canvas');
                    if (!c || !c.width || !c.height) continue;
                    const rect = c.getBoundingClientRect();
                    const style = getComputedStyle(c);
                    const w = parseFloat(style.width), h = parseFloat(style.height);
                    const matrix = new DOMMatrix(style.transform === 'none' ? undefined : style.transform);
                    const point = (x, y) => new DOMPoint(x, y).matrixTransform(matrix);
                    const corners = [point(0, 0), point(w, 0), point(0, h), point(w, h)];
                    const offsetX = rect.left - Math.min(...corners.map(p => p.x));
                    const offsetY = rect.top - Math.min(...corners.map(p => p.y));
                    const data = c.getContext('2d').getImageData(0, 0, c.width, c.height).data;
                    for (let n = 0; n < c.width * c.height; n++) {
                        if (data[4*n+3] < 64) continue;
                        const p = point((n % c.width + 0.5) * w / c.width, (Math.floor(n / c.width) + 0.5) * h / c.height);
                        const x = p.x + offsetX, y = p.y + offsetY;
                        margin = Math.min(margin, x, y, innerWidth - x, innerHeight - y);
                    }
                }
                return Number.isFinite(margin) ? margin : -1000;
            })();
            """) as? Double ?? -1000
        precondition(minimumMargin >= 0.5, "Animated avatar margin: \(minimumMargin)")
        print("Animated avatar stays inside the pill viewport with \(minimumMargin) points of clearance.")
        web.stop()
    }

    static func measureGPU(_ engine: MetalEngine) {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
            width: 1044, height: 514, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .private
        guard let texture = engine.device.makeTexture(descriptor: descriptor) else { return }
        var times = [Double]()
        for frame in 0..<30 {
            let render = engine.render(into: texture, time: Float(frame)/60)!
            render.commit()
            render.waitUntilCompleted()
            precondition(render.status == .completed)
            if render.gpuEndTime > render.gpuStartTime {
                times.append((render.gpuEndTime - render.gpuStartTime) * 1000)
            }
        }
        if !times.isEmpty {
            print(String(format: "Full dashboard shader median GPU time %.3f ms", times.sorted()[times.count / 2]))
        }
    }
}
