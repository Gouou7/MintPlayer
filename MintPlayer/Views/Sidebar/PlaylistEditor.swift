import SwiftUI

struct PlaylistEditorDraft: Identifiable {
    let id = UUID()
    let playlistId: UUID?
    var name: String
    var description: String

    static func create(defaultName: String) -> PlaylistEditorDraft {
        PlaylistEditorDraft(
            playlistId: nil,
            name: defaultName,
            description: ""
        )
    }

    static func edit(_ playlist: Playlist) -> PlaylistEditorDraft {
        PlaylistEditorDraft(
            playlistId: playlist.id,
            name: playlist.name,
            description: playlist.description
        )
    }
}

struct PlaylistEditorSheet: View {
    @Environment(SettingsManager.self) private var settings

    let draft: PlaylistEditorDraft
    let onCancel: () -> Void
    let onSave: (String, String) -> Void

    @State private var name: String
    @State private var description: String

    init(
        draft: PlaylistEditorDraft,
        onCancel: @escaping () -> Void,
        onSave: @escaping (String, String) -> Void
    ) {
        self.draft = draft
        self.onCancel = onCancel
        self.onSave = onSave
        _name = State(initialValue: draft.name)
        _description = State(initialValue: draft.description)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(editorTitle)
                .font(.title2.bold())

            VStack(alignment: .leading, spacing: 8) {
                Text(settings.text(.name))
                    .font(.headline)
                    .foregroundStyle(.secondary)

                TextField(settings.text(.playlistName), text: $name)
                    .textFieldStyle(.roundedBorder)
                    .font(.title3)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(settings.text(.description))
                    .font(.headline)
                    .foregroundStyle(.secondary)

                TextField(settings.text(.playlistDescriptionHint), text: $description, axis: .vertical)
                    .lineLimit(8...12)
                    .font(.body)
                    .textFieldStyle(.plain)
                    .accessibilityLabel(settings.text(.description))
                    .padding(12)
                    .frame(minHeight: 210, alignment: .topLeading)
                    .background(Color(.textBackgroundColor).opacity(0.72))
                    .clipShape(.rect(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
                    }
            }

            HStack(spacing: 12) {
                Spacer()

                Button(settings.text(.cancel), action: onCancel)
                    .keyboardShortcut(.cancelAction)

                Button(confirmTitle) {
                    onSave(
                        name.trimmingCharacters(in: .whitespacesAndNewlines),
                        description.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(26)
        .frame(width: 560, height: 440)
    }

    private var editorTitle: String {
        draft.playlistId == nil ? settings.text(.newPlaylist) : settings.text(.editPlaylist)
    }

    private var confirmTitle: String {
        draft.playlistId == nil ? settings.text(.create) : settings.text(.save)
    }
}
