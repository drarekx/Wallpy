import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Settings

struct SettingsPane: View {
    @ObservedObject private var localizer = Localizer.shared
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var manager = WallpaperManager.shared
    @ObservedObject private var library = VideoLibrary.shared
    @ObservedObject private var updater = Updater.shared
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var autoUpdate = Updater.shared.autoCheck

    private let columns = [GridItem(.adaptive(minimum: 420), spacing: 20, alignment: .top)]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(tr("Ajustes")).font(.system(size: 20, weight: .semibold))
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            Rectangle().fill(Theme.line).frame(height: 1)

            ScrollView {
                VStack(spacing: 20) {
                    screensCard
                    LazyVGrid(columns: columns, spacing: 20) {
                        languageCard
                        energyCard
                        soundCard
                        updatesCard
                        toolsCard
                    }
                }
                .padding(24)
                .frame(maxWidth: 1180)
            }
        }
    }

    private var screensCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("Pantallas")).font(.system(size: 14, weight: .semibold))
            DisplayArrangement(screens: manager.screens)
                .frame(height: 180)
                .background(Theme.window, in: RoundedRectangle(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: 0x26262A)) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 12)], spacing: 12) {
                ForEach(manager.screens) { screen in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(screen.name).foregroundStyle(Theme.text2)
                        Picker(screen.name, selection: assignment(for: screen.id)) {
                            Text(tr("Ninguno")).tag(UUID?.none)
                            ForEach(library.videos) { video in
                                Text(video.name).tag(UUID?.some(video.id))
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .wallpyCard()
    }

    private var languageCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Idioma")).font(.system(size: 14, weight: .semibold))
            SegmentedControl(options: AppLanguage.allCases.map { ($0.nativeName, $0) },
                             selection: $localizer.choice, expand: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .wallpyCard()
    }

    private var energyCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(tr("Ahorro de energía")).font(.system(size: 14, weight: .semibold)).padding(.bottom, 8)
            SwitchRow(title: tr("Pausar cuando las ventanas tapan el escritorio"),
                      detail: tr("Recomendado: no gasta nada si no lo ves"), isOn: $settings.pauseWhenCovered)
            divider
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("Sin cargador")).foregroundStyle(Theme.text)
                SegmentedControl(options: [(tr("Seguir"), BatteryMode.keepPlaying),
                                           (tr("Pausar"), .pause),
                                           (tr("Imagen fija"), .image)],
                                 selection: $settings.batteryMode, expand: true)
                if settings.batteryMode == .image {
                    let images = library.videos.filter(\.isImage)
                    if images.isEmpty {
                        Text(tr("Añade una imagen a la biblioteca para usarla aquí."))
                            .font(.system(size: 11)).foregroundStyle(Theme.warn)
                    } else {
                        Picker(tr("Imagen"), selection: $settings.batteryImageID) {
                            Text(tr("Elige una imagen")).tag(UUID?.none)
                            ForEach(images) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        Text(tr("Mientras no esté enchufado, las pantallas con vídeo muestran esta imagen y el vídeo deja de gastar."))
                            .font(.system(size: 11)).foregroundStyle(Theme.text3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.vertical, 8)
            divider
            SwitchRow(title: tr("Aplicar también en modo de bajo consumo"),
                      detail: manager.lowPowerMode ? tr("El modo de bajo consumo está activado") : nil,
                      isOn: $settings.lowPowerModeAsBattery)
            divider
            SwitchRow(title: tr("Pausar con batería baja"), isOn: $settings.pauseOnLowBattery)
            if settings.pauseOnLowBattery {
                Stepper(value: $settings.lowBatteryLevel, in: 5...90, step: 5) {
                    Text(tr("Por debajo de %d %%", settings.lowBatteryLevel)).foregroundStyle(Theme.text2)
                }
                .padding(.bottom, 6)
            }
            if let level = manager.power.batteryLevel {
                Text(tr("Batería: %d %% · %@", level, manager.power.onBattery ? tr("con batería") : tr("conectado")))
                    .font(.system(size: 11)).foregroundStyle(Theme.text3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .wallpyCard()
    }

    private var soundCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(tr("Sonido y escritorio")).font(.system(size: 14, weight: .semibold)).padding(.bottom, 12)
            HStack(spacing: 12) {
                Text(tr("Volumen")).foregroundStyle(Theme.text2).frame(width: 64, alignment: .leading)
                Slider(value: $settings.volume, in: 0...1)
                Text("\(Int((settings.volume * 100).rounded())) %")
                    .monospacedText().foregroundStyle(Theme.text2).frame(width: 44, alignment: .trailing)
            }
            .padding(.bottom, 8)
            divider
            SwitchRow(title: tr("Ocultar iconos del escritorio"), isOn: $settings.hideDesktopIcons)
            divider
            SwitchRow(title: tr("Abrir al iniciar sesión"), isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, enabled in
                    LoginItem.setEnabled(enabled)
                    launchAtLogin = LoginItem.isEnabled
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .wallpyCard()
    }

    private var updatesCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(tr("Actualizaciones")).font(.system(size: 14, weight: .semibold)).padding(.bottom, 8)
            SwitchRow(title: tr("Buscar actualizaciones automáticamente"), isOn: $autoUpdate)
                .onChange(of: autoUpdate) { _, value in updater.autoCheck = value }
            divider
            HStack {
                Text(tr("Versión ")).foregroundStyle(Theme.text2) + Text(Updater.currentVersion).font(.system(size: 13, design: .monospaced))
                Spacer()
                if updater.state != .idle { ProgressView().controlSize(.small) }
                Button(tr("Buscar ahora")) { Task { await updater.check(userInitiated: true) } }
                    .buttonStyle(WallpyButtonStyle(kind: .secondary, height: 30))
                    .disabled(updater.state != .idle)
            }
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .wallpyCard()
    }

    private var toolsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Herramientas")).font(.system(size: 14, weight: .semibold))
            ForEach([ExternalTool.ytDlp, .ffmpeg], id: \.rawValue) { tool in
                let installed = tool.url != nil
                HStack(spacing: 10) {
                    Circle().fill(installed ? Theme.ok : Theme.warn).frame(width: 8, height: 8)
                    Text(tool.rawValue)
                    Spacer()
                    Text(installed ? tr("Instalado") : tr("No instalado")).foregroundStyle(Theme.text3)
                }
            }
            Text(ExternalTool.missing.isEmpty
                 ? tr("Necesarios para descargar de YouTube, el editor de bucles y convertir GIF.")
                 : tr("Instálalos con: brew install yt-dlp ffmpeg"))
                .font(.system(size: 11)).foregroundStyle(Theme.text3)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .wallpyCard()
    }

    private var divider: some View {
        Rectangle().fill(Color(hex: 0x26262A)).frame(height: 1)
    }

    private func assignment(for screenID: String) -> Binding<UUID?> {
        Binding(get: { settings.assignments[screenID] },
                set: { settings.assignments[screenID] = $0 })
    }
}

/// Miniature of the display layout with each screen's current wallpaper.
private struct DisplayArrangement: View {
    let screens: [ScreenInfo]
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var library = VideoLibrary.shared

    var body: some View {
        GeometryReader { geo in
            let bounds = screens.reduce(NSRect.null) { $0.union($1.frame) }
            let scale = bounds.isEmpty ? 1 : min(geo.size.width / bounds.width, geo.size.height / bounds.height) * 0.85
            let offsetX = (geo.size.width - bounds.width * scale) / 2
            let offsetY = (geo.size.height - bounds.height * scale) / 2
            ZStack(alignment: .topLeading) {
                ForEach(screens) { screen in
                    let w = screen.frame.width * scale
                    let h = screen.frame.height * scale
                    let x = (screen.frame.minX - bounds.minX) * scale + offsetX
                    // AppKit's y axis grows upward; SwiftUI's grows downward.
                    let y = (bounds.maxY - screen.frame.maxY) * scale + offsetY
                    ZStack(alignment: .bottomLeading) {
                        if let video = library.video(id: settings.assignments[screen.id]) {
                            Thumbnail(url: video.thumbnailURL)
                        } else {
                            Theme.field
                        }
                        Text(screen.name)
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Theme.window.opacity(0.82), in: RoundedRectangle(cornerRadius: 5))
                            .padding(8)
                    }
                    .frame(width: w - 6, height: h - 6)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.lineStrong) }
                    .position(x: x + w / 2, y: y + h / 2)
                }
            }
        }
    }
}
