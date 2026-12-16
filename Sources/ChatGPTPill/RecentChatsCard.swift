import SwiftUI

struct RecentChatsCard: View {
    @ObservedObject var model: PillModel
    @State private var selectedID: UUID?
    @State private var chatToDelete: SavedChat?
    @State private var showingArchive = false

    private let pane = RoundedRectangle(cornerRadius: PillMetrics.nestedRadius(PillMetrics.responseBodyInset),
                                        style: .circular)
    private let control = RoundedRectangle(cornerRadius: 8, style: .circular)
    private let listWidth: CGFloat = 176
    private let splitGap: CGFloat = 8
    private let transcriptInset: CGFloat = 12
    private var transcriptWidth: CGFloat {
        PillMetrics.cardSize.width - 2 * PillMetrics.responseBodyInset - listWidth - splitGap - 2 * transcriptInset
    }
    private var visibleChats: [SavedChat] { showingArchive ? model.archivedChats : model.chats }
    private var selectedChat: SavedChat? { visibleChats.first { $0.id == selectedID } ?? visibleChats.first }

    init(model: PillModel) {
        self.model = model
        _selectedID = State(initialValue: model.currentChatID)
    }

    var body: some View {
        MetalCard {
            VStack(spacing: 8) {
                HStack {
                    Text(showingArchive ? "Chat Archive" : "Recent Chats").font(.inter(20))
                    Spacer()
                    if !model.archivedChats.isEmpty {
                        Button {
                            selectedID = nil
                            showingArchive.toggle()
                        } label: {
                            actionLabel(showingArchive ? "Recent Chats" : "Archive", icon: showingArchive ? "bubble.left" : "archivebox")
                        }
                        .buttonStyle(GlassPress())
                    }
                    if !showingArchive {
                        Button { model.newChat() } label: {
                            actionLabel("New Chat", icon: "plus")
                        }
                        .buttonStyle(GlassPress())
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 30)

                if let chat = selectedChat {
                    HStack(spacing: splitGap) {
                        chatList(selected: chat.id)
                        preview(chat)
                    }
                } else {
                    Label("No chats yet", systemImage: "bubble.left.and.bubble.right")
                        .font(.inter(15))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background { TintedGlass(shape: pane, tint: .black.opacity(0.60), recessed: true) }
                }
            }
            .padding(PillMetrics.responseBodyInset)
        }
        .onChange(of: model.chatProfile) { _, _ in
            selectedID = nil
            chatToDelete = nil
        }
        .alert("Delete this chat?", isPresented: Binding(
            get: { chatToDelete != nil },
            set: { if !$0 { chatToDelete = nil } }
        ), presenting: chatToDelete) { chat in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { delete(chat) }
        } message: { chat in
            Text("“\(String(chat.title.prefix(100)))” will be removed from Recent Chats.")
        }
    }

    private func chatList(selected: UUID) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(visibleChats) { chat in
                        Button { selectedID = chat.id } label: {
                            chatRow(chat, selected: chat.id == selected)
                        }
                        .buttonStyle(GlassPress())
                        .accessibilityAddTraits(chat.id == selected ? .isSelected : [])
                        .id(chat.id)
                    }
                }
                .padding(5)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onAppear { proxy.scrollTo(selected) }
        }
        .frame(width: listWidth)
        .background { TintedGlass(shape: pane, tint: .black.opacity(0.60), recessed: true) }
        .clipShape(pane)
    }

    private func chatRow(_ chat: SavedChat, selected: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: selected ? "bubble.left.fill" : "bubble.left")
                .font(.system(size: 11))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(chat.title).font(.inter(12, bold: selected)).lineLimit(1)
                Text(chat.updatedAt, format: .relative(presentation: .named))
                    .font(.inter(10)).foregroundStyle(.white.opacity(0.64)).lineLimit(1)
            }
        }
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        .background {
            if selected {
                TintedGlass(shape: control, tint: .white.opacity(0.16))
            }
        }
        .contentShape(control)
    }

    private func preview(_ chat: SavedChat) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 9) {
                    ForEach(chat.exchanges.indices, id: \.self) { index in
                        let exchange = chat.exchanges[index]
                        Text(exchange.prompt)
                            .font(.inter(12, bold: true))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(.white.opacity(0.12), in: control)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        MarkdownReplyView(text: ReplyMarkdown.format(exchange.reply, size: 12), width: transcriptWidth)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .textSelection(.enabled)
                .padding([.horizontal, .top], transcriptInset)
                .padding(.bottom, 18)
            }
            .id(chat.id)
            .defaultScrollAnchor(.bottom)
            .scrollBounceBehavior(.basedOnSize)
            .mask {
                LinearGradient(stops: [
                    .init(color: .white, location: 0),
                    .init(color: .white, location: 0.89),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }

            if showingArchive {
                Text("Read-only · Account unknown")
                    .font(.inter(11))
                    .foregroundStyle(.secondary)
                    .padding(8)
            } else {
                HStack {
                    Button(role: .destructive) { chatToDelete = chat } label: {
                        actionLabel("Delete Chat", icon: "trash")
                    }
                    Spacer()
                    Button { model.openChat(chat.id) } label: {
                        actionLabel("Open Chat", icon: "arrow.up.right")
                    }
                    .keyboardShortcut(.defaultAction)
                }
                .buttonStyle(GlassPress())
                .padding(6)
            }
        }
        .background { TintedGlass(shape: pane, tint: .black.opacity(0.65), recessed: true) }
        .clipShape(pane)
    }

    private func delete(_ chat: SavedChat) {
        let selected = selectedChat?.id == chat.id
        let index = model.chats.firstIndex { $0.id == chat.id } ?? 0
        model.deleteChat(chat.id)
        if selected {
            selectedID = model.chats.indices.contains(index) ? model.chats[index].id : model.chats.last?.id
        }
        chatToDelete = nil
    }

    private func actionLabel(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.inter(11, bold: true))
            .padding(.horizontal, 9)
            .frame(height: 25)
            .background { TintedGlass(shape: control, tint: .graphite.opacity(0.68)) }
            .contentShape(control)
    }
}
