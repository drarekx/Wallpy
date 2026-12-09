import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum LibrarySection: Hashable {
    case library, schedule, overlays, originals, settings
}

/// Main window: sidebar + the selected section, in the editor's dark style.
struct LibraryView: View {
    @State private var section: LibrarySection = .library
    @State private var editorSource: EditorSource?
    @ObservedObject private var localizer = Localizer.shared

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(section: $section)
            Rectangle().fill(Theme.line).frame(width: 1)
            Group {
                switch section {
                case .library: LibraryPane(editorSource: $editorSource, openSchedule: { section = .schedule })
                case .schedule: SchedulePane()
                case .overlays: OverlaysPane()
                case .originals: OriginalsPane(editorSource: $editorSource)
                case .settings: SettingsPane()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .id(localizer.language)
        .background(Theme.window)
        .foregroundStyle(Theme.text)
        .font(.system(size: 13))
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        .frame(minWidth: 960, minHeight: 600)
        .sheet(item: $editorSource) { source in
            EditorSheet(source: source) { editorSource = nil }
        }
    }
}

// MARK: - Sidebar

private struct Sidebar: View {
    @Binding var section: LibrarySection
    @ObservedObject private var library = VideoLibrary.shared
    @ObservedObject private var originals = OriginalsLibrary.shared
    @ObservedObject private var manager = WallpaperManager.shared
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 7)
                    .fill(Theme.accentFill)
                    .frame(width: 28, height: 28)
                    .overlay {
                        Image(systemName: "play.rectangle").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    }
                Text("Wallpy").font(.system(size: 16, weight: .semibold))
            }
            .padding(.horizontal, 8)

            VStack(spacing: 2) {
                navItem(tr("Biblioteca"), "square.grid.2x2", .library, count: library.videos.count)
                navItem(tr("Programación"), "calendar.badge.clock", .schedule, count: nil)
                navItem(tr("Elementos"), "clock", .overlays, count: nil)
                navItem(tr("Originales"), "film", .originals, count: originals.originals.count)
                navItem(tr("Ajustes"), "slider.horizontal.3", .settings, count: nil)
            }

            if !manager.screens.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel(tr("Pantallas")).padding(.horizontal, 10)
                    if settings.momentsEnabled {
                        HStack(spacing: 6) {
                            Image(systemName: manager.currentMoment.symbol).foregroundStyle(Theme.accentText)
                            Text(manager.currentMoment.title).fontWeight(.medium)
                            Text(settings.rangeLabel(for: manager.currentMoment)).monospacedText(size: 11).foregroundStyle(Theme.text3)
                        }
                        .font(.system(size: 12))
                        .padding(.horizontal, 10)
                    }
                    ForEach(manager.screens) { screen in
                        let video = library.video(id: manager.displayed[screen.id])
                        HStack(spacing: 10) {
                            Group {
                                if let video {
                                    Thumbnail(url: video.thumbnailURL)
                                } else {
                                    Theme.field
                                }
                            }
                            .frame(width: 44, height: 25)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.lineStrong) }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(screen.name).fontWeight(.medium).lineLimit(1)
                                Text(video?.name ?? tr("Sin fondo"))
                                    .font(.system(size: 11)).foregroundStyle(Theme.text3).lineLimit(1)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                    }
                }
            }

            Spacer()

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Circle().fill(statusColor).frame(width: 8, height: 8)
                    Text(statusTitle).fontWeight(.medium)
                }
                Text(statusDetail)
                    .font(.system(size: 11)).foregroundStyle(Theme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    settings.pausedManually.toggle()
                } label: {
                    Label(settings.pausedManually ? tr("Reanudar fondos") : tr("Pausar fondos"),
                          systemImage: settings.pausedManually ? "play.fill" : "pause.fill")
                }
                .buttonStyle(WallpyButtonStyle(kind: .secondary, height: 30, fullWidth: true))
            }
            .padding(12)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line) }

            Text(tr("Versión %@", Updater.currentVersion))
                .font(.system(size: 11)).foregroundStyle(Theme.text3)
                .padding(.horizontal, 10)
        }
        .padding(.horizontal, 12)
        .padding(.top, 20)
        .padding(.bottom, 16)
        .frame(width: 230)
        .frame(maxHeight: .infinity)
        .background(Theme.sidebar)
    }

    private var statusColor: Color {
        switch manager.status {
        case .playing: return Theme.ok
        case .idle: return Theme.text3
        default: return Theme.warn
        }
    }

    private var statusTitle: String {
        switch manager.status {
        case .playing: return tr("Reproduciendo")
        case .idle: return tr("Sin fondos de vídeo")
        case .imageOnBattery: return tr("Imagen fija")
        default: return tr("En pausa")
        }
    }

    private var statusDetail: String {
        switch manager.status {
        case .playing, .idle:
            return settings.pauseWhenCovered ? tr("Se pausa cuando las ventanas tapan el escritorio.") : tr("Se reproduce siempre.")
        case .pausedManually: return tr("Pausado desde el menú.")
        case .pausedOnBattery: return tr("Sin cargador: los vídeos vuelven al enchufarlo.")
        case .imageOnBattery: return tr("Sin cargador: se muestra la imagen elegida.")
        case .pausedLowBattery: return tr("Batería baja.")
        case .pausedHot: return tr("El Mac está muy caliente; se reanuda al enfriarse.")
        }
    }

    private func navItem(_ title: String, _ symbol: String, _ target: LibrarySection, count: Int?) -> some View {
        let selected = section == target
        return Button { section = target } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 13))
                    .foregroundStyle(selected ? Theme.accentText : Theme.text2)
                    .frame(width: 18)
                Text(title).fontWeight(selected ? .medium : .regular)
                Spacer()
                if let count {
                    Text("\(count)").font(.system(size: 11)).foregroundStyle(selected ? Color(hex: 0xA9B8DD) : Theme.text3)
                }
            }
            .foregroundStyle(selected ? .white : Color(hex: 0xC7C7CC))
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(selected ? Theme.navSelected : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
