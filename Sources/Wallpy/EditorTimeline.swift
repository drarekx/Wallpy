import AVKit
import SwiftUI

// MARK: Timeline

struct EditorTimelineView: View {
    @ObservedObject var model: EditorModel
    @ObservedObject var thumbnails: ThumbnailCache

    private enum DragTarget { case scrub, select, inHandle, outHandle, range(Double, Double, Double) }
    @State private var drag: DragTarget?
    @State private var wasPlaying = false

    private let rulerHeight: CGFloat = 24
    private let laneHeight: CGFloat = 20
    private let stripHeight: CGFloat = 76
    private var stripTop: CGFloat { rulerHeight + laneHeight }
    private var totalHeight: CGFloat { rulerHeight + laneHeight + stripHeight }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let width = geo.size.width
                ZStack(alignment: .topLeading) {
                    ruler(width: width)
                    clipLane(width: width)
                        .offset(y: rulerHeight)
                    filmstrip(width: width)
                        .offset(y: stripTop)
                    rangeOverlay(width: width)
                        .offset(y: stripTop)
                    playhead(width: width)
                }
                .frame(width: width, height: totalHeight, alignment: .topLeading)
                .clipped()
                .contentShape(Rectangle())
                .gesture(timelineDrag(width: width))
                .onContinuousHover(coordinateSpace: .local) { updateCursor($0, width: width) }
                .onAppear { model.setView(start: model.viewStart) }
            }
            .frame(height: totalHeight)

            HStack(spacing: 10) {
                OverviewBar(model: model)
                    .frame(height: 14)
                Image(systemName: "minus.magnifyingglass").foregroundStyle(.secondary)
                Slider(value: Binding(get: { model.zoomLevel }, set: { model.zoomLevel = $0 }), in: 0...1)
                    .frame(width: 140)
                    .controlSize(.small)
                Image(systemName: "plus.magnifyingglass").foregroundStyle(.secondary)
                Button(tr("Ajustar al tramo")) { model.zoomToRange() }
                    .controlSize(.small)
                Button(tr("Ver todo")) { model.setView(start: 0, length: model.duration) }
                    .controlSize(.small)
            }
            Text(tr("Regla o fuera del tramo: buscar · dentro del tramo: moverlo · bordes azules: entrada/salida · franja de tramos: elegir y mover · ⌥← ⌥→ mover tramo · N nuevo tramo · I / O marcan · Espacio reproduce · ← → fotograma · + / − zoom"))
                .font(.caption2).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(EditorColors.panel)
    }

    private func x(_ time: Double, _ width: CGFloat) -> CGFloat {
        guard model.viewLength > 0 else { return 0 }
        return CGFloat((time - model.viewStart) / model.viewLength) * width
    }

    private func time(at x: CGFloat, _ width: CGFloat) -> Double {
        model.viewStart + Double(x / max(width, 1)) * model.viewLength
    }

    private func ruler(width: CGFloat) -> some View {
        let step = Self.tickStep(viewLength: model.viewLength, width: width)
        let first = (model.viewStart / step).rounded(.up) * step
        let ticks = stride(from: first, through: model.viewStart + model.viewLength, by: step).map { $0 }
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(EditorColors.track.opacity(0.6))
            ForEach(ticks, id: \.self) { tick in
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.label(tick, step: step))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    Rectangle().fill(Color.secondary.opacity(0.6)).frame(width: 1, height: 6)
                }
                .offset(x: x(tick, width))
            }
        }
        .frame(width: width, height: rulerHeight)
    }

    /// One bar per clip; the selected one is highlighted.
    private func clipLane(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(EditorColors.background)
            ForEach(Array(model.clips.enumerated()), id: \.element.id) { index, clip in
                let selected = clip.id == model.selectedClipID
                let startX = x(clip.inPoint, width)
                let barWidth = max(4, x(clip.outPoint, width) - startX)
                HStack(spacing: 4) {
                    Image(systemName: clip.status == .done ? "checkmark.circle.fill" : "\(index + 1).circle.fill")
                        .font(.system(size: 11))
                    Text(clip.name).font(.system(size: 10, weight: .semibold)).lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .frame(width: barWidth, height: laneHeight - 4, alignment: .leading)
                .background((selected ? EditorColors.range : Color(white: 0.35)).opacity(clip.status == .done ? 0.6 : 1),
                            in: RoundedRectangle(cornerRadius: 3))
                .clipped()
                .offset(x: startX, y: 2)
            }
        }
        .frame(width: width, height: laneHeight)
        .allowsHitTesting(false)
    }

    private func filmstrip(width: CGFloat) -> some View {
        let aspect = CGFloat(max(model.info.width, 1)) / CGFloat(max(model.info.height, 1))
        let slotWidth = max(40, stripHeight * aspect)
        let count = max(1, Int((width / slotWidth).rounded(.up)))
        return HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { index in
                let center = time(at: (CGFloat(index) + 0.5) * slotWidth, width)
                ZStack {
                    EditorColors.track
                    if let image = thumbnails.image(near: center) {
                        Image(decorative: image, scale: 1).resizable().scaledToFill()
                    }
                }
                .frame(width: slotWidth, height: stripHeight)
                .clipped()
                .overlay(alignment: .trailing) { Rectangle().fill(Color.black.opacity(0.5)).frame(width: 1) }
            }
        }
        .frame(width: width, height: stripHeight, alignment: .leading)
        .clipped()
    }

    private func rangeOverlay(width: CGFloat) -> some View {
        let inX = x(model.inPoint, width)
        let outX = x(model.outPoint, width)
        return ZStack(alignment: .topLeading) {
            // Dim everything outside the loop.
            Rectangle().fill(Color.black.opacity(0.6))
                .frame(width: max(0, min(width, inX)), height: stripHeight)
            Rectangle().fill(Color.black.opacity(0.6))
                .frame(width: max(0, width - max(0, outX)), height: stripHeight)
                .offset(x: max(0, outX))
            // Other clips: faint outlines.
            ForEach(model.clips.filter { $0.id != model.selectedClipID }) { clip in
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(Color.white.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .frame(width: max(2, x(clip.outPoint, width) - x(clip.inPoint, width)), height: stripHeight)
                    .offset(x: x(clip.inPoint, width))
            }
            // Selected loop box with handles.
            RoundedRectangle(cornerRadius: 3)
                .strokeBorder(EditorColors.range, lineWidth: 2)
                .frame(width: max(2, outX - inX), height: stripHeight)
                .offset(x: inX)
            handle(edge: .leading).offset(x: inX - 6)
            handle(edge: .trailing).offset(x: outX - 6)
        }
        .frame(width: width, height: stripHeight, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private func handle(edge: HorizontalEdge) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(EditorColors.range)
            .frame(width: 12, height: stripHeight)
            .overlay {
                Image(systemName: edge == .leading ? "chevron.compact.left" : "chevron.compact.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
            }
    }

    private func playhead(width: CGFloat) -> some View {
        let px = x(model.currentTime, width)
        return VStack(spacing: 0) {
            Triangle().fill(EditorColors.playhead).frame(width: 12, height: 8)
            Rectangle().fill(EditorColors.playhead).frame(width: 2, height: totalHeight - 8)
        }
        .offset(x: px - 6)
        .allowsHitTesting(false)
        .opacity(px >= -6 && px <= width + 6 ? 1 : 0)
    }

    private func timelineDrag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if drag == nil {
                    let startX = value.startLocation.x
                    wasPlaying = model.isPlaying
                    let y = value.startLocation.y
                    model.pause()
                    if y > rulerHeight && y < stripTop {
                        // Clip lane: pick the clip under the pointer and slide it.
                        let t = time(at: startX, width)
                        if let clip = model.clips.first(where: { t >= $0.inPoint && t <= $0.outPoint }) {
                            model.selectClip(clip.id)
                            drag = .range(t, clip.inPoint, clip.outPoint)
                        } else {
                            drag = .select
                        }
                        return
                    }
                    switch region(x: startX, y: y, width: width) {
                    case .inHandle: drag = .inHandle
                    case .outHandle: drag = .outHandle
                    case .inside: drag = .range(time(at: startX, width), model.inPoint, model.outPoint)
                    default: drag = .scrub
                    }
                }
                let t = time(at: value.location.x, width)
                switch drag {
                case .inHandle:
                    model.setIn(t); model.seek(to: model.inPoint)
                case .outHandle:
                    model.setOut(t); model.seek(to: model.outPoint)
                case .select:
                    break
                case .range(let anchor, let originalIn, let originalOut):
                    NSCursor.closedHand.set()
                    let length = originalOut - originalIn
                    let newIn = min(max(0, originalIn + t - anchor), model.duration - length)
                    model.setOut(newIn + length); model.setIn(newIn); model.setOut(newIn + length)
                    model.seek(to: model.inPoint)
                default:
                    model.seek(to: t)
                }
            }
            .onEnded { _ in
                if case .scrub = drag, wasPlaying { model.play() }
                drag = nil
                NSCursor.arrow.set()
            }
    }

    private enum Region { case ruler, lane, inHandle, outHandle, inside, outside }

    private func region(x px: CGFloat, y: CGFloat, width: CGFloat) -> Region {
        if y < rulerHeight { return .ruler }
        if y < stripTop { return .lane }
        let inX = x(model.inPoint, width), outX = x(model.outPoint, width)
        if abs(px - inX) < 10 { return .inHandle }
        if abs(px - outX) < 10 { return .outHandle }
        return px > inX && px < outX ? .inside : .outside
    }

    /// Cursor that says what a drag will do: hand to move the clip, arrows on the edges.
    private func updateCursor(_ phase: HoverPhase, width: CGFloat) {
        guard drag == nil else {
            if case .range = drag { NSCursor.closedHand.set() }
            return
        }
        guard case .active(let point) = phase else {
            NSCursor.arrow.set()
            return
        }
        switch region(x: point.x, y: point.y, width: width) {
        case .inHandle, .outHandle: NSCursor.resizeLeftRight.set()
        case .inside: NSCursor.openHand.set()
        case .lane:
            let t = time(at: point.x, width)
            (model.clips.contains { t >= $0.inPoint && t <= $0.outPoint } ? NSCursor.openHand : NSCursor.arrow).set()
        default: NSCursor.arrow.set()
        }
    }

    static func tickStep(viewLength: Double, width: CGFloat) -> Double {
        let steps: [Double] = [0.1, 0.2, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600]
        let minSpacing: Double = 80
        for step in steps where step / viewLength * Double(width) >= minSpacing { return step }
        return steps.last!
    }

    static func label(_ time: Double, step: Double) -> String {
        let total = Int(time)
        let base = total >= 3600
            ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
        if step < 1 { return base + String(format: ".%d", Int((time * 10).rounded()) % 10) }
        return base
    }
}

/// Whole-clip mini map: loop range, playhead and the visible window (drag to pan).
private struct OverviewBar: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let scale = model.duration > 0 ? w / CGFloat(model.duration) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(EditorColors.track)
                Rectangle().fill(EditorColors.range.opacity(0.55))
                    .frame(width: max(2, CGFloat(model.rangeLength) * scale))
                    .offset(x: CGFloat(model.inPoint) * scale)
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(Color.white.opacity(0.8), lineWidth: 1.5)
                    .frame(width: max(8, CGFloat(model.viewLength) * scale))
                    .offset(x: CGFloat(model.viewStart) * scale)
                Rectangle().fill(EditorColors.playhead)
                    .frame(width: 2)
                    .offset(x: CGFloat(model.currentTime) * scale)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                let center = Double(value.location.x / max(w, 1)) * model.duration
                model.setView(start: center - model.viewLength / 2)
            })
        }
        .help(tr("Mapa del vídeo completo: arrastra para moverte por la línea de tiempo"))
    }
}

private struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}
