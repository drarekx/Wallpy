import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Originals

/// Full-length downloads kept to cut more loops from later.
struct OriginalsPane: View {
    @Binding var editorSource: EditorSource?
    @ObservedObject private var originals = OriginalsLibrary.shared
    @State private var pendingDelete: OriginalVideo?
    @State private var opening: UUID?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Originales")).font(.system(size: 20, weight: .semibold))
                    Text(tr("Vídeos completos guardados para sacar más fondos sin volver a descargarlos."))
                        .foregroundStyle(Theme.text2)
                }
                Spacer()
                if !originals.originals.isEmpty {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(tr("Espacio usado")).font(.system(size: 11)).foregroundStyle(Theme.text3)
                        Text(ByteCountFormatter.string(fromByteCount: originals.totalBytes, countStyle: .file))
                            .monospacedText(size: 13)
                    }
                }
                Button { editorSource = .youtube } label: {
                    Label(tr("Desde YouTube…"), systemImage: "arrow.down.to.line")
                }
                .buttonStyle(.wallpySecondary)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            Rectangle().fill(Theme.line).frame(height: 1)

            if originals.originals.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "film").font(.system(size: 44)).foregroundStyle(Theme.text3)
                    Text(tr("Aún no hay originales")).font(.system(size: 16, weight: .semibold))
                    Text(tr("Al descargar de YouTube, activa «Guardar en Originales» en el editor para conservar el vídeo completo."))
                        .foregroundStyle(Theme.text2)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 440)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(originals.originals) { original in
                            row(original)
                        }
                    }
                    .padding(24)
                }
            }
        }
        .confirmationDialog(tr("¿Eliminar «%@»? Los fondos ya creados a partir de él no se borran.", pendingDelete?.name ?? ""),
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
            Button(tr("Eliminar"), role: .destructive) {
                if let original = pendingDelete { originals.delete(original) }
                pendingDelete = nil
            }
        }
    }

    private func row(_ original: OriginalVideo) -> some View {
        HStack(spacing: 18) {
            Thumbnail(url: original.thumbnailURL)
                .frame(width: 200, height: 112)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay { if opening == original.id { ProgressView() } }
            VStack(alignment: .leading, spacing: 8) {
                Text(original.name).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                HStack(spacing: 16) {
                    Text("\(original.width)×\(original.height)").monospacedText()
                    Text(original.durationLabel).monospacedText()
                    Text(original.sizeLabel).monospacedText()
                    Text(tr("Guardado el %@", original.addedAt.formatted(.dateTime.day().month(.abbreviated).locale(Localizer.shared.locale))))
                }
                .foregroundStyle(Theme.text2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { open(original) } label: { Label(tr("Crear fondos"), systemImage: "scissors") }
                .buttonStyle(WallpyButtonStyle(kind: .primary, height: 34))
            IconButton(symbol: "folder", label: tr("Mostrar en Finder"), size: 34) {
                NSWorkspace.shared.activateFileViewerSelecting([original.url])
            }
            IconButton(symbol: "trash", label: tr("Eliminar original"), kind: .danger, size: 34) {
                pendingDelete = original
            }
        }
        .wallpyCard(padding: 14)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { open(original) }
    }

    private func open(_ original: OriginalVideo) {
        opening = original.id
        Task { @MainActor in
            _ = await originals.edit(original)
            opening = nil
        }
    }
}
