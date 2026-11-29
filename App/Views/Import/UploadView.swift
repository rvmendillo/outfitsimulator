import OutfitKit
import PhotosUI
import SwiftUI

/// The one-step flow: photos of clothes + a selfie in, finished outfits out.
/// Pieces are separated, fitted to the user's proportions and assembled into
/// outfits automatically; nothing has to be placed or resized by hand.
struct UploadView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    /// Embedded in onboarding: no Cancel button, a "Skip for now" instead.
    var isOnboarding = false
    var onFinished: () -> Void = {}

    @State private var clothes: [Data] = []
    @State private var clothesThumbnails: [UIImage] = []
    @State private var face: Data?
    @State private var faceThumbnail: UIImage?
    @State private var clothesItems: [PhotosPickerItem] = []
    @State private var faceItem: PhotosPickerItem?
    @State private var cameraTarget: CameraTarget?
    @State private var phase: ImportPhase?

    private enum CameraTarget: Int, Identifiable {
        case clothes, face
        var id: Int { rawValue }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    clothesSection
                    faceSection
                    actions
                }
                .padding(20)
            }
            .background(Brand.canvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !isOnboarding {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                            .disabled(phase != nil)
                            .accessibilityIdentifier("upload.cancel")
                    }
                }
            }
            .overlay {
                if let phase { processingOverlay(phase) }
            }
        }
        .interactiveDismissDisabled(phase != nil)
        .onChange(of: clothesItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self) { addClothes(data) }
                }
                clothesItems = []
            }
        }
        .onChange(of: faceItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { setFace(data) }
                faceItem = nil
            }
        }
        .fullScreenCover(item: $cameraTarget) { target in
            CameraPicker { image in
                guard let data = image.jpegData(compressionQuality: 0.92) else { return }
                if target == .clothes { addClothes(data) } else { setFace(data) }
            }
            .ignoresSafeArea()
        }
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Dress me").font(Brand.display(34)).foregroundStyle(Brand.ink)
            Text("Add photos of your clothes and a selfie. We separate every piece and dress you in complete outfits, scaled to your height — automatically.")
                .font(.subheadline)
                .foregroundStyle(Brand.secondaryInk)
        }
        .padding(.top, 8)
    }

    private var clothesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            stepTitle(1, "Your clothes", detail: "Outfits you're wearing (full body) or pieces laid flat")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(clothesThumbnails.enumerated()), id: \.offset) { index, image in
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 78, height: 100)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(alignment: .topTrailing) {
                                Button {
                                    clothes.remove(at: index)
                                    clothesThumbnails.remove(at: index)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, .black.opacity(0.55))
                                        .font(.title3)
                                }
                                .padding(4)
                                .accessibilityLabel("Remove photo \(index + 1)")
                            }
                    }
                    PhotosPicker(selection: $clothesItems, maxSelectionCount: 12, matching: .images) {
                        addTile(symbol: "photo.on.rectangle.angled", title: "Photos")
                    }
                    .accessibilityIdentifier("upload.clothesPhotos")
                    if CameraPicker.isAvailable {
                        Button { cameraTarget = .clothes } label: { addTile(symbol: "camera", title: "Camera") }
                            .accessibilityIdentifier("upload.clothesCamera")
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(16)
        .brandCard()
    }

    private var faceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            stepTitle(2, "Your face", detail: model.profile.face == nil
                      ? "A front-facing selfie. Optional — without one, outfits use a mannequin head."
                      : "Using your saved face. Add a new selfie to replace it.")
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(Brand.blush)
                    if let faceThumbnail {
                        Image(uiImage: faceThumbnail).resizable().scaledToFill().clipShape(Circle())
                    } else if let saved = model.profile.face, let image = model.uiImage(saved.imageFile) {
                        Image(uiImage: image).resizable().scaledToFit().padding(6).clipShape(Circle())
                    } else {
                        Image(systemName: "person.fill").font(.system(size: 30)).foregroundStyle(Brand.coral)
                    }
                }
                .frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 8) {
                    PhotosPicker(selection: $faceItem, matching: .images) {
                        Label(face == nil ? "Choose selfie" : "Change selfie", systemImage: "person.crop.square")
                    }
                    .buttonStyle(.bordered)
                    .tint(Brand.coral)
                    .accessibilityIdentifier("upload.facePhoto")
                    if CameraPicker.isAvailable {
                        Button { cameraTarget = .face } label: { Label("Take selfie", systemImage: "camera") }
                            .buttonStyle(.bordered)
                            .tint(Brand.coral)
                    }
                }
                .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .brandCard()
    }

    private var actions: some View {
        VStack(spacing: 12) {
            if SampleData.isAvailable {
                Button {
                    clothes = []
                    clothesThumbnails = []
                    for name in ["outfit", "flatlay"] {
                        if let data = SampleData.data(named: name) { addClothes(data) }
                    }
                    if let data = SampleData.data(named: "face") { setFace(data) }
                } label: {
                    Label("Use sample photos", systemImage: "sparkles")
                }
                .buttonStyle(.brandSecondary)
                .accessibilityIdentifier("upload.samples")
            }
            Button {
                create()
            } label: {
                Label("Create my outfits", systemImage: "wand.and.stars")
            }
            .buttonStyle(.brandPrimary)
            .disabled(clothes.isEmpty && face == nil)
            .accessibilityIdentifier("upload.create")
            if isOnboarding {
                Button("Skip for now") { onFinished() }
                    .font(.headline)
                    .foregroundStyle(Brand.secondaryInk)
                    .padding(.top, 4)
                    .accessibilityIdentifier("upload.skip")
            }
            Text("Photos are processed on this iPhone and never uploaded.")
                .font(.footnote)
                .foregroundStyle(Brand.secondaryInk)
                .frame(maxWidth: .infinity)
        }
    }

    private func stepTitle(_ number: Int, _ title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Brand.gradient))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(Brand.ink)
                Text(detail).font(.footnote).foregroundStyle(Brand.secondaryInk)
            }
        }
    }

    private func addTile(symbol: String, title: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title3)
            Text(title).font(.caption.weight(.semibold))
        }
        .foregroundStyle(Brand.coral)
        .frame(width: 78, height: 100)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.blush.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Brand.coral.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
    }

    private func processingOverlay(_ phase: ImportPhase) -> some View {
        ZStack {
            Brand.canvas.ignoresSafeArea()
            VStack(spacing: 20) {
                AppIconTile(size: 88)
                ProgressView().controlSize(.large).tint(Brand.coral)
                Text(phase.message)
                    .font(.headline)
                    .foregroundStyle(Brand.ink)
                    .multilineTextAlignment(.center)
                Text("Cutting out pieces, measuring fit points and matching everything to your proportions.")
                    .font(.subheadline)
                    .foregroundStyle(Brand.secondaryInk)
                    .multilineTextAlignment(.center)
            }
            .padding(32)
        }
        .accessibilityIdentifier("upload.processing")
    }

    // MARK: Actions

    private func addClothes(_ data: Data) {
        clothes.append(data)
        clothesThumbnails.append(Self.thumbnail(data) ?? UIImage())
    }

    private func setFace(_ data: Data) {
        face = data
        faceThumbnail = Self.thumbnail(data)
    }

    private static func thumbnail(_ data: Data) -> UIImage? {
        ImageCodec.loadUpright(data: data, maxPixelSize: 300).map { UIImage(cgImage: $0) }
    }

    private func create() {
        let clothes = self.clothes, face = self.face
        phase = face != nil ? .face : .photo(1, of: clothes.count)
        Task {
            _ = await model.importBatch(clothes: clothes, face: face) { newPhase in
                phase = newPhase
            }
            phase = nil
            onFinished()
            if !isOnboarding { dismiss() }
        }
    }
}
