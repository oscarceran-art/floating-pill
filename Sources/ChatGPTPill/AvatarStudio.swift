import SwiftUI

enum AvatarColor: String, CaseIterable, Codable {
    case green, blue, violet, gold, pink, mint

    var hex: String {
        switch self {
        case .green: return "#22C55E"
        case .blue: return "#3B96FF"
        case .violet: return "#AD7DFF"
        case .gold: return "#FFB824"
        case .pink: return "#FC77A4"
        case .mint: return "#46DEC8"
        }
    }

    var swatch: Color {
        let rgb = UInt32(hex.dropFirst(), radix: 16) ?? 0
        return Color(red: Double((rgb >> 16) & 255) / 255,
                     green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

enum AvatarMaterial: String, CaseIterable, Codable {
    case flat, fluffy, glass
}

enum AvatarEyes: String, CaseIterable, Codable {
    case happy, neutral, small, large
}

struct AvatarShape: Decodable, Identifiable {
    let id: String
    let name: String

    static let catalog: [Self] = {
        guard let url = PillAssets.url("OpenBotAvatars/avatar-catalog.json"),
              let data = try? Data(contentsOf: url),
              let shapes = try? JSONDecoder().decode([Self].self, from: data) else { return [] }
        return shapes.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }()
}

struct AvatarProfile: Codable, Equatable {
    var name: String
    var shape: String
    var color: AvatarColor
    var material: AvatarMaterial = .flat
    var eyes: AvatarEyes = .happy

    var appearance: AvatarAppearance { AvatarAppearance(id: shape, color: color, material: material, eyes: eyes) }
}

struct AvatarStudio: View {
    @ObservedObject var model: PillModel
    private let slot: Personality
    @State private var draft: AvatarProfile

    init(model: PillModel) {
        let slot = model.personality
        self.model = model
        self.slot = slot
        _draft = State(initialValue: model.avatar(for: slot))
    }

    private let pane = RoundedRectangle(cornerRadius: PillMetrics.nestedRadius(16), style: .circular)
    private var name: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        MetalCard {
            VStack(spacing: 8) {
                Text("Avatar Studio")
                    .font(.inter(20, bold: true))
                    .frame(maxWidth: .infinity)
                HStack(spacing: 10) {
                    preview
                    editor
                }
                HStack(spacing: 10) {
                    let original = model.defaultAvatar(for: slot)
                    Button { draft = original } label: {
                        actionLabel("Reset Avatar", tint: .graphite.opacity(0.42))
                    }
                    .buttonStyle(GlassPress())
                    .disabled(draft == original)
                    .opacity(draft == original ? 0.44 : 1)
                    .help("Delete this slot’s customizations when you save")
                    Spacer()
                    Button { model.dismiss() } label: {
                        actionLabel("Cancel", tint: .graphite.opacity(0.42))
                    }
                    .buttonStyle(GlassPress())
                    Button { save() } label: {
                        actionLabel("Save and use", tint: .white.opacity(0.24))
                    }
                        .buttonStyle(GlassPress())
                        .keyboardShortcut(.defaultAction)
                        .disabled(name.isEmpty)
                        .opacity(name.isEmpty ? 0.44 : 1)
                }
                .font(.inter(13, bold: true))
            }
            .padding(16)
        }
    }

    private func actionLabel(_ title: String, tint: Color) -> some View {
        Text(title)
            .padding(.horizontal, 13)
            .frame(height: 27)
            .background { TintedGlass(shape: Capsule(), tint: tint) }
            .contentShape(Capsule())
    }

    private var preview: some View {
        VStack(spacing: 0) {
            OpenBotAvatarView(avatars: [draft.appearance], pointer: model.avatarPointer)
                .frame(width: 136, height: 136)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            Text(name.isEmpty ? "Preview" : name)
                .font(.inter(14, bold: true))
                .lineLimit(1)
                .padding(.horizontal, 8)
        }
        .frame(width: 156)
        .frame(maxHeight: .infinity)
        .background { TintedGlass(shape: pane, tint: .graphite.opacity(0.55)) }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 7) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Name").font(.inter(12, bold: true))
                TextField("Avatar name", text: $draft.name)
                    .textFieldStyle(.plain)
                    .font(.inter(16))
                    .padding(8)
                    .background {
                        Recess(shape: RoundedRectangle(cornerRadius: 8), tint: .black.opacity(0.36))
                    }
                    .onChange(of: draft.name) { _, value in
                        if value.count > 24 { draft.name = String(value.prefix(24)) }
                    }
            }
            HStack(spacing: 10) {
                Picker("Shape", selection: $draft.shape) {
                    ForEach(AvatarShape.catalog) { shape in
                        Text(shape.name).tag(shape.id)
                    }
                }
                Picker("Finish", selection: $draft.material) {
                    ForEach(AvatarMaterial.allCases, id: \.self) { material in
                        Text(material.rawValue.capitalized).tag(material)
                    }
                }
            }
            .pickerStyle(.menu)
            .font(.inter(12, bold: true))
            Picker("Eyes", selection: $draft.eyes) {
                ForEach(AvatarEyes.allCases, id: \.self) { eyes in
                    Text(eyes.rawValue.capitalized).tag(eyes)
                }
            }
            .pickerStyle(.menu)
            .font(.inter(12, bold: true))
            HStack(spacing: 8) {
                Text("Color").font(.inter(12, bold: true))
                ForEach(AvatarColor.allCases, id: \.self) { color in
                    Button { draft.color = color } label: {
                        Circle()
                            .fill(color.swatch)
                            .frame(width: 20, height: 20)
                            .padding(3)
                            .background {
                                Circle().strokeBorder(.white.opacity(draft.color == color ? 0.85 : 0.0), lineWidth: 1)
                            }
                            .contentShape(Circle())
                    }
                    .buttonStyle(GlassPress())
                    .accessibilityLabel(color.rawValue.capitalized)
                    .accessibilityAddTraits(draft.color == color ? .isSelected : [])
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { TintedGlass(shape: pane, tint: .graphite.opacity(0.68)) }
    }

    private func save() {
        guard !name.isEmpty else { return }
        draft.name = name
        model.saveAvatar(draft, for: slot)
    }
}
