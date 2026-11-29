import OutfitKit
import SwiftUI

struct OutfitsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showUpload = false
    @State private var showGenerator = false
    @State private var viewer: LookViewerRequest?
    @State private var renaming: Outfit?
    @State private var newName = ""
    @State private var shareItem: IdentifiableImage?
    @State private var shownImportID: UUID?

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 14)]

    /// Shows the freshly assembled outfits straight away (once per upload).
    private func presentLatestImport() {
        guard let report = model.lastImport, report.id != shownImportID, let first = report.newOutfitIDs.first else { return }
        shownImportID = report.id
        viewer = LookViewerRequest(ids: report.newOutfitIDs, start: first)
    }

    var body: some View {
        NavigationStack {
            Group {
                if model.outfits.isEmpty {
                    EmptyStateView(
                        title: "No outfits yet",
                        message: "Add photos of your clothes and a selfie. We'll cut out every piece and dress you in complete outfits automatically.",
                        actionTitle: "Dress me",
                        actionIdentifier: "outfits.emptyAction"
                    ) { showUpload = true }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            if let report = model.lastImport { importBanner(report) }
                            LazyVGrid(columns: columns, spacing: 14) {
                                ForEach(model.outfits) { outfit in
                                    OutfitCard(outfit: outfit, isNew: model.lastImport?.newOutfitIDs.contains(outfit.id) == true)
                                        .onTapGesture { viewer = LookViewerRequest(ids: model.outfits.map(\.id), start: outfit.id) }
                                        .contextMenu {
                                            Button { model.openInStudio(outfit) } label: { Label("Swap pieces", systemImage: "arrow.triangle.swap") }
                                            Button { newName = outfit.name; renaming = outfit } label: { Label("Rename", systemImage: "pencil") }
                                            Button { model.duplicateOutfit(outfit) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                                            Button {
                                                if let image = model.renderImage(for: outfit) { shareItem = IdentifiableImage(image: image) }
                                            } label: { Label("Share", systemImage: "square.and.arrow.up") }
                                            Button(role: .destructive) { model.deleteOutfit(outfit) } label: { Label("Delete", systemImage: "trash") }
                                        }
                                        .accessibilityIdentifier("outfits.card")
                                }
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .background(Brand.canvas.ignoresSafeArea())
            .navigationTitle("Outfits")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showGenerator = true
                    } label: {
                        Label("Mix my closet", systemImage: "sparkles")
                    }
                    .disabled(model.garments.isEmpty)
                    .accessibilityIdentifier("outfits.generate")
                    Button {
                        showUpload = true
                    } label: {
                        Label("Dress me", systemImage: "plus")
                    }
                    .accessibilityIdentifier("outfits.upload")
                }
            }
            .sheet(isPresented: $showUpload) { UploadView() }
            .sheet(isPresented: $showGenerator) { OutfitGeneratorView() }
            .sheet(item: $shareItem) { item in ShareSheet(items: [item.image]) }
            .fullScreenCover(item: $viewer) { request in
                LookViewer(outfitIDs: request.ids, startID: request.start)
            }
            .onAppear(perform: presentLatestImport)
            .onChange(of: model.lastImport) { _, _ in presentLatestImport() }
            .alert("Rename outfit", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $newName)
                Button("Save") {
                    if let outfit = renaming { model.renameOutfit(outfit, to: newName) }
                    renaming = nil
                }
                Button("Cancel", role: .cancel) { renaming = nil }
            }
        }
    }

    private func importBanner(_ report: ImportReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("\(report.newGarmentCount) new piece\(report.newGarmentCount == 1 ? "" : "s") · \(report.newOutfitIDs.count) new outfit\(report.newOutfitIDs.count == 1 ? "" : "s")",
                      systemImage: "sparkles")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Brand.ink)
                Spacer()
                Button {
                    model.lastImport = nil
                } label: {
                    Image(systemName: "xmark").font(.caption.weight(.bold))
                }
                .accessibilityLabel("Dismiss")
            }
            ForEach(report.notes, id: \.self) { note in
                Text(note).font(.footnote).foregroundStyle(Brand.secondaryInk)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Brand.blush))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("outfits.importBanner")
    }
}

struct LookViewerRequest: Identifiable {
    let id = UUID()
    var ids: [UUID]
    var start: UUID
}

/// Full-screen, swipeable outfits — dressed automatically on the user's avatar.
struct LookViewer: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let outfitIDs: [UUID]
    @State private var selection: UUID
    @State private var shareItem: IdentifiableImage?

    init(outfitIDs: [UUID], startID: UUID) {
        self.outfitIDs = outfitIDs
        _selection = State(initialValue: startID)
    }

    private var outfits: [Outfit] {
        outfitIDs.compactMap { id in model.library.outfits.first { $0.id == id } }
    }

    var body: some View {
        NavigationStack {
            TabView(selection: $selection) {
                ForEach(outfits) { outfit in
                    page(outfit).tag(outfit.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            .background(Brand.canvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("viewer.done")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if let outfit = outfits.first(where: { $0.id == selection }) {
                        Button {
                            if let image = model.renderImage(for: outfit) { shareItem = IdentifiableImage(image: image) }
                        } label: { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Share outfit")
                        Button {
                            model.openInStudio(outfit)
                            dismiss()
                        } label: { Image(systemName: "arrow.triangle.swap") }
                        .accessibilityLabel("Swap pieces")
                    }
                }
            }
            .sheet(item: $shareItem) { item in ShareSheet(items: [item.image]) }
            .onChange(of: model.library.outfits.count) { _, _ in
                if outfits.isEmpty { dismiss() }
            }
        }
    }

    private func page(_ outfit: Outfit) -> some View {
        VStack(spacing: 12) {
            OutfitPreview(outfit: outfit, bodyRect: CanvasMapping.standardBodyRect(for: model.avatar))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("viewer.outfit")
            Text(outfit.name).font(Brand.display(24)).foregroundStyle(Brand.ink)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(outfit.items) { item in
                        if let garment = model.garment(item.garmentID) {
                            GarmentCard(garment: garment, compact: true).frame(width: 52, height: 52)
                        }
                    }
                }
                .padding(.horizontal, 20)
            }
            .frame(height: 56)
            .padding(.bottom, 44)
        }
        .padding(.top, 8)
    }
}

struct OutfitCard: View {
    @EnvironmentObject private var model: AppModel
    let outfit: Outfit
    var isNew = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            OutfitPreview(outfit: outfit, bodyRect: CanvasMapping.standardBodyRect(for: model.avatar))
                .aspectRatio(0.62, contentMode: .fit)
                .background(Brand.blush.opacity(0.45))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(alignment: .topLeading) {
                    if isNew {
                        Text("NEW")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Capsule().fill(Brand.gradient))
                            .padding(8)
                    }
                }
            Text(outfit.name).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.ink).lineLimit(1)
            Text("\(outfit.items.count) piece\(outfit.items.count == 1 ? "" : "s")")
                .font(.caption).foregroundStyle(Brand.secondaryInk)
        }
        .padding(10)
        .brandCard()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the outfit in the Studio")
    }
}

/// "Mix my closet": generates outfit suggestions, optionally around locked pieces.
struct OutfitGeneratorView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var locked: Set<UUID> = []
    @State private var includeOuterwear = true
    @State private var includeAccessories = true
    @State private var seed: UInt64 = UInt64(Date().timeIntervalSince1970)
    @State private var saved: Set<[UUID]> = []
    /// Kept stable while the user saves suggestions (regenerated only on request).
    @State private var result = GeneratorResult(suggestions: [], missing: [])

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 14)]

    private func regenerate() {
        result = model.generateOutfits(count: 8, locked: locked, includeOuterwear: includeOuterwear,
                                       includeAccessories: includeAccessories, seed: seed)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Build around")
                        .font(.headline)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(model.garments.filter { $0.category.isCore || $0.category == .shoes || $0.category == .outerwear }) { garment in
                                Button {
                                    if locked.contains(garment.id) { locked.remove(garment.id) } else { locked.insert(garment.id) }
                                } label: {
                                    GarmentCard(garment: garment, isSelected: locked.contains(garment.id), compact: true)
                                        .frame(width: 70, height: 70)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("generator.lock")
                            }
                        }
                    }
                    Toggle("Layer outerwear", isOn: $includeOuterwear).tint(Brand.coral)
                    Toggle("Add accessories", isOn: $includeAccessories).tint(Brand.coral)

                    if result.suggestions.isEmpty {
                        Text(emptyMessage(result))
                            .font(.subheadline)
                            .foregroundStyle(Brand.secondaryInk)
                            .padding(.vertical, 30)
                            .frame(maxWidth: .infinity)
                    } else {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(Array(result.suggestions.enumerated()), id: \.offset) { index, suggestion in
                                suggestionCard(suggestion, index: index)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Brand.canvas.ignoresSafeArea())
            .onAppear(perform: regenerate)
            .onChange(of: seed) { _, _ in regenerate() }
            .onChange(of: locked) { _, _ in regenerate() }
            .onChange(of: includeOuterwear) { _, _ in regenerate() }
            .onChange(of: includeAccessories) { _, _ in regenerate() }
            .navigationTitle("Mix my closet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        seed &+= 7919
                    } label: { Label("Shuffle", systemImage: "shuffle") }
                    .accessibilityIdentifier("generator.shuffle")
                }
            }
        }
    }

    private func emptyMessage(_ result: GeneratorResult) -> String {
        if !result.missing.isEmpty {
            return "Add at least one \(result.missing.map { $0.displayName.lowercased() }.joined(separator: " and ")) to get suggestions."
        }
        return "No new combinations — every mix is already saved. Try unlocking pieces."
    }

    private func suggestionCard(_ suggestion: OutfitSuggestion, index: Int) -> some View {
        let outfit = previewOutfit(suggestion)
        let isSaved = saved.contains(suggestion.signature)
        return VStack(alignment: .leading, spacing: 8) {
            OutfitPreview(outfit: outfit, bodyRect: CanvasMapping.standardBodyRect(for: model.avatar))
                .aspectRatio(0.62, contentMode: .fit)
                .background(Brand.blush.opacity(0.45))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            HStack(spacing: 4) {
                ForEach(0..<5, id: \.self) { i in
                    Image(systemName: Double(i) < suggestion.score * 5 - 0.25 ? "star.fill" : "star")
                        .font(.caption2)
                        .foregroundStyle(Brand.coral)
                }
                Text("harmony").font(.caption2).foregroundStyle(Brand.secondaryInk)
            }
            HStack(spacing: 8) {
                Button {
                    model.applyToStudio(garmentIDs: suggestion.garmentIDs)
                    model.selectedTab = .studio
                    dismiss()
                } label: { Image(systemName: "figure.stand") }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Try on")
                Button {
                    model.saveSuggestion(suggestion, name: "Mix \(model.library.outfits.count + 1)")
                    saved.insert(suggestion.signature)
                } label: {
                    Label(isSaved ? "Saved" : "Save", systemImage: isSaved ? "checkmark" : "heart")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Brand.coral)
                .disabled(isSaved)
                .accessibilityIdentifier("generator.save.\(index)")
            }
            .font(.subheadline.weight(.semibold))
        }
        .padding(10)
        .brandCard()
    }

    private func previewOutfit(_ suggestion: OutfitSuggestion) -> Outfit {
        var outfit = Outfit(name: "Suggestion")
        for id in suggestion.garmentIDs {
            if let g = model.garment(id) { outfit.add(g) { model.garment($0)?.category } }
        }
        return outfit
    }
}
