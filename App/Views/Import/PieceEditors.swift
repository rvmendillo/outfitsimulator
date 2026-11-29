import OutfitKit
import SwiftUI

/// Aspect-fit size of `content` inside `container`.
func aspectFitSize(_ content: CGSize, in container: CGSize) -> CGSize {
    guard content.width > 0, content.height > 0, container.width > 0, container.height > 0 else { return .zero }
    let s = min(container.width / content.width, container.height / content.height)
    return CGSize(width: content.width * s, height: content.height * s)
}

// MARK: - Cut-out brush editor

/// Erase / restore brush over the original pixels.
struct CutoutEditor: View {
    let sourceImage: UIImage
    @Binding var mask: AlphaMask

    @State private var mode: AlphaMask.BrushMode = .erase
    @State private var brushSize: Double = 28
    @State private var undoStack: [AlphaMask] = []
    @State private var lastPoint: CGPoint?
    @State private var maskImage: UIImage?
    @State private var original: AlphaMask?

    var body: some View {
        VStack(spacing: 14) {
            GeometryReader { geo in
                let imageSize = CGSize(width: mask.width, height: mask.height)
                let fit = aspectFitSize(imageSize, in: geo.size)
                ZStack {
                    Checkerboard(squareSize: 9)
                    if mode == .restore {
                        Image(uiImage: sourceImage).resizable().opacity(0.28)
                    }
                    Image(uiImage: sourceImage)
                        .resizable()
                        .mask {
                            if let maskImage {
                                Image(uiImage: maskImage).resizable().luminanceToAlpha()
                            }
                        }
                }
                .frame(width: fit.width, height: fit.height)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in paint(at: value.location, viewSize: fit) }
                        .onEnded { _ in lastPoint = nil }
                )
                .frame(width: geo.size.width, height: geo.size.height)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Cut-out. Drag to \(mode == .erase ? "erase" : "restore").")
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier("cutout.canvas")
            }

            Picker("Brush", selection: $mode) {
                Label("Erase", systemImage: "eraser").tag(AlphaMask.BrushMode.erase)
                Label("Restore", systemImage: "paintbrush").tag(AlphaMask.BrushMode.restore)
            }
            .pickerStyle(.segmented)

            HStack(spacing: 12) {
                Image(systemName: "circle.fill").font(.system(size: 8)).foregroundStyle(Brand.secondaryInk)
                Slider(value: $brushSize, in: 8...90).tint(Brand.coral)
                Image(systemName: "circle.fill").font(.system(size: 20)).foregroundStyle(Brand.secondaryInk)
            }

            HStack(spacing: 12) {
                Button {
                    if let previous = undoStack.popLast() { mask = previous }
                } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                    .buttonStyle(.brandSecondary)
                    .disabled(undoStack.isEmpty)
                Button {
                    if let original {
                        pushUndo()
                        mask = original
                    }
                } label: { Label("Reset", systemImage: "arrow.counterclockwise") }
                    .buttonStyle(.brandSecondary)
                    .disabled(original == nil || original == mask)
            }
        }
        .onAppear {
            if original == nil { original = mask }
            refreshMaskImage()
        }
        .onChange(of: mask) { _, _ in refreshMaskImage() }
    }

    private func refreshMaskImage() {
        maskImage = mask.makeGrayscaleCGImage().map { UIImage(cgImage: $0) }
    }

    private func pushUndo() {
        undoStack.append(mask)
        if undoStack.count > 20 { undoStack.removeFirst() }
    }

    private func paint(at location: CGPoint, viewSize: CGSize) {
        guard viewSize.width > 0, mask.width > 0 else { return }
        let scale = Double(mask.width) / Double(viewSize.width)
        let point = CGPoint(x: Double(location.x) * scale, y: Double(location.y) * scale)
        let radius = brushSize / 2 * scale
        var updated = mask
        if let lastPoint {
            updated.paintStroke(from: lastPoint, to: point, radius: radius, mode: mode)
        } else {
            pushUndo()
            updated.paintDab(center: point, radius: radius, mode: mode)
        }
        mask = updated
        lastPoint = point
    }
}

// MARK: - Sheets

/// Optional edge clean-up for a garment in the closet. Placement on the
/// avatar is always automatic; the fit points are re-measured on save.
struct GarmentEditorSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let garment: Garment

    @State private var source: RGBABitmap?
    @State private var sourceImage: UIImage?
    @State private var mask: AlphaMask?
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Group {
                if let sourceImage, mask != nil {
                    CutoutEditor(sourceImage: sourceImage, mask: Binding(get: { mask! }, set: { mask = $0 }))
                } else {
                    Text("The original photo for this piece isn't available, so its edges can't be edited.")
                        .font(.subheadline)
                        .foregroundStyle(Brand.secondaryInk)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(16)
            .background(Brand.canvas.ignoresSafeArea())
            .navigationTitle("Clean up edges")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(isSaving || mask == nil)
                        .accessibilityIdentifier("editor.save")
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard source == nil,
              let sourceFile = garment.sourceFile, let maskFile = garment.maskFile,
              let sourceData = model.store.readBlob(named: sourceFile), let maskData = model.store.readBlob(named: maskFile),
              let sourceCG = ImageCodec.decode(data: sourceData), let maskCG = ImageCodec.decode(data: maskData),
              let bitmap = RGBABitmap(cgImage: sourceCG), let loadedMask = AlphaMask(grayscaleImage: maskCG),
              bitmap.width == loadedMask.width, bitmap.height == loadedMask.height else { return }
        source = bitmap
        sourceImage = UIImage(cgImage: sourceCG)
        mask = loadedMask
    }

    private func save() {
        guard let source, let mask else { return }
        isSaving = true
        Task {
            await model.updateGarmentMask(garment.id, source: source, mask: mask)
            isSaving = false
            dismiss()
        }
    }
}
