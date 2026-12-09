import AVKit
import SwiftUI

// MARK: - Views

enum EditorColors {
    static let panel = Theme.sidebar
    static let background = Theme.editorBackground
    static let track = Theme.control
    static let range = Theme.accent
    static let playhead = Theme.playhead
}

struct EditorRootView: View {
    @ObservedObject var model: EditorModel
    let onClose: () -> Void
    @ObservedObject private var localizer = Localizer.shared

    var body: some View {
        VStack(spacing: 0) {
            EditorHeader(model: model)
            Rectangle().fill(Theme.line).frame(height: 1)
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    MonitorView(model: model)
                    Rectangle().fill(Theme.line).frame(height: 1)
                    TransportBar(model: model)
                    Rectangle().fill(Theme.line).frame(height: 1)
                    EditorTimelineView(model: model, thumbnails: model.thumbnails)
                }
                Rectangle().fill(Theme.line).frame(width: 1)
                InspectorView(model: model, onClose: onClose)
                    .frame(width: 330)
            }
        }
        .id(localizer.language)
        .background(EditorColors.background)
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
    }
}

private struct EditorHeader: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "scissors").foregroundStyle(Theme.accentText)
            Text(tr("Editor de bucle")).fontWeight(.semibold)
            Text(model.baseName).foregroundStyle(Theme.text3).lineLimit(1)
            Spacer()
            Text("\(model.info.width)×\(model.info.height) · \(Int(model.info.fps.rounded())) fps · \(model.timecode(model.duration))")
                .monospacedText(size: 11)
                .foregroundStyle(Theme.text3)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 16)
        .frame(height: 40)
        .background(Theme.sidebar)
    }
}

private struct MonitorView: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            PlayerViewRepresentable(player: model.player)
            HStack(spacing: 8) {
                if model.currentTime >= model.inPoint && model.currentTime <= model.outPoint {
                    Text(tr("DENTRO DEL BUCLE"))
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(EditorColors.range.opacity(0.85), in: RoundedRectangle(cornerRadius: 3))
                }
                Text("\(model.info.width)×\(model.info.height) · \(Int(model.info.fps.rounded())) fps")
                    .font(.caption2).foregroundStyle(.white.opacity(0.7))
            }
            .padding(10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { model.togglePlay() }
    }
}

private struct TransportBar: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        HStack(spacing: 14) {
            Text(model.timecode(model.currentTime))
                .font(.system(size: 20, weight: .medium, design: .monospaced))
                .foregroundStyle(EditorColors.range)
                .frame(width: 150, alignment: .leading)

            Spacer()

            Group {
                iconButton("arrow.left.to.line", tr("Ir a la entrada (↑)")) { model.goToIn() }
                iconButton("backward.frame", tr("Fotograma anterior (←)")) { model.step(frames: -1) }
                Button { model.togglePlay() } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.window)
                        .frame(width: 44, height: 34)
                        .background(Theme.text, in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .help(tr("Reproducir / pausa (Espacio)"))
                iconButton("forward.frame", tr("Fotograma siguiente (→)")) { model.step(frames: 1) }
                iconButton("arrow.right.to.line", tr("Ir a la salida (↓)")) { model.goToOut() }
            }

            Divider().frame(height: 20)

            Button { model.markIn() } label: { Label(tr("Entrada"), systemImage: "chevron.left.to.line") }
                .help(tr("Marcar entrada (I)"))
            Button { model.markOut() } label: { Label(tr("Salida"), systemImage: "chevron.right.to.line") }
                .help(tr("Marcar salida (O)"))
            Toggle(isOn: $model.loopRange) { Label(tr("Repetir tramo"), systemImage: "repeat") }
                .toggleStyle(.button)
                .help(tr("Reproducir solo entre entrada y salida (L)"))

            Spacer()

            VStack(alignment: .trailing, spacing: 1) {
                Text(tr("Duración del bucle")).font(.caption2).foregroundStyle(.secondary)
                Text(String(format: "%.2f s", model.options.crossfade > 0 && model.rangeLength > model.options.crossfade * 2.5
                            ? model.rangeLength - model.options.crossfade : model.rangeLength))
                    .font(.system(.body, design: .monospaced))
            }
            .frame(width: 150, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(EditorColors.panel)
    }

    private func iconButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 24, height: 24) }
            .buttonStyle(.borderless)
            .help(help)
    }
}

// MARK: Player

private struct PlayerViewRepresentable: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.videoGravity = .resizeAspect
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }
}
