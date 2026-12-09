import AVKit
import SwiftUI

// MARK: Inspector

struct InspectorView: View {
    @ObservedObject var model: EditorModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    ForEach(Array(model.clips.enumerated()), id: \.element.id) { index, clip in
                        ClipRow(model: model, clip: clip, number: index + 1)
                    }
                    Button {
                        model.addClip()
                    } label: {
                        Label(tr("Nuevo tramo en el cabezal (N)"), systemImage: "plus")
                    }
                    .buttonStyle(.borderless)
                } header: {
                    Text(tr("Tramos (%d)", model.clips.count))
                } footer: {
                    Text(tr("Haz tantos fondos como quieras del mismo vídeo. Cada tramo se exporta como un fondo independiente."))
                        .font(.caption).foregroundStyle(.secondary)
                }

                if let index = model.selectedIndex {
                    Section(tr("Tramo seleccionado")) {
                        TextField(tr("Nombre"), text: Binding(
                            get: { model.clips[safe: index]?.name ?? "" },
                            set: { model.renameSelected($0) }))
                        LabeledContent(tr("Entrada")) {
                            Text(model.timecode(model.inPoint)).font(.system(.body, design: .monospaced))
                        }
                        LabeledContent(tr("Salida")) {
                            Text(model.timecode(model.outPoint)).font(.system(.body, design: .monospaced))
                        }
                        LabeledContent(tr("Duración")) {
                            Text(String(format: "%.2f s", model.rangeLength)).font(.system(.body, design: .monospaced))
                        }
                    }
                }

                Section(tr("Bucle y optimización (todos los tramos)")) {
                    Picker(tr("Fundido"), selection: $model.options.crossfade) {
                        Text(tr("Sin fundido")).tag(0.0)
                        Text(tr("0,5 s")).tag(0.5)
                        Text("1 s").tag(1.0)
                        Text("2 s").tag(2.0)
                    }
                    Picker(tr("Resolución"), selection: $model.options.maxShortSide) {
                        Text(tr("Original")).tag(Int?.none)
                        Text("4K").tag(Int?.some(2160))
                        Text("1440p").tag(Int?.some(1440))
                        Text("1080p").tag(Int?.some(1080))
                    }
                    Picker(tr("Calidad"), selection: $model.options.quality) {
                        ForEach(ExportQuality.allCases) { Text($0.label).tag($0) }
                    }
                    Toggle(tr("Limitar a 30 fps"), isOn: Binding(
                        get: { model.options.fps == 30 }, set: { model.options.fps = $0 ? 30 : nil }))
                        .disabled(model.info.fps <= 30.5)
                    Toggle(tr("Mantener sonido"), isOn: $model.options.keepAudio)
                        .disabled(!model.info.hasAudio)
                    Toggle(tr("Poner como fondo al terminar"), isOn: $model.setAsWallpaper)
                }

                if model.canKeepOriginal {
                    Section(tr("Vídeo original")) {
                        Toggle(tr("Guardar en «Originales» al cerrar"), isOn: $model.keepOriginal)
                        Text(model.keepOriginal
                             ? tr("Podrás volver a abrirlo para sacar más fondos sin descargarlo otra vez (%@).", model.originalSizeLabel)
                             : tr("Se borrará al cerrar el editor (%@).", model.originalSizeLabel))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            VStack(spacing: 10) {
                if model.isExporting {
                    let done = model.clips.filter { $0.status == .done }.count
                    Text(tr("Creando fondos… (%d hechos)", done)).font(.caption)
                    Button(tr("Cancelar exportación")) { model.cancelExport() }
                        .frame(maxWidth: .infinity)
                } else {
                    Button {
                        model.exportAll()
                    } label: {
                        Label(model.pendingClips.count > 1 ? tr("Crear %d fondos", model.pendingClips.count) : tr("Crear fondo"),
                              systemImage: "sparkles")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(model.pendingClips.isEmpty)
                    if model.pendingClips.count > 1 {
                        Button(tr("Crear solo el seleccionado")) { model.exportSelected() }
                            .disabled((model.selectedIndex.map { model.clips[$0].length } ?? 0) < 1)
                    }
                    Button(model.clips.contains { $0.status == .done } ? tr("Cerrar") : tr("Cerrar sin guardar"), action: onClose)
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
        }
        .background(EditorColors.panel)
    }
}

private struct ClipRow: View {
    @ObservedObject var model: EditorModel
    let clip: LoopClip
    let number: Int

    var body: some View {
        let selected = clip.id == model.selectedClipID
        HStack(spacing: 8) {
            statusIcon
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(clip.name).lineLimit(1).font(.callout.weight(selected ? .semibold : .regular))
                Text("\(model.timecode(clip.inPoint)) → \(String(format: "%.1f s", clip.length))")
                    .font(.caption2.monospaced()).foregroundStyle(.secondary)
                if case .exporting(let progress) = clip.status {
                    ProgressView(value: progress).controlSize(.small)
                }
                if case .failed(let message) = clip.status {
                    Text(message).font(.caption2).foregroundStyle(.red).lineLimit(3).textSelection(.enabled)
                }
            }
            Spacer()
            if model.clips.count > 1 && !model.isExporting {
                Button { model.removeClip(clip.id) } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help(tr("Quitar tramo"))
            }
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 4)
        .background(selected ? EditorColors.range.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
        .onTapGesture { model.selectClip(clip.id) }
    }

    @ViewBuilder private var statusIcon: some View {
        switch clip.status {
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .exporting: ProgressView().controlSize(.mini)
        case .queued: Image(systemName: "clock").foregroundStyle(.secondary)
        case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .pending: Image(systemName: "\(number).circle").foregroundStyle(.secondary)
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
