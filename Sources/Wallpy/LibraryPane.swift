import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Library

private enum MediaFilter: Hashable { case all, videos, images }

struct LibraryPane: View {
    @Binding var editorSource: EditorSource?
    let openSchedule: () -> Void
    @ObservedObject private var library = VideoLibrary.shared
    @ObservedObject private var manager = WallpaperManager.shared
    @ObservedObject private var settings = Settings.shared
    @State private var selection: Video.ID?
    @State private var filter: MediaFilter = .all
    @State private var search = ""
    @State private var dropTargeted = false
    @State private var errors: [String] = []
    @State private var pendingDelete: Video?

    private let columns = [GridItem(.adaptive(minimum: 210, maximum: 320), spacing: 20)]


    private var visibleVideos: [Video] {
        library.videos.filter { video in
            switch filter {
            case .all: break
            case .videos: if video.isImage { return false }
            case .images: if !video.isImage { return false }
            }
            let query = search.trimmingCharacters(in: .whitespaces)
            return query.isEmpty || video.name.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                header
                Rectangle().fill(Theme.line).frame(height: 1)
                if library.videos.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 20) {
                            ForEach(visibleVideos) { video in
                                VideoCard(video: video,
                                          selected: selection == video.id,
                                          inUse: !screensUsing(video).isEmpty,
                                          moments: settings.moments(using: video.id))
                                    .onTapGesture(count: 2) { manager.setVideoOnAllScreens(video) }
                                    .simultaneousGesture(TapGesture().onEnded { selection = video.id })
                                    .contextMenu { menu(for: video) }
                            }
                            Button(action: openPanel) {
                                VStack(spacing: 8) {
                                    Image(systemName: "plus").font(.system(size: 20))
                                    Text(tr("Arrastra vídeos o imágenes aquí"))
                                }
                                .foregroundStyle(Theme.text2)
                                .frame(maxWidth: .infinity)
                                .aspectRatio(16 / 9, contentMode: .fit)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 10)
                                        .strokeBorder(Theme.lineStrong, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(24)
                    }
                }
            }
            .frame(maxWidth: .infinity)

            if let video = selectedVideo {
                Rectangle().fill(Theme.line).frame(width: 1)
                Inspector(video: video, editorSource: $editorSource, openSchedule: openSchedule,
                          onDelete: { requestDelete(video) })
                    .id(video.id)
                    .frame(width: 320)
            }
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                    .background(Theme.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted, perform: handleDrop)
        .onAppear { if selection == nil { selection = library.videos.first?.id } }
        .alert(tr("No se pudieron añadir algunos archivos"),
               isPresented: Binding(get: { !errors.isEmpty }, set: { if !$0 { errors = [] } })) {
            Button(tr("OK")) { errors = [] }
        } message: {
            Text(errors.joined(separator: "\n"))
        }
        .confirmationDialog(tr("Este fondo está en uso. ¿Seguro que quieres eliminarlo?"),
                            isPresented: Binding(get: { pendingDelete != nil },
                                                 set: { if !$0 { pendingDelete = nil } })) {
            Button(tr("Eliminar"), role: .destructive) {
                if let video = pendingDelete { delete(video) }
                pendingDelete = nil
            }
        }
    }

    private var selectedVideo: Video? { library.video(id: selection) }

    private var header: some View {
        HStack(spacing: 12) {
            Text(tr("Biblioteca")).font(.system(size: 20, weight: .semibold))
            if library.importing > 0 {
                ProgressView().controlSize(.small)
                Text(tr("Importando…")).foregroundStyle(Theme.text2)
            }
            Spacer()
            SegmentedControl(options: [(tr("Todo"), MediaFilter.all), (tr("Vídeos"), .videos), (tr("Imágenes"), .images)],
                             selection: $filter)
            WallpyTextField(placeholder: tr("Buscar"), text: $search, icon: "magnifyingglass")
                .frame(width: 190)
            Button { editorSource = .youtube } label: {
                Label(tr("Desde YouTube…"), systemImage: "arrow.down.to.line")
            }
            .buttonStyle(.wallpySecondary)
            Button(action: openPanel) { Label(tr("Añadir…"), systemImage: "plus") }
                .buttonStyle(.wallpyPrimary)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "play.rectangle.on.rectangle")
                .font(.system(size: 44))
                .foregroundStyle(Theme.text3)
            Text(tr("Arrastra vídeos o imágenes aquí")).font(.system(size: 16, weight: .semibold))
            Text(tr("Vídeos: MP4, MOV, M4V. Imágenes: JPG, PNG, HEIC, WebP, TIFF. Los GIF se convierten en vídeo."))
                .foregroundStyle(Theme.text2)
            HStack(spacing: 10) {
                Button(tr("Desde YouTube…")) { editorSource = .youtube }.buttonStyle(.wallpySecondary)
                Button(tr("Añadir…"), action: openPanel).buttonStyle(.wallpyPrimary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func menu(for video: Video) -> some View {
        Button(tr("Poner en todas las pantallas")) { manager.setVideoOnAllScreens(video) }
        if manager.screens.count > 1 {
            ForEach(manager.screens) { screen in
                Button(tr("Poner en %@", screen.name)) { manager.setVideo(video, onScreen: screen.id) }
            }
        }
        Divider()
        if !video.isImage {
            Button(tr("Recortar y optimizar…")) { editorSource = .library(video) }
        }
        Button(tr("Mostrar en Finder")) { NSWorkspace.shared.activateFileViewerSelecting([video.url]) }
        Button(tr("Eliminar"), role: .destructive) { requestDelete(video) }
    }

    /// Screens showing this wallpaper right now (after the schedule and battery rules).
    private func screensUsing(_ video: Video) -> [String] {
        manager.screens.filter { manager.displayed[$0.id] == video.id }.map(\.name)
    }

    private func requestDelete(_ video: Video) {
        if library.isInUse(video) {
            pendingDelete = video
        } else {
            delete(video)
        }
    }

    private func delete(_ video: Video) {
        let index = library.videos.firstIndex(of: video)
        library.delete(video)
        if selection == video.id {
            selection = index.flatMap { library.videos.indices.contains($0) ? library.videos[$0].id : library.videos.last?.id }
        }
    }

    private func openPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = VideoLibrary.allowedTypes
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = tr("Añadir")
        guard panel.runModal() == .OK else { return }
        importURLs(panel.urls)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let group = DispatchGroup()
        var urls: [URL] = []
        let lock = NSLock()
        for provider in providers {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url {
                    lock.lock(); urls.append(url); lock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue: .main) { importURLs(urls) }
        return true
    }

    private func importURLs(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task { @MainActor in
            let failures = await library.importVideos(urls)
            if !failures.isEmpty { errors = failures }
            if let first = library.videos.first { selection = first.id }
            // Nothing on screen yet: use the first import right away.
            if settings.assignments.isEmpty, let first = library.videos.first {
                manager.setVideoOnAllScreens(first)
            }
        }
    }
}

private struct VideoCard: View {
    let video: Video
    let selected: Bool
    let inUse: Bool
    var moments: [DayMoment] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Thumbnail(url: video.thumbnailURL)
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .topLeading) {
                    if inUse { badge(dot: Theme.ok, tr("En uso")) }
                }
                .overlay(alignment: .topTrailing) {
                    if video.isImage {
                        Image(systemName: "photo")
                            .font(.system(size: 11, weight: .medium))
                            .frame(width: 24, height: 24)
                            .background(Theme.window.opacity(0.82), in: RoundedRectangle(cornerRadius: 6))
                            .padding(8)
                            .accessibilityLabel(tr("Imagen"))
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if video.width < 1280 && video.height < 1280 {
                        Label(tr("Resolución baja"), systemImage: "exclamationmark.triangle")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.warn)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Theme.window.opacity(0.82), in: RoundedRectangle(cornerRadius: 6))
                            .padding(8)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(selected ? Theme.accent : .clear, lineWidth: 2)
                        .padding(-4)
                }
            Text(video.name).fontWeight(.medium).lineLimit(1)
            HStack {
                Text(video.resolutionLabel)
                Spacer()
                ForEach(moments) { moment in
                    Image(systemName: moment.symbol)
                        .foregroundStyle(Theme.accentText)
                        .help(moment.title)
                        .accessibilityLabel(moment.title)
                }
                Text(video.durationLabel)
            }
            .font(.system(size: 11))
            .foregroundStyle(Theme.text3)
        }
        .contentShape(Rectangle())
    }

    private func badge(dot: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(dot).frame(width: 6, height: 6)
            Text(text)
        }
        .font(.system(size: 11, weight: .semibold))
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Theme.window.opacity(0.82), in: RoundedRectangle(cornerRadius: 6))
        .padding(8)
    }
}

/// Details and actions for the selected wallpaper.
private struct Inspector: View {
    let video: Video
    @Binding var editorSource: EditorSource?
    let openSchedule: () -> Void
    let onDelete: () -> Void

    private struct Slot: Hashable {
        let moment: DayMoment
        let screen: String
    }

    /// Where this wallpaper is scheduled, moment by moment.
    private var scheduledSlots: [Slot] {
        DayMoment.allCases.flatMap { moment in
            manager.screens
                .filter { settings.assignment(screen: $0.id, moment: moment) == video.id }
                .map { Slot(moment: moment, screen: $0.name) }
        }
    }
    @ObservedObject private var manager = WallpaperManager.shared
    @ObservedObject private var settings = Settings.shared
    @State private var name = ""

    private var fileSize: String {
        let bytes = (try? video.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Thumbnail(url: video.thumbnailURL)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("Nombre")).font(.system(size: 11)).foregroundStyle(Theme.text3)
                    WallpyTextField(placeholder: tr("Nombre"), text: $name) { commitName() }
                        .onChange(of: name) { _, _ in commitName() }
                }

                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                    GridRow {
                        meta(tr("Tipo"), video.isImage ? tr("Imagen") : tr("Vídeo"))
                        meta(tr("Resolución"), video.resolutionLabel, mono: true)
                    }
                    GridRow {
                        meta(tr("Duración"), video.isImage ? "—" : video.durationLabel, mono: true)
                        meta(tr("Tamaño"), fileSize, mono: true)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(tr("En pantalla"))
                    ForEach(manager.screens) { screen in
                        let active = settings.assignments[screen.id] == video.id
                        Button {
                            manager.setVideo(active ? nil : video, onScreen: screen.id)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "display")
                                    .foregroundStyle(active ? Theme.accentText : Theme.text2)
                                Text(screen.name).frame(maxWidth: .infinity, alignment: .leading)
                                if active {
                                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.accentText)
                                }
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .background(active ? Theme.accentSoft : Theme.field, in: RoundedRectangle(cornerRadius: Theme.radius))
                            .overlay {
                                RoundedRectangle(cornerRadius: Theme.radius)
                                    .strokeBorder(active ? Theme.accentBorder : Color(hex: 0x2F2F33))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(tr("Momentos del día"))
                    let slots = scheduledSlots
                    if slots.isEmpty {
                        Text(tr("No está programado en ningún momento."))
                            .font(.system(size: 12)).foregroundStyle(Theme.text3)
                    } else {
                        ForEach(slots, id: \.self) { slot in
                            HStack(spacing: 8) {
                                Image(systemName: slot.moment.symbol).foregroundStyle(Theme.accentText).frame(width: 16)
                                Text(slot.moment.title).fontWeight(.medium)
                                Text(slot.screen).foregroundStyle(Theme.text2).lineLimit(1)
                            }
                            .font(.system(size: 12))
                        }
                    }
                    Button(action: openSchedule) {
                        Label(tr("Abrir programación"), systemImage: "calendar.badge.clock")
                    }
                    .buttonStyle(WallpyButtonStyle(kind: .secondary, height: 30, fullWidth: true))
                }

                VStack(spacing: 8) {
                    Button(tr("Poner en todas las pantallas")) { manager.setVideoOnAllScreens(video) }
                        .buttonStyle(WallpyButtonStyle(kind: .primary, height: 38, fullWidth: true))
                    if !video.isImage {
                        Button { editorSource = .library(video) } label: {
                            Label(tr("Recortar y optimizar…"), systemImage: "scissors")
                        }
                        .buttonStyle(WallpyButtonStyle(kind: .secondary, height: 34, fullWidth: true))
                    }
                    HStack(spacing: 8) {
                        Button(tr("Mostrar en Finder")) { NSWorkspace.shared.activateFileViewerSelecting([video.url]) }
                            .buttonStyle(WallpyButtonStyle(kind: .ghost, height: 32, fullWidth: true))
                        IconButton(symbol: "trash", label: tr("Eliminar de la biblioteca"), kind: .danger, action: onDelete)
                            .frame(width: 40)
                    }
                }
                .padding(.top, 4)
            }
            .padding(20)
        }
        .background(Theme.sidebar)
        .onAppear { name = video.name }
    }

    private func commitName() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed != video.name else { return }
        VideoLibrary.shared.rename(video, to: trimmed)
    }

    private func meta(_ title: String, _ value: String, mono: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 11)).foregroundStyle(Theme.text3)
            if mono {
                Text(value).monospacedText()
            } else {
                Text(value).font(.system(size: 12))
            }
        }
    }
}

struct Thumbnail: View {
    let url: URL
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Theme.field
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "film").foregroundStyle(Theme.text3)
            }
        }
        .task(id: url) { image = NSImage(contentsOf: url) }
    }
}
