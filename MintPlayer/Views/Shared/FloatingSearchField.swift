import SwiftUI

extension EnvironmentValues {
    @Entry var isPlayerOverlayPresented = false
}

extension FocusedValues {
    @Entry var isLibrarySearchFocused: Binding<Bool>?
    @Entry var isFolderImporterPresented: Binding<Bool>?
}

extension View {
    func librarySearchable(isEnabled: Bool, text: Binding<String>, prompt: String) -> some View {
        modifier(LibrarySearchableModifier(isEnabled: isEnabled, text: text, prompt: prompt))
    }
}

private struct LibrarySearchableModifier: ViewModifier {
    let isEnabled: Bool
    @Binding var text: String
    let prompt: String

    @Environment(\.isPlayerOverlayPresented) private var isPlayerOverlayPresented
    @State private var draft = ""
    @State private var isFocused = false

    private var isActive: Bool {
        isEnabled && !isPlayerOverlayPresented
    }

    func body(content: Content) -> some View {
        content
            .background {
                if isActive {
                    ToolbarSearchAnchor(draft: $draft, isFocused: $isFocused, prompt: prompt)
                        .frame(width: 0, height: 0)
                }
            }
            .focusedSceneValue(\.isLibrarySearchFocused, isActive ? $isFocused : nil)
            .onAppear {
                if draft != text {
                    draft = text
                }
            }
            .onChange(of: text) { _, newValue in
                if newValue.isEmpty, !draft.isEmpty {
                    draft = ""
                }
            }
            .task(id: draft) {
                guard draft != text else { return }
                if draft.isEmpty {
                    text = ""
                    return
                }
                do {
                    try await Task.sleep(for: .milliseconds(200))
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                text = draft
            }
    }
}

private struct ToolbarSearchAnchor: View {
    @Binding var draft: String
    @Binding var isFocused: Bool
    let prompt: String

    @FocusState private var fieldFocused: Bool

    var body: some View {
        Color.clear
            .searchable(text: $draft, placement: .toolbar, prompt: prompt)
            .searchFocused($fieldFocused)
            .onChange(of: isFocused) { _, newValue in
                if fieldFocused != newValue {
                    fieldFocused = newValue
                }
            }
            .onChange(of: fieldFocused) { _, newValue in
                if isFocused != newValue {
                    isFocused = newValue
                }
            }
    }
}

struct SongSortButton: View {
    @Environment(SettingsManager.self) private var settings
    @Binding var sortOrder: [KeyPathComparator<Song>]

    var body: some View {
        Menu {
            sortOptions
        } label: {
            Label(settings.text(.sortSongs), systemImage: "line.3.horizontal.decrease")
        }
        .labelStyle(.iconOnly)
        .tint(Color.primary)
        .foregroundStyle(.primary)
        .help(settings.text(.sortSongs))
    }

    private var sortOptions: some View {
        Group {
            sortFieldButton(settings.text(.title), field: .title)
            sortFieldButton(settings.text(.artist), field: .artist)
            sortFieldButton(settings.text(.album), field: .album)
            sortFieldButton(settings.text(.duration), field: .duration)
            sortFieldButton(settings.text(.playCount), field: .playCount)
            sortFieldButton(settings.text(.dateAdded), field: .dateAdded)
            Divider()
            sortOrderButton(settings.text(.ascending), order: .forward)
            sortOrderButton(settings.text(.descending), order: .reverse)
        }
    }

    private func sortFieldButton(_ title: String, field: SongSortField) -> some View {
        Button {
            setSort(field, order: activeSortOrder)
        } label: {
            if activeSortField == field {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }

    private func sortOrderButton(_ title: String, order: Foundation.SortOrder) -> some View {
        Button {
            setSort(activeSortField, order: order)
        } label: {
            if activeSortOrder == order {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }

    private var activeSortField: SongSortField {
        guard let keyPath = sortOrder.first?.keyPath else { return .title }

        switch keyPath {
        case \Song.title:
            return .title
        case \Song.artist:
            return .artist
        case \Song.album:
            return .album
        case \Song.displayGenre:
            return .genre
        case \Song.fileType:
            return .type
        case \Song.duration:
            return .duration
        case \Song.playCount:
            return .playCount
        case \Song.dateAdded:
            return .dateAdded
        default:
            return .title
        }
    }

    private var activeSortOrder: Foundation.SortOrder {
        sortOrder.first?.order ?? .forward
    }

    private func setSort(_ field: SongSortField, order: Foundation.SortOrder) {
        switch field {
        case .title:
            sortOrder = [KeyPathComparator(\Song.title, order: order)]
        case .artist:
            sortOrder = [KeyPathComparator(\Song.artist, order: order)]
        case .album:
            sortOrder = [KeyPathComparator(\Song.album, order: order)]
        case .genre:
            sortOrder = [KeyPathComparator(\Song.displayGenre, order: order)]
        case .type:
            sortOrder = [KeyPathComparator(\Song.fileType, order: order)]
        case .duration:
            sortOrder = [KeyPathComparator(\Song.duration, order: order)]
        case .playCount:
            sortOrder = [KeyPathComparator(\Song.playCount, order: order)]
        case .dateAdded:
            sortOrder = [KeyPathComparator(\Song.dateAdded, order: order)]
        }
    }
}
