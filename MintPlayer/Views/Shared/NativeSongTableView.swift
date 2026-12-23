import SwiftUI
import AppKit

struct NativeSongTableView: NSViewRepresentable {
    enum ColumnPreferenceScope: String {
        case home
        case songs
        case favorites
        case albumDetail
        case artistDetail
        case playlist
        case folder
        case none
    }

    enum Style: Equatable {
        case detailed
        case compactFolder

        var rowHeight: CGFloat {
            switch self {
            case .detailed:
                return 58
            case .compactFolder:
                return 28
            }
        }
    }

    @Environment(MusicLibrary.self) private var musicLibrary
    @Environment(SettingsManager.self) private var settings

    let songs: [Song]
    let style: Style
    var columnPreferenceScope: ColumnPreferenceScope = .songs
    var bottomContentInset: CGFloat = 0
    var isVerticalScrollEnabled: Bool = true
    var playlistId: UUID?
    @Binding var selectedSongIDs: Set<Song.ID>
    @Binding var sortOrder: [KeyPathComparator<Song>]
    let onPlay: (Song, [Song]) -> Void
    let onPlayNext: (Song) -> Void
    let onAddToQueue: (Song) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let tableView = InteractiveSongTableView()
        tableView.interactionDelegate = context.coordinator
        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator
        tableView.target = context.coordinator
        tableView.doubleAction = #selector(Coordinator.doubleClick(_:))
        tableView.allowsMultipleSelection = true
        tableView.allowsColumnReordering = true
        tableView.allowsColumnResizing = true
        tableView.style = .inset
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.selectionHighlightStyle = .regular
        tableView.setDraggingSourceOperationMask(.copy, forLocal: true)
        tableView.setDraggingSourceOperationMask(.copy, forLocal: false)

        let scrollView = InsetSongScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = false
        scrollView.documentView = tableView
        configureBackground(for: style, tableView: tableView, scrollView: scrollView)
        context.coordinator.configureContentInsets(scrollView)

        context.coordinator.tableView = tableView
        context.coordinator.configureColumns(for: style)
        context.coordinator.configureScrollBehavior(scrollView, for: style)
        context.coordinator.observeClipView(scrollView.contentView)
        context.coordinator.resizeColumnsToFit()
        context.coordinator.lastSongs = songs
        context.coordinator.syncSortDescriptorsToTable()
        context.coordinator.syncSelectionToTable()
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tableView = scrollView.documentView as? InteractiveSongTableView else { return }

        configureBackground(for: style, tableView: tableView, scrollView: scrollView)
        let configurationChanged = context.coordinator.currentStyle != style ||
            context.coordinator.currentColumnPreferenceScope != columnPreferenceScope
        let coordinator = context.coordinator
        let reloadAll: Bool
        if configurationChanged {
            coordinator.configureColumns(for: style)
            coordinator.configureScrollBehavior(scrollView, for: style)
            reloadAll = true
        } else {
            coordinator.configureScrollBehavior(scrollView, for: style)
            reloadAll = coordinator.updateColumnTitles()
        }
        coordinator.configureContentInsets(scrollView)
        coordinator.reloadSongs(in: tableView, reloadAll: reloadAll)
        coordinator.resizeColumnsToFit()
        coordinator.syncSortDescriptorsToTable()
        coordinator.syncSelectionToTable()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView scrollView: NSScrollView, context: Context) -> CGSize? {
        guard !isVerticalScrollEnabled, let tableView = scrollView.documentView as? NSTableView else {
            return nil
        }

        let headerHeight = scrollView.contentView.contentInsets.top > 0
            ? scrollView.contentView.contentInsets.top
            : (tableView.headerView?.frame.height ?? NativeSongTableMetrics.headerHeight)
        let bodyHeight: CGFloat
        if songs.isEmpty {
            bodyHeight = 0
        } else {
            let insetVerticalPadding: CGFloat = tableView.style == .inset ? 20 : 0
            let estimatedBodyHeight = insetVerticalPadding + CGFloat(songs.count) * (style.rowHeight + tableView.intercellSpacing.height)
            let measuredBodyHeight: CGFloat
            if tableView.numberOfRows == songs.count {
                let bottomPadding: CGFloat = tableView.style == .inset ? 10 : 0
                measuredBodyHeight = max(
                    tableView.fittingSize.height,
                    tableView.rect(ofRow: tableView.numberOfRows - 1).maxY + bottomPadding
                )
            } else {
                measuredBodyHeight = 0
            }
            bodyHeight = max(measuredBodyHeight, estimatedBodyHeight)
        }
        let height = headerHeight + bodyHeight + max(0, bottomContentInset)
        return CGSize(width: proposal.width ?? scrollView.bounds.width, height: height)
    }

    private func configureBackground(for style: Style, tableView: NSTableView, scrollView: NSScrollView) {
        switch style {
        case .detailed, .compactFolder:
            tableView.backgroundColor = .clear
            scrollView.drawsBackground = false
            scrollView.backgroundColor = .clear
            scrollView.contentView.drawsBackground = false
            scrollView.contentView.backgroundColor = .clear
        }
    }
}

@MainActor
private protocol SongTableInteractionDelegate: AnyObject {
    func selectRowForInteraction(_ row: Int)
}

@MainActor
private protocol SongTableHeaderMenuProvider: AnyObject {
    func columnVisibilityMenu() -> NSMenu?
}

final class NativeMusicTableRowView: NSTableRowView {
    private var hoverTrackingArea: NSTrackingArea?

    var showsAlternateBackground = false {
        didSet { needsDisplay = true }
    }

    // Keep AppKit's neutral selection color even when the table has keyboard focus.
    override var isEmphasized: Bool {
        get { false }
        set { super.isEmphasized = false }
    }

    override func drawBackground(in dirtyRect: NSRect) {
        guard !isSelected else { return }
        let opacity: CGFloat = isHovered ? 0.07 : (showsAlternateBackground ? 0.04 : 0)
        guard opacity > 0 else { return }
        NSColor.labelColor.withAlphaComponent(opacity).setFill()
        backgroundPath?.fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
        needsDisplay = true
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        needsDisplay = true
    }

    private var isHovered: Bool {
        guard let window, window.isKeyWindow else { return false }
        return visibleRect.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        NSColor.labelColor.withAlphaComponent(0.16).setFill()
        backgroundPath?.fill()
    }

    private var backgroundPath: NSBezierPath? {
        var rect = bounds
        if let clipView = enclosingScrollView?.contentView {
            // Columns can extend beyond the viewport; keep both rounded ends visible.
            let viewport = convert(clipView.bounds, from: clipView)
            rect = rect.intersection(NSRect(x: viewport.minX, y: bounds.minY, width: viewport.width, height: bounds.height))
        }
        rect = rect.insetBy(dx: 6, dy: 1)
        guard rect.width > 0, rect.height > 0 else { return nil }
        return NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
    }
}

private final class InteractiveSongTableView: NSTableView {
    weak var interactionDelegate: SongTableInteractionDelegate?

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let row = row(at: point)
        guard row >= 0 else { return nil }

        interactionDelegate?.selectRowForInteraction(row)
        return (interactionDelegate as? NativeSongTableView.Coordinator)?.menu(forRow: row)
    }
}

private final class InteractiveSongTableHeaderView: NSTableHeaderView {
    weak var menuProvider: SongTableHeaderMenuProvider?
    private let backgroundView = SongTableHeaderBackgroundView()
    private let contentView = SongTableHeaderContentView()
    private var isInvalidatingContent = false
    private var hoverTrackingArea: NSTrackingArea?
    private(set) var hoveredColumn = -1

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureSubviews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureSubviews()
    }

    override var isOpaque: Bool { false }
    override var allowsVibrancy: Bool { false }

    override var needsDisplay: Bool {
        didSet {
            if needsDisplay {
                invalidateContent()
            }
        }
    }

    override func setNeedsDisplay(_ invalidRect: NSRect) {
        super.setNeedsDisplay(invalidRect)
        invalidateContent()
    }

    override func layout() {
        super.layout()
        backgroundView.frame = bounds
        contentView.frame = bounds
        contentView.bounds = bounds
    }

    private func configureSubviews() {
        wantsLayer = true
        clipsToBounds = true
        backgroundView.material = .contentBackground
        backgroundView.blendingMode = .behindWindow
        backgroundView.state = .followsWindowActiveState
        backgroundView.frame = bounds
        backgroundView.autoresizingMask = [.width, .height]
        addSubview(backgroundView)

        // Keep foreground drawing in its own layer above the material, rather than
        // flattening header text into an ancestor beneath the visual effect view.
        contentView.headerView = self
        contentView.wantsLayer = true
        contentView.clipsToBounds = true
        contentView.layerContentsRedrawPolicy = .duringViewResize
        contentView.frame = bounds
        contentView.bounds = bounds
        contentView.autoresizingMask = [.width, .height]
        addSubview(contentView, positioned: .above, relativeTo: backgroundView)
        contentView.needsDisplay = true
    }

    private func invalidateContent() {
        guard !isInvalidatingContent else { return }
        isInvalidatingContent = true
        contentView.needsDisplay = true
        isInvalidatingContent = false
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let trackingArea = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea)
        hoverTrackingArea = trackingArea
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        updateHoveredColumn(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        updateHoveredColumn(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        hoveredColumn = -1
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        // Subviews draw the material and text; this native header still owns all interactions.
    }

    private func updateHoveredColumn(with event: NSEvent) {
        let column = column(at: convert(event.locationInWindow, from: nil))
        guard hoveredColumn != column else { return }
        hoveredColumn = column
        needsDisplay = true
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider?.columnVisibilityMenu()
    }
}

private final class SongTableHeaderContentView: NSView {
    weak var headerView: InteractiveSongTableHeaderView?

    override var isFlipped: Bool { headerView?.isFlipped ?? true }
    override var allowsVibrancy: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let headerView, let tableView = headerView.tableView else { return }
        for index in tableView.tableColumns.indices where index != headerView.draggedColumn {
            let rect = headerView.headerRect(ofColumn: index)
            guard rect.intersects(dirtyRect) else { continue }
            tableView.tableColumns[index].headerCell.draw(withFrame: rect, in: headerView)
        }

        if tableView.tableColumns.indices.contains(headerView.draggedColumn) {
            let rect = headerView.headerRect(ofColumn: headerView.draggedColumn)
                .offsetBy(dx: headerView.draggedDistance, dy: 0)
            tableView.tableColumns[headerView.draggedColumn].headerCell.draw(withFrame: rect, in: headerView)
        }
    }
}

private final class FlatSongTableHeaderCell: NSTableHeaderCell {
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        let headerView = controlView as? InteractiveSongTableHeaderView
        let tableView = headerView?.tableView
        let columnIndex = tableView?.tableColumns.firstIndex { $0.headerCell === self }
        let column = columnIndex.flatMap { tableView?.tableColumns[$0] }
        let sortDescriptor = tableView?.sortDescriptors.first
        let isSorted = column?.sortDescriptorPrototype?.key != nil &&
            column?.sortDescriptorPrototype?.key == sortDescriptor?.key

        if isHighlighted {
            NSColor.labelColor.withAlphaComponent(0.05).setFill()
            cellFrame.fill()
        }

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = alignment
        paragraphStyle.lineBreakMode = .byTruncatingTail
        let title = NSAttributedString(string: stringValue, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium),
            .foregroundColor: isSorted ? NSColor.labelColor : NSColor.secondaryLabelColor,
            .paragraphStyle: paragraphStyle
        ])
        var titleRect = cellFrame.insetBy(dx: 10, dy: 0)
        if isSorted {
            let indicatorRect = sortIndicatorRect(forBounds: cellFrame)
            titleRect.size.width = max(0, min(titleRect.maxX, indicatorRect.minX - 4) - titleRect.minX)
        }
        titleRect.size.width = max(0, titleRect.width)
        titleRect.size.height = min(cellFrame.height, ceil(title.size().height))
        titleRect.origin.y = cellFrame.midY - titleRect.height / 2
        title.draw(in: titleRect)

        if isSorted, let sortDescriptor {
            drawSortIndicator(withFrame: cellFrame, in: controlView, ascending: sortDescriptor.ascending, priority: 0)
        }

        if let columnIndex, let headerView,
           headerView.hoveredColumn == columnIndex || headerView.resizedColumn == columnIndex {
            let pixel = 1 / (controlView.window?.backingScaleFactor ?? 2)
            NSColor.labelColor.withAlphaComponent(0.12).setFill()
            NSRect(x: cellFrame.maxX - pixel, y: cellFrame.minY + 6, width: pixel, height: max(0, cellFrame.height - 12)).fill()
        }
    }

    override func highlight(_ flag: Bool, withFrame cellFrame: NSRect, in controlView: NSView) {
        isHighlighted = flag
        controlView.setNeedsDisplay(cellFrame)
    }
}

private final class InsetSongScrollView: NSScrollView {
    var desiredBottomContentInset: CGFloat = 0 {
        didSet {
            applyDesiredInsets()
        }
    }

    var allowsVerticalScrolling = true {
        didSet {
            hasVerticalScroller = allowsVerticalScrolling
            verticalScrollElasticity = allowsVerticalScrolling ? .automatic : .none
            applyDesiredInsets()
        }
    }

    override func scrollWheel(with event: NSEvent) {
        if !allowsVerticalScrolling {
            nextResponder?.scrollWheel(with: event)
            return
        }
        super.scrollWheel(with: event)
    }

    override func layout() {
        super.layout()
        applyDesiredInsets()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        applyDesiredInsets()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyDesiredInsets()
    }

    private func applyDesiredInsets() {
        automaticallyAdjustsContentInsets = false
        let inset = max(0, desiredBottomContentInset)
        let desiredInsets = NSEdgeInsets(top: 0, left: 0, bottom: inset, right: 0)

        if !contentInsets.isApproximatelyEqual(to: desiredInsets) {
            contentInsets = desiredInsets
        }

        let scrollerInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        if !self.scrollerInsets.isApproximatelyEqual(to: scrollerInsets) {
            self.scrollerInsets = scrollerInsets
        }

        let topOriginY = -contentView.contentInsets.top
        if !allowsVerticalScrolling, abs(contentView.bounds.origin.y - topOriginY) > 0.5 {
            var origin = contentView.bounds.origin
            origin.y = topOriginY
            contentView.scroll(to: origin)
            reflectScrolledClipView(contentView)
        }
    }
}

private final class SongTableHeaderBackgroundView: NSVisualEffectView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private extension NSEdgeInsets {
    func isApproximatelyEqual(to other: NSEdgeInsets) -> Bool {
        abs(top - other.top) < 0.5 &&
            abs(left - other.left) < 0.5 &&
            abs(bottom - other.bottom) < 0.5 &&
            abs(right - other.right) < 0.5
    }
}

private enum NativeSongColumn: String, CaseIterable {
    case song
    case title
    case artist
    case album
    case genre
    case type
    case duration
    case playCount
    case dateAdded
    case favorite
    case trackNumber
}

private enum NativeSongTableMetrics {
    static let rightSafeInset: CGFloat = 56
    static let durationTextWidth: CGFloat = 60
    static let playCountWidth: CGFloat = 76
    static let dateAddedWidth: CGFloat = 150
    static let favoriteWidth: CGFloat = 44
    static let detailedSongMinWidth: CGFloat = 76
    static let detailedArtistMinWidth: CGFloat = 44
    static let trackNumberWidth: CGFloat = 40
    static let headerHeight: CGFloat = 26
    static let maxHeaderColumnWidthRatio: CGFloat = 0.5
}

extension NativeSongTableView {
    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, SongTableInteractionDelegate, SongTableHeaderMenuProvider {
        var parent: NativeSongTableView
        fileprivate weak var tableView: InteractiveSongTableView?
        var currentStyle: Style?
        var currentColumnPreferenceScope: ColumnPreferenceScope?
        private var isConfiguringColumns = false
        var lastSongs: [Song] = []
        private var columnLanguage: AppLanguage?
        private var isSyncingSelection = false
        private var isApplyingColumnWidths = false
        private var isApplyingSortDescriptors = false
        private var songContextMenuController: SongContextMenuController?
        private var clipViewObservers: [NSObjectProtocol] = []

        init(parent: NativeSongTableView) {
            self.parent = parent
        }

        func configureColumns(for style: Style) {
            guard let tableView else { return }

            isConfiguringColumns = true
            defer { isConfiguringColumns = false }
            tableView.tableColumns.forEach { tableView.removeTableColumn($0) }
            tableView.rowHeight = style.rowHeight

            let headerView = InteractiveSongTableHeaderView(
                frame: NSRect(x: 0, y: 0, width: 0, height: NativeSongTableMetrics.headerHeight)
            )
            headerView.menuProvider = self
            tableView.headerView = headerView
            tableView.cornerView = nil
            visibleColumns(for: style).forEach { addVisibleColumn($0, for: style) }

            currentStyle = style
            currentColumnPreferenceScope = parent.columnPreferenceScope
            columnLanguage = parent.settings.effectiveLanguage
        }

        func updateColumnTitles() -> Bool {
            let language = parent.settings.effectiveLanguage
            guard let tableView, columnLanguage != language else { return false }
            columnLanguage = language

            for column in tableView.tableColumns {
                guard let id = NativeSongColumn(rawValue: column.identifier.rawValue) else { continue }
                column.title = title(for: id, style: parent.style)
            }
            tableView.headerView?.needsDisplay = true
            return true
        }

        func reloadSongs(in tableView: NSTableView, reloadAll: Bool) {
            let songs = parent.songs
            guard reloadAll || lastSongs != songs else { return }
            let previousSongs = lastSongs
            lastSongs = songs

            isSyncingSelection = true
            defer { isSyncingSelection = false }

            guard !reloadAll, previousSongs.elementsEqual(songs, by: { $0.id == $1.id }) else {
                tableView.reloadData()
                return
            }

            let changedRows = IndexSet(songs.indices.filter { previousSongs[$0] != songs[$0] })
            let columns = IndexSet(integersIn: 0..<tableView.numberOfColumns)
            tableView.reloadData(forRowIndexes: changedRows, columnIndexes: columns)
        }

        deinit {
            clipViewObservers.forEach(NotificationCenter.default.removeObserver)
        }

        func configureScrollBehavior(_ scrollView: NSScrollView, for style: Style) {
            // Folder columns can grow independently without being constrained by the last column.
            scrollView.hasHorizontalScroller = style == .compactFolder
            scrollView.autohidesScrollers = true
            if let insetScrollView = scrollView as? InsetSongScrollView {
                insetScrollView.allowsVerticalScrolling = parent.isVerticalScrollEnabled
            }
            tableView?.columnAutoresizingStyle = .noColumnAutoresizing
        }

        func configureContentInsets(_ scrollView: NSScrollView) {
            let inset = max(0, parent.bottomContentInset)
            if let insetScrollView = scrollView as? InsetSongScrollView {
                insetScrollView.desiredBottomContentInset = inset
            } else {
                scrollView.automaticallyAdjustsContentInsets = false
                scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: inset, right: 0)
                scrollView.scrollerInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
            }
        }

        func observeClipView(_ clipView: NSClipView) {
            clipViewObservers.forEach(NotificationCenter.default.removeObserver)
            clipViewObservers.removeAll()

            clipView.postsBoundsChangedNotifications = true
            clipView.postsFrameChangedNotifications = true

            for notificationName in [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification] {
                let observer = NotificationCenter.default.addObserver(
                    forName: notificationName,
                    object: clipView,
                    queue: .main
                ) { [weak self] _ in
                    guard let self else { return }
                    MainActor.assumeIsolated {
                        self.resizeColumnsToFit()
                        if let scrollView = self.tableView?.enclosingScrollView {
                            self.configureContentInsets(scrollView)
                        }
                        self.refreshVisibleRowHover()
                    }
                }
                clipViewObservers.append(observer)
            }
        }

        func refreshVisibleRowHover() {
            guard let tableView else { return }
            let visibleRows = tableView.rows(in: tableView.visibleRect)
            guard visibleRows.location != NSNotFound else { return }

            for row in visibleRows.location..<NSMaxRange(visibleRows) {
                tableView.rowView(atRow: row, makeIfNecessary: false)?.needsDisplay = true
            }
        }

        func resizeColumnsToFit() {
            guard !isConfiguringColumns, parent.style != .compactFolder,
                  let tableView,
                  let scrollView = tableView.enclosingScrollView
            else { return }

            let clipWidth = max(0, scrollView.contentView.bounds.width)
            let usableWidth = max(0, clipWidth - NativeSongTableMetrics.rightSafeInset)
            guard usableWidth > 1 else { return }
            tableView.setFrameSize(NSSize(width: usableWidth, height: tableView.frame.height))
            updateHeaderColumnMaxWidths()

            if hasSavedColumnWidths(for: parent.style) {
                return
            }

            switch parent.style {
            case .detailed:
                applyProgrammaticColumnWidths {
                    setColumnIfPresent(.duration, width: NativeSongTableMetrics.durationTextWidth)
                    setColumnIfPresent(.playCount, width: NativeSongTableMetrics.playCountWidth)
                    setColumnIfPresent(.dateAdded, width: NativeSongTableMetrics.dateAddedWidth)
                    setColumnIfPresent(.favorite, width: NativeSongTableMetrics.favoriteWidth)
                    setColumnIfPresent(.trackNumber, width: NativeSongTableMetrics.trackNumberWidth)
                }

                let fixedWidth = columnWidth(.duration) + columnWidth(.playCount) + columnWidth(.dateAdded) + columnWidth(.favorite) + columnWidth(.trackNumber)
                let remaining = max(0, usableWidth - fixedWidth)
                let hasArtist = column(.artist) != nil

                applyProgrammaticColumnWidths {
                    if hasArtist {
                        var artistWidth = min(max(remaining * 0.3, minWidth(.artist)), 280)
                        if remaining - artistWidth < minWidth(.song) {
                            artistWidth = max(minWidth(.artist), remaining - minWidth(.song))
                        }
                        let songWidth = max(remaining - artistWidth, minWidth(.song))
                        setColumn(.artist, width: artistWidth)
                        setColumn(.song, width: songWidth)
                    } else {
                        setColumn(.song, width: max(remaining, minWidth(.song)))
                    }
                }
            case .compactFolder:
                break
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            parent.songs.count
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            let identifier = NSUserInterfaceItemIdentifier("neutralSongRow")
            let rowView = tableView.makeView(withIdentifier: identifier, owner: self) as? NativeMusicTableRowView
                ?? NativeMusicTableRowView()
            rowView.identifier = identifier
            rowView.showsAlternateBackground = parent.style == .compactFolder && row.isMultiple(of: 2)
            return rowView
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard parent.songs.indices.contains(row), let column = tableColumn.flatMap({ NativeSongColumn(rawValue: $0.identifier.rawValue) }) else {
                return nil
            }

            let song = parent.songs[row]
            switch (parent.style, column) {
            case (.detailed, .song):
                return hostingView(DetailedNativeSongCell(song: song, albumName: parent.settings.albumName(song.album)))
            case (.detailed, .artist):
                return hostingView(TextCell(text: parent.settings.artistName(song.artist), weight: .semibold))
            case (.detailed, .duration):
                return hostingView(DurationCell(text: formatDuration(song.duration)))
            case (.detailed, .playCount):
                return hostingView(TextCell(text: "\(song.playCount)", color: .secondary, alignment: .center, monospaced: true))
            case (.detailed, .dateAdded):
                return hostingView(TextCell(text: formatDateAdded(song.dateAdded), color: .secondary, monospaced: true))
            case (.detailed, .favorite):
                return hostingView(FavoriteCell(isFavorite: song.isFavorite) { [weak self] in
                    self?.parent.musicLibrary.toggleFavorite(for: song.id)
                })
            case (.compactFolder, .title):
                return hostingView(TextCell(text: song.title))
            case (.compactFolder, .artist):
                return hostingView(TextCell(text: parent.settings.artistName(song.artist)))
            case (.compactFolder, .album):
                return hostingView(TextCell(text: parent.settings.albumName(song.album)))
            case (.compactFolder, .genre):
                let genre = (song.genre ?? "").isEmpty ? parent.settings.text(.unknownGenre) : song.displayGenre
                return hostingView(TextCell(text: genre, color: .secondary))
            case (.compactFolder, .type):
                return hostingView(TextCell(text: song.fileType, color: .secondary))
            case (.compactFolder, .duration):
                return hostingView(TextCell(text: formatDuration(song.duration, padded: true), color: .secondary, monospaced: true))
            case (.compactFolder, .playCount):
                return hostingView(TextCell(text: "\(song.playCount)", color: .secondary, alignment: .center, monospaced: true))
            case (.compactFolder, .dateAdded):
                return hostingView(TextCell(text: formatDateAdded(song.dateAdded), color: .secondary, monospaced: true))
            case (.compactFolder, .favorite):
                return hostingView(FavoriteCell(isFavorite: song.isFavorite) { [weak self] in
                    self?.parent.musicLibrary.toggleFavorite(for: song.id)
                })
            case (.detailed, .trackNumber):
                let trackNumber = song.trackNumber.flatMap { $0 > 0 ? String($0) : nil } ?? ""
                return hostingView(TextCell(text: trackNumber, color: .secondary, alignment: .leading, monospaced: true))
            default:
                return hostingView(EmptyView())
            }
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isSyncingSelection, let tableView else { return }
            parent.selectedSongIDs = Set(tableView.selectedRowIndexes.compactMap { row in
                parent.songs.indices.contains(row) ? parent.songs[row].id : nil
            })
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard !isApplyingSortDescriptors else { return }
            guard let descriptor = tableView.sortDescriptors.first else { return }
            let order: SortOrder = descriptor.ascending ? .forward : .reverse
            tableView.headerView?.needsDisplay = true

            switch descriptor.key {
            case "title":
                parent.sortOrder = [KeyPathComparator(\Song.title, order: order)]
            case "artist":
                parent.sortOrder = [KeyPathComparator(\Song.artist, order: order)]
            case "album":
                parent.sortOrder = [KeyPathComparator(\Song.album, order: order)]
            case "genre":
                parent.sortOrder = [KeyPathComparator(\Song.displayGenre, order: order)]
            case "type":
                parent.sortOrder = [KeyPathComparator(\Song.fileType, order: order)]
            case "duration":
                parent.sortOrder = [KeyPathComparator(\Song.duration, order: order)]
            case "playCount":
                parent.sortOrder = [KeyPathComparator(\Song.playCount, order: order)]
            case "dateAdded":
                parent.sortOrder = [KeyPathComparator(\Song.dateAdded, order: order)]
            case "trackNumber":
                parent.sortOrder = [KeyPathComparator(\Song.trackNumber, order: order)]
            default:
                break
            }
        }

        func syncSortDescriptorsToTable() {
            guard let tableView else { return }
            let descriptors = sortDescriptor(for: parent.sortOrder).map { [$0] } ?? []
            guard tableView.sortDescriptors != descriptors else { return }
            isApplyingSortDescriptors = true
            tableView.sortDescriptors = descriptors
            tableView.headerView?.needsDisplay = true
            isApplyingSortDescriptors = false
        }

        func tableViewColumnDidResize(_ notification: Notification) {
            guard !isConfiguringColumns, !isApplyingColumnWidths else { return }
            saveColumnWidths(for: parent.style)
        }

        func tableViewColumnDidMove(_ notification: Notification) {
            guard !isConfiguringColumns else { return }
            saveVisibleColumns(visibleColumnsFromTable(), for: parent.style)
            saveColumnWidths(for: parent.style)
        }

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            guard parent.songs.indices.contains(row) else { return nil }
            if !tableView.isRowSelected(row) {
                selectRowForInteraction(row)
            }
            return SongDragPayload.pasteboardItem(for: parent.songs[row])
        }

        func selectRowForInteraction(_ row: Int) {
            guard let tableView, parent.songs.indices.contains(row) else { return }

            if !tableView.isRowSelected(row) {
                tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                tableViewSelectionDidChange(Notification(name: NSTableView.selectionDidChangeNotification, object: tableView))
            }
        }

        func menu(forRow row: Int) -> NSMenu {
            selectRowForInteraction(row)
            let selectedSongs = selectedSongs()
            let controller = SongContextMenuController(
                songs: selectedSongs,
                queueSongs: parent.songs,
                playlists: parent.musicLibrary.playlists,
                playlistId: parent.playlistId,
                settings: parent.settings,
                enabledActions: .tableActions,
                onPlay: parent.onPlay,
                onPlayNext: parent.onPlayNext,
                onAddToQueue: parent.onAddToQueue,
                onAddToPlaylist: { [weak self] songs, playlistId in
                    self?.parent.musicLibrary.addSongsToPlaylist(songs, playlistId: playlistId)
                },
                onBlockSongs: { [weak self] ids in
                    guard let self, let records = self.parent.musicLibrary.blockSongs(withIds: ids) else { return }
                    self.parent.selectedSongIDs.subtract(records.keys)
                },
                onRemoveFromPlaylist: { [weak self] ids, playlistId in
                    guard let self,
                          self.parent.musicLibrary.removeSongsFromPlaylist(songIds: ids, playlistId: playlistId) != nil else { return }
                    self.parent.selectedSongIDs.subtract(ids)
                }
            )
            songContextMenuController = controller
            return controller.makeMenu()
        }

        @objc func doubleClick(_ sender: NSTableView) {
            let row = sender.clickedRow >= 0 ? sender.clickedRow : sender.selectedRow
            guard row >= 0, parent.songs.indices.contains(row) else { return }
            if !sender.isRowSelected(row) {
                selectRowForInteraction(row)
            }

            let songs = selectedSongs()
            guard let firstSong = songs.first ?? (parent.songs.indices.contains(row) ? parent.songs[row] : nil) else { return }
            parent.onPlay(firstSong, parent.songs)
        }

        func syncSelectionToTable() {
            guard let tableView else { return }
            let indexes = IndexSet(parent.songs.indices.filter { parent.selectedSongIDs.contains(parent.songs[$0].id) })
            guard indexes != tableView.selectedRowIndexes else { return }

            isSyncingSelection = true
            tableView.selectRowIndexes(indexes, byExtendingSelection: false)
            isSyncingSelection = false
        }

        func columnVisibilityMenu() -> NSMenu? {
            let menu = NSMenu(title: parent.settings.text(.columns))
            for column in configurableColumns(for: parent.style) {
                let item = NSMenuItem(
                    title: title(for: column, style: parent.style),
                    action: #selector(toggleColumnVisibility(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = column.rawValue
                item.state = isColumnVisible(column, for: parent.style) ? .on : .off
                item.isEnabled = column != primaryColumn(for: parent.style)
                menu.addItem(item)
            }
            return menu
        }

        @objc private func toggleColumnVisibility(_ sender: NSMenuItem) {
            guard let rawValue = sender.representedObject as? String,
                  let column = NativeSongColumn(rawValue: rawValue),
                  column != primaryColumn(for: parent.style)
            else { return }

            var orderedVisibleColumns = visibleColumnsFromTable()
            if orderedVisibleColumns.isEmpty {
                orderedVisibleColumns = visibleColumns(for: parent.style)
            }

            if orderedVisibleColumns.contains(column) {
                orderedVisibleColumns.removeAll { $0 == column }
            } else {
                orderedVisibleColumns.append(column)
            }

            let primaryColumn = primaryColumn(for: parent.style)
            if !orderedVisibleColumns.contains(primaryColumn) {
                orderedVisibleColumns.insert(primaryColumn, at: 0)
            }

            saveColumnWidths(for: parent.style)
            saveVisibleColumns(orderedVisibleColumns, for: parent.style)
            configureColumns(for: parent.style)
            tableView?.reloadData()
            resizeColumnsToFit()
            syncSelectionToTable()
        }

        private func addVisibleColumn(_ id: NativeSongColumn, for style: Style) {
            guard isColumnVisible(id, for: style) else { return }
            addColumn(
                id,
                title: title(for: id, style: style),
                width: defaultWidth(for: id, style: style),
                minWidth: minWidth(for: id, style: style),
                sortKey: sortKey(for: id)
            )
        }

        private func addColumn(_ id: NativeSongColumn, title: String, width: CGFloat, minWidth: CGFloat, sortKey: String? = nil) {
            guard let tableView else { return }
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id.rawValue))
            column.headerCell = FlatSongTableHeaderCell(textCell: title)
            column.title = title
            column.headerCell.alignment = headerAlignment(for: id)
            column.minWidth = minWidth
            column.maxWidth = max(minWidth, headerColumnMaxWidth())
            column.width = min(column.maxWidth, max(minWidth, savedColumnWidth(for: id, style: parent.style) ?? width))
            column.resizingMask = .userResizingMask

            if let sortKey {
                let isStringSort = ["title", "artist", "album", "genre", "type"].contains(sortKey)
                column.sortDescriptorPrototype = NSSortDescriptor(
                    key: sortKey,
                    ascending: true,
                    selector: isStringSort ? #selector(NSString.localizedCaseInsensitiveCompare(_:)) : nil
                )
            }

            tableView.addTableColumn(column)
        }

        private func headerAlignment(for id: NativeSongColumn) -> NSTextAlignment {
            switch id {
            case .favorite, .playCount:
                return .center
            default:
                return .left
            }
        }

        private func column(_ id: NativeSongColumn) -> NSTableColumn? {
            tableView?.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(id.rawValue))
        }

        private func updateHeaderColumnMaxWidths() {
            guard let tableView else { return }

            let maxWidth = headerColumnMaxWidth()
            applyProgrammaticColumnWidths {
                for column in tableView.tableColumns {
                    let adjustedMaxWidth = max(column.minWidth, maxWidth)
                    column.maxWidth = adjustedMaxWidth
                    if column.width > adjustedMaxWidth {
                        column.width = adjustedMaxWidth
                    }
                }
            }
        }

        private func headerColumnMaxWidth() -> CGFloat {
            let screenWidth = tableView?.window?.screen?.visibleFrame.width ?? NSScreen.main?.visibleFrame.width ?? 0
            guard screenWidth > 0 else { return CGFloat.greatestFiniteMagnitude }
            return floor(screenWidth * NativeSongTableMetrics.maxHeaderColumnWidthRatio)
        }

        private func setColumn(_ id: NativeSongColumn, width: CGFloat) {
            guard let column = column(id) else { return }
            column.width = min(column.maxWidth, max(column.minWidth, width))
        }

        private func setColumnIfPresent(_ id: NativeSongColumn, width: CGFloat) {
            guard column(id) != nil else { return }
            setColumn(id, width: width)
        }

        private func columnWidth(_ id: NativeSongColumn) -> CGFloat {
            column(id)?.width ?? 0
        }

        private func minWidth(_ id: NativeSongColumn) -> CGFloat {
            column(id)?.minWidth ?? 0
        }

        private func applyProgrammaticColumnWidths(_ operation: () -> Void) {
            isApplyingColumnWidths = true
            operation()
            isApplyingColumnWidths = false
        }

        private func configurableColumns(for style: Style) -> [NativeSongColumn] {
            switch style {
            case .detailed:
                return [.trackNumber, .favorite, .song, .duration, .artist, .playCount, .dateAdded]
            case .compactFolder:
                return [.title, .artist, .album, .genre, .type, .duration, .playCount, .dateAdded, .favorite]
            }
        }

        private func defaultVisibleColumns(for style: Style) -> [NativeSongColumn] {
            switch style {
            case .detailed:
                switch parent.columnPreferenceScope {
                case .albumDetail:
                    return [.trackNumber, .favorite, .song, .duration, .playCount]
                case .artistDetail:
                    return [.favorite, .song, .duration, .playCount]
                default:
                    return [.favorite, .song, .duration, .artist, .playCount]
                }
            case .compactFolder:
                return [.title, .artist, .album, .genre, .type, .duration]
            }
        }

        private func visibleColumns(for style: Style) -> [NativeSongColumn] {
            guard let key = columnPreferenceKey(for: style),
                  let storedValues = AppConfiguration.sharedUserDefaults.stringArray(forKey: key)
            else {
                return defaultVisibleColumns(for: style)
            }

            let allColumns = configurableColumns(for: style)
            var seenColumns = Set<NativeSongColumn>()
            var orderedColumns = storedValues.compactMap(NativeSongColumn.init(rawValue:)).filter { column in
                allColumns.contains(column) && seenColumns.insert(column).inserted
            }
            let primaryColumn = primaryColumn(for: style)
            if !orderedColumns.contains(primaryColumn) {
                orderedColumns.insert(primaryColumn, at: 0)
            }

            if orderedColumns.isEmpty {
                return defaultVisibleColumns(for: style)
            }

            return orderedColumns
        }

        private func saveVisibleColumns(_ columns: [NativeSongColumn], for style: Style) {
            guard let key = columnPreferenceKey(for: style) else { return }
            AppConfiguration.sharedUserDefaults.set(columns.map(\.rawValue), forKey: key)
        }

        private func isColumnVisible(_ column: NativeSongColumn, for style: Style) -> Bool {
            visibleColumns(for: style).contains(column)
        }

        private func primaryColumn(for style: Style) -> NativeSongColumn {
            switch style {
            case .detailed:
                return .song
            case .compactFolder:
                return .title
            }
        }

        private func columnPreferenceKey(for style: Style) -> String? {
            guard parent.columnPreferenceScope != .none else {
                return nil
            }
            return AppConfiguration.userDefaultsKey("songTable.visibleColumns.\(parent.columnPreferenceScope.rawValue)")
        }

        private func columnWidthPreferenceKey(for style: Style) -> String? {
            guard parent.columnPreferenceScope != .none else {
                return nil
            }
            return AppConfiguration.userDefaultsKey("songTable.columnWidths.\(parent.columnPreferenceScope.rawValue)")
        }

        private func savedColumnWidths(for style: Style) -> [String: CGFloat] {
            guard let key = columnWidthPreferenceKey(for: style),
                  let storedWidths = AppConfiguration.sharedUserDefaults.dictionary(forKey: key) as? [String: Double]
            else { return [:] }

            return storedWidths.mapValues { CGFloat($0) }
        }

        private func hasSavedColumnWidths(for style: Style) -> Bool {
            !savedColumnWidths(for: style).isEmpty
        }

        private func savedColumnWidth(for column: NativeSongColumn, style: Style) -> CGFloat? {
            savedColumnWidths(for: style)[column.rawValue]
        }

        private func saveColumnWidths(for style: Style) {
            guard let tableView, let key = columnWidthPreferenceKey(for: style) else { return }

            var widths = savedColumnWidths(for: style).mapValues { Double($0) }
            for tableColumn in tableView.tableColumns {
                guard let column = NativeSongColumn(rawValue: tableColumn.identifier.rawValue) else { continue }
                widths[column.rawValue] = Double(max(tableColumn.minWidth, tableColumn.width))
            }
            AppConfiguration.sharedUserDefaults.set(widths, forKey: key)
        }

        private func visibleColumnsFromTable() -> [NativeSongColumn] {
            guard let tableView else { return visibleColumns(for: parent.style) }
            return tableView.tableColumns.compactMap { NativeSongColumn(rawValue: $0.identifier.rawValue) }
        }

        private func title(for column: NativeSongColumn, style: Style) -> String {
            switch (style, column) {
            case (.detailed, .trackNumber):
                return parent.settings.text(.columnTrackNumber)
            case (.detailed, .song):
                return parent.settings.text(.columnSong)
            case (.detailed, .artist):
                return parent.settings.text(.columnArtist)
            case (.detailed, .duration):
                return parent.settings.text(.columnDuration)
            case (.detailed, .playCount):
                return parent.settings.text(.columnPlayCount)
            case (.detailed, .dateAdded):
                return parent.settings.text(.columnDateAdded)
            case (.detailed, .favorite):
                return parent.settings.text(.columnFavorite)
            case (.compactFolder, .title):
                return parent.settings.text(.columnTitle)
            case (.compactFolder, .artist):
                return parent.settings.text(.columnArtist)
            case (.compactFolder, .album):
                return parent.settings.text(.columnAlbum)
            case (.compactFolder, .genre):
                return parent.settings.text(.columnGenre)
            case (.compactFolder, .type):
                return parent.settings.text(.columnType)
            case (.compactFolder, .duration):
                return parent.settings.text(.columnDuration)
            case (.compactFolder, .playCount):
                return parent.settings.text(.columnPlayCount)
            case (.compactFolder, .dateAdded):
                return parent.settings.text(.columnDateAdded)
            case (.compactFolder, .favorite):
                return parent.settings.text(.columnFavorite)
            default:
                return ""
            }
        }

        private func defaultWidth(for column: NativeSongColumn, style: Style) -> CGFloat {
            switch (style, column) {
            case (.detailed, .trackNumber):
                return NativeSongTableMetrics.trackNumberWidth
            case (.detailed, .song):
                return 420
            case (.detailed, .artist):
                return 260
            case (_, .duration):
                return style == .compactFolder ? 84 : NativeSongTableMetrics.durationTextWidth
            case (_, .playCount):
                return NativeSongTableMetrics.playCountWidth
            case (_, .dateAdded):
                return NativeSongTableMetrics.dateAddedWidth
            case (_, .favorite):
                return NativeSongTableMetrics.favoriteWidth
            case (.compactFolder, .title):
                return 320
            case (.compactFolder, .artist):
                return 180
            case (.compactFolder, .album):
                return 200
            case (.compactFolder, .genre):
                return 120
            case (.compactFolder, .type):
                return 70
            default:
                return 80
            }
        }

        private func minWidth(for column: NativeSongColumn, style: Style) -> CGFloat {
            switch (style, column) {
            case (.detailed, .trackNumber):
                return NativeSongTableMetrics.trackNumberWidth
            case (.detailed, .song):
                return NativeSongTableMetrics.detailedSongMinWidth
            case (.detailed, .artist):
                return NativeSongTableMetrics.detailedArtistMinWidth
            case (_, .duration):
                return style == .compactFolder ? 72 : NativeSongTableMetrics.durationTextWidth
            case (_, .playCount):
                return 68
            case (_, .dateAdded):
                return 118
            case (_, .favorite):
                return NativeSongTableMetrics.favoriteWidth
            case (.compactFolder, .title):
                return 220
            case (.compactFolder, .artist):
                return 140
            case (.compactFolder, .album):
                return 140
            case (.compactFolder, .genre):
                return 90
            case (.compactFolder, .type):
                return 56
            default:
                return 40
            }
        }

        private func sortKey(for column: NativeSongColumn) -> String? {
            switch column {
            case .song, .title:
                return "title"
            case .artist:
                return "artist"
            case .album:
                return "album"
            case .genre:
                return "genre"
            case .type:
                return "type"
            case .duration:
                return "duration"
            case .playCount:
                return "playCount"
            case .dateAdded:
                return "dateAdded"
            case .favorite:
                return nil
            case .trackNumber:
                return "trackNumber"
            }
        }

        private func sortDescriptor(for sortOrder: [KeyPathComparator<Song>]) -> NSSortDescriptor? {
            guard let comparator = sortOrder.first,
                  let key = sortKey(for: comparator.keyPath)
            else { return nil }

            let isStringSort = ["title", "artist", "album", "genre", "type"].contains(key)
            return NSSortDescriptor(
                key: key,
                ascending: comparator.order == .forward,
                selector: isStringSort ? #selector(NSString.localizedCaseInsensitiveCompare(_:)) : nil
            )
        }

        private func sortKey(for keyPath: PartialKeyPath<Song>) -> String? {
            switch keyPath {
            case \Song.title:
                return "title"
            case \Song.artist:
                return "artist"
            case \Song.album:
                return "album"
            case \Song.displayGenre:
                return "genre"
            case \Song.fileType:
                return "type"
            case \Song.duration:
                return "duration"
            case \Song.playCount:
                return "playCount"
            case \Song.dateAdded:
                return "dateAdded"
            case \Song.trackNumber:
                return "trackNumber"
            default:
                return nil
            }
        }

        private func selectedSongs() -> [Song] {
            guard let tableView else {
                return parent.songs.filter { parent.selectedSongIDs.contains($0.id) }
            }

            let songsFromTableSelection = tableView.selectedRowIndexes.compactMap { row in
                parent.songs.indices.contains(row) ? parent.songs[row] : nil
            }

            if !songsFromTableSelection.isEmpty {
                return songsFromTableSelection
            }

            let row = tableView.selectedRow
            return parent.songs.indices.contains(row) ? [parent.songs[row]] : []
        }

        private func hostingView<V: View>(_ view: V) -> NSView {
            let hostingView = NSHostingView(rootView: view)
            hostingView.sizingOptions = []
            return hostingView
        }
    }
}

@MainActor
final class SongContextMenuController: NSObject {
    enum Action: Hashable {
        case play
        case playNext
        case addToQueue
        case addToPlaylist
        case showInFinder
        case removeFromPlaylist
        case blockSong
    }

    let songs: [Song]
    let queueSongs: [Song]
    let playlists: [Playlist]
    let playlistId: UUID?
    let settings: SettingsManager
    let enabledActions: Set<Action>
    let onPlay: ((Song, [Song]) -> Void)?
    let onPlayNext: ((Song) -> Void)?
    let onAddToQueue: ((Song) -> Void)?
    let onAddToPlaylist: ([Song], UUID) -> Void
    let onBlockSongs: (Set<Song.ID>) -> Void
    let onRemoveFromPlaylist: (Set<Song.ID>, UUID) -> Void

    init(
        songs: [Song],
        queueSongs: [Song] = [],
        playlists: [Playlist],
        playlistId: UUID? = nil,
        settings: SettingsManager,
        enabledActions: Set<Action>,
        onPlay: ((Song, [Song]) -> Void)? = nil,
        onPlayNext: ((Song) -> Void)? = nil,
        onAddToQueue: ((Song) -> Void)? = nil,
        onAddToPlaylist: @escaping ([Song], UUID) -> Void,
        onBlockSongs: @escaping (Set<Song.ID>) -> Void,
        onRemoveFromPlaylist: @escaping (Set<Song.ID>, UUID) -> Void = { _, _ in }
    ) {
        self.songs = songs
        self.queueSongs = queueSongs
        self.playlists = playlists
        self.playlistId = playlistId
        self.settings = settings
        self.enabledActions = enabledActions
        self.onPlay = onPlay
        self.onPlayNext = onPlayNext
        self.onAddToQueue = onAddToQueue
        self.onAddToPlaylist = onAddToPlaylist
        self.onBlockSongs = onBlockSongs
        self.onRemoveFromPlaylist = onRemoveFromPlaylist
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()

        if enabledActions.contains(.play) {
            menu.addItem(menuItem(settings.text(.play), systemImage: "play.fill", action: #selector(playSongs)))
        }
        if enabledActions.contains(.playNext) {
            menu.addItem(menuItem(settings.text(.playNext), systemImage: "text.line.first.and.arrowtriangle.forward", action: #selector(playNext)))
        }
        if enabledActions.contains(.addToQueue) {
            menu.addItem(menuItem(settings.text(.addToQueue), systemImage: "text.badge.plus", action: #selector(addToQueue)))
        }

        if enabledActions.contains(.addToPlaylist), !playlists.isEmpty {
            let playlistTitle = settings.text(.addToPlaylist)
            let playlistItem = NSMenuItem(title: playlistTitle, action: nil, keyEquivalent: "")
            configureMenuImage(playlistItem, systemImage: "music.note.list")

            let submenu = NSMenu()
            for playlist in playlists {
                let item = menuItem(playlist.name, systemImage: "music.note.list", action: #selector(addToPlaylist(_:)))
                item.representedObject = playlist.id.uuidString
                submenu.addItem(item)
            }
            menu.setSubmenu(submenu, for: playlistItem)
            menu.addItem(playlistItem)
        }

        if enabledActions.contains(.showInFinder) || enabledActions.contains(.removeFromPlaylist) || enabledActions.contains(.blockSong) {
            if !menu.items.isEmpty {
                menu.addItem(.separator())
            }
            if enabledActions.contains(.showInFinder) {
                menu.addItem(menuItem(settings.text(.showInFinder), systemImage: "folder", action: #selector(showInFinder)))
            }
            if enabledActions.contains(.removeFromPlaylist), playlistId != nil {
                menu.addItem(menuItem(settings.text(.removeFromPlaylist), systemImage: "minus.circle", action: #selector(removeFromPlaylist)))
            }
            if enabledActions.contains(.blockSong) {
                menu.addItem(menuItem(settings.text(.blockSong), systemImage: "eye.slash", action: #selector(blockSongs)))
            }
        }

        return menu
    }

    private func menuItem(_ title: String, systemImage: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = !songs.isEmpty
        configureMenuImage(item, systemImage: systemImage)
        return item
    }

    private func configureMenuImage(_ item: NSMenuItem, systemImage: String) {
        item.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: item.title)
        if #available(macOS 27.0, *) {
            // Invoke the public property through KVC so the project also builds with the macOS 26 SDK.
            item.setValue(1, forKey: "preferredImageVisibility")
        }
    }

    @objc private func playSongs() {
        guard let firstSong = songs.first else { return }
        onPlay?(firstSong, queueSongs)
    }

    @objc private func playNext() {
        guard let onPlayNext else { return }
        songs.forEach(onPlayNext)
    }

    @objc private func addToQueue() {
        guard let onAddToQueue else { return }
        songs.forEach(onAddToQueue)
    }

    @objc private func addToPlaylist(_ sender: NSMenuItem) {
        guard let idString = sender.representedObject as? String,
              let id = UUID(uuidString: idString)
        else { return }
        onAddToPlaylist(songs, id)
    }

    @objc private func showInFinder() {
        guard let firstSong = songs.first else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: firstSong.path)])
    }

    @objc private func blockSongs() {
        onBlockSongs(Set(songs.map(\.id)))
    }

    @objc private func removeFromPlaylist() {
        guard let playlistId else { return }
        onRemoveFromPlaylist(Set(songs.map(\.id)), playlistId)
    }
}

extension Set where Element == SongContextMenuController.Action {
    static let tableActions: Self = [
        .play,
        .playNext,
        .addToQueue,
        .addToPlaylist,
        .showInFinder,
        .removeFromPlaylist,
        .blockSong
    ]
}

private struct DetailedNativeSongCell: View {
    let song: Song
    let albumName: String

    var body: some View {
        HStack(spacing: 12) {
            ArtworkImage(path: song.coverPath, cornerRadius: 6, targetSize: CGSize(width: 38, height: 38))
                .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 3) {
                Text(song.title)
                    .font(.headline)
                    .lineLimit(1)
                Text(albumName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
        .padding(.horizontal, 4)
    }
}

private struct TextCell: View {
    let text: String
    var color: HierarchicalShapeStyle = .primary
    var weight: Font.Weight = .regular
    var alignment: Alignment = .leading
    var monospaced = false

    var body: some View {
        Text(text)
            .font(.headline.weight(weight))
            .foregroundStyle(color)
            .lineLimit(1)
            .if(monospaced) { $0.monospacedDigit() }
            .frame(maxWidth: .infinity, minHeight: 24, alignment: alignment)
            .padding(.horizontal, 4)
    }
}

private struct DurationCell: View {
    let text: String
    var color: HierarchicalShapeStyle = .primary

    var body: some View {
        Text(text)
            .font(.headline)
            .foregroundStyle(color)
            .lineLimit(1)
            .monospacedDigit()
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
            .padding(.horizontal, 4)
    }
}

private struct FavoriteCell: View {
    let isFavorite: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isFavorite ? "heart.fill" : "heart")
                .font(.headline.weight(.semibold))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(.primary)
                .frame(width: 24, height: 24)
        }
        .buttonStyle(MintPlainIconButtonStyle())
        .frame(maxWidth: .infinity, minHeight: 24, alignment: .center)
    }
}

private func formatDuration(_ duration: TimeInterval, padded: Bool = false) -> String {
    let minutes = Int(duration) / 60
    let seconds = Int(duration) % 60
    return String(format: padded ? "%02d:%02d" : "%d:%02d", minutes, seconds)
}

private func formatDateAdded(_ date: Date) -> String {
    NativeSongDateFormatter.shared.string(from: date)
}

private enum NativeSongDateFormatter {
    static let shared: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter
    }()
}

private extension View {
    @ViewBuilder
    func `if`<Content: View>(_ condition: Bool, transform: (Self) -> Content) -> some View {
        if condition {
            transform(self)
        } else {
            self
        }
    }
}
