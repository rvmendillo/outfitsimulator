import OutfitKit
import SwiftUI

/// Mix & match: tap pieces to put them on or take them off. Every piece is
/// placed and sized automatically from the user's proportions.
struct StudioView: View {
    @EnvironmentObject private var model: AppModel

    @State private var trayCategory: GarmentCategory?
    @State private var showGuides = false
    @State private var showSave = false
    @State private var outfitName = ""
    @State private var shareItem: IdentifiableImage?
    @State private var shuffleSeed: UInt64 = 1

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                canvasArea
                tray
            }
            .background(Brand.canvas.ignoresSafeArea())
            .navigationTitle(model.studio.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .alert("Save outfit", isPresented: $showSave) {
                TextField("Name", text: $outfitName)
                    .accessibilityIdentifier("studio.nameField")
                Button("Save") { model.saveStudio(name: outfitName) }
                    .accessibilityIdentifier("studio.confirmSave")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Give this look a name.")
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(items: [item.image])
            }
        }
    }

    // MARK: Canvas

    private var canvasArea: some View {
        let scene = model.studioScene()
        return ZStack(alignment: .top) {
            OutfitCanvas(scene: scene, images: model.layerImages(for: scene), style: model.avatarStyle,
                         bodyRect: CanvasMapping.standardBodyRect(for: scene.avatar),
                         guides: showGuides ? Guides.proportion(for: scene.avatar) : [])
                .accessibilityIdentifier("studio.canvas")
            if model.studio.items.isEmpty {
                hint("Tap clothes below to try them on", symbol: "hand.tap")
            } else if model.profile.face == nil {
                Button {
                    model.selectedTab = .me
                } label: {
                    hint("Add your face in Me to see yourself", symbol: "person.crop.circle.badge.plus")
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func hint(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Brand.ink)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Capsule().fill(.ultraThinMaterial))
            .padding(.top, 8)
    }

    // MARK: Tray

    private var tray: some View {
        let categories = model.categoriesInCloset()
        let current = trayCategory.flatMap { categories.contains($0) ? $0 : nil } ?? categories.first
        return VStack(spacing: 10) {
            if categories.isEmpty {
                VStack(spacing: 10) {
                    Text("Your closet is empty").font(.headline)
                    Button("Add clothes") { model.selectedTab = .outfits }
                        .buttonStyle(.brandPrimary)
                        .frame(maxWidth: 220)
                }
                .padding(.vertical, 18)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(categories) { category in
                            Button { trayCategory = category } label: {
                                Chip(title: category.pluralName, systemImage: CategoryIcon.symbol(for: category),
                                     isSelected: category == current)
                            }
                            .accessibilityIdentifier("tray.category.\(category.rawValue)")
                        }
                    }
                    .padding(.horizontal, 16)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(model.garments(in: current)) { garment in
                            Button {
                                model.toggleInStudio(garment)
                            } label: {
                                GarmentCard(garment: garment, isSelected: model.studio.contains(garment.id), compact: true)
                                    .frame(width: 84, height: 84)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("tray.garment")
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .frame(height: 92)
                if model.studio.hasTopAndBottom(in: model.library) {
                    Toggle(isOn: Binding(get: { model.studio.tuckedIn }, set: { model.setTuckedIn($0) })) {
                        Label("Tuck in top", systemImage: "arrow.down.to.line")
                            .font(.subheadline.weight(.semibold))
                    }
                    .tint(Brand.coral)
                    .padding(.horizontal, 20)
                    .accessibilityIdentifier("studio.tuck")
                }
            }
        }
        .padding(.vertical, 12)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26, style: .continuous)
                .fill(Brand.card)
                .shadow(color: .black.opacity(0.08), radius: 12, y: -2)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Button { model.newStudio() } label: { Label("Start over", systemImage: "plus") }
                Toggle(isOn: $showGuides) { Label("Proportion guides", systemImage: "ruler") }
                Button { model.selectedTab = .me } label: { Label("Body & face settings", systemImage: "person.crop.circle") }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityIdentifier("studio.menu")
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                shuffle()
            } label: {
                Image(systemName: "dice")
            }
            .accessibilityLabel("Shuffle outfit")
            .accessibilityIdentifier("studio.shuffle")
            .disabled(model.garments.isEmpty)

            Button {
                if let image = model.renderImage(for: model.studio) { shareItem = IdentifiableImage(image: image) }
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .accessibilityLabel("Share outfit")
            .disabled(model.studio.items.isEmpty)

            Button {
                outfitName = model.studioIsSaved ? model.studio.name : suggestedName()
                showSave = true
            } label: {
                Image(systemName: model.studioIsSaved && !model.studioHasChanges ? "checkmark.circle.fill" : "square.and.arrow.down")
            }
            .accessibilityLabel("Save outfit")
            .accessibilityIdentifier("studio.save")
            .disabled(model.studio.items.isEmpty)
        }
    }

    private func suggestedName() -> String {
        let pieces = model.studio.items.compactMap { model.garment($0.garmentID) }.map(GarmentSummary.init)
        var names = Set(model.library.outfits.map(\.name))
        return AutoAssembler.uniqueName(OutfitNamer.name(for: pieces), in: &names)
    }

    private func shuffle() {
        shuffleSeed &+= 0x9E37_79B9
        let result = model.generateOutfits(count: 1, locked: [], includeOuterwear: true, includeAccessories: true,
                                           seed: shuffleSeed ^ UInt64(Date().timeIntervalSince1970))
        if let suggestion = result.suggestions.first {
            model.applyToStudio(garmentIDs: suggestion.garmentIDs)
        } else if !result.missing.isEmpty {
            model.alert = AppAlert(title: "Add more clothes",
                                   message: "To mix outfits, add at least one \(result.missing.map { $0.displayName.lowercased() }.joined(separator: " and ")).")
        }
    }
}

extension Outfit {
    func hasTopAndBottom(in library: Library) -> Bool {
        let categories = Set(items.compactMap { library.garment($0.garmentID)?.category })
        return categories.contains(.top) && (categories.contains(.bottom) || categories.contains(.dress))
    }
}
