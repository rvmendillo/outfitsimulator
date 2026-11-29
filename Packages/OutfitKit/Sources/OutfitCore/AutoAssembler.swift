import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// An outfit the app assembles by itself after an upload.
public struct AssembledOutfit: Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// The pieces of one photo of a person, re-dressed on the avatar.
        case asPhotographed
        /// A new combination mixed from the closet.
        case mix
    }

    public var kind: Kind
    public var name: String
    /// Garments in back-to-front order.
    public var garmentIDs: [UUID]

    public init(kind: Kind, name: String, garmentIDs: [UUID]) {
        self.kind = kind
        self.name = name
        self.garmentIDs = garmentIDs
    }

    public var signature: [UUID] {
        garmentIDs.sorted { $0.uuidString < $1.uuidString }
    }
}

/// Turns freshly uploaded pieces into complete outfits without any user input:
/// every photo of a person becomes the outfit it showed, and the closet is
/// mixed into new combinations that use the new pieces.
public enum AutoAssembler {
    public static let defaultMixCount = 8

    /// - Parameters:
    ///   - closet: every garment, including the new ones.
    ///   - newGarmentIDs: garments added by this upload.
    ///   - photoGroups: for each uploaded photo of a person, its garments in the
    ///     order they were found.
    ///   - existingSignatures: outfits that already exist (never recreated).
    ///   - existingNames: outfit names already in use (new names are unique).
    public static func assemble(
        closet: [GarmentSummary],
        newGarmentIDs: Set<UUID>,
        photoGroups: [[UUID]],
        existingSignatures: Set<[UUID]>,
        existingNames: Set<String> = [],
        maxMixes: Int = AutoAssembler.defaultMixCount,
        seed: UInt64
    ) -> [AssembledOutfit] {
        let byID = Dictionary(closet.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = existingSignatures
        var names = existingNames
        var result: [AssembledOutfit] = []

        // 1. Each photo of a person, as photographed.
        for group in photoGroups {
            var pieces: [GarmentSummary] = []
            var categories = Set<GarmentCategory>()
            for id in group {
                guard let piece = byID[id] else { continue }
                if piece.category.isExclusive && categories.contains(piece.category) { continue }
                categories.insert(piece.category)
                pieces.append(piece)
            }
            // A dress replaces separates if both were found.
            if categories.contains(.dress) {
                pieces.removeAll { $0.category == .top || $0.category == .bottom }
            }
            guard isComplete(pieces.map(\.category)) else { continue }
            let ordered = backToFront(pieces)
            let signature = ordered.map(\.id).sorted { $0.uuidString < $1.uuidString }
            guard seen.insert(signature).inserted else { continue }
            let name = uniqueName(OutfitNamer.name(for: ordered), in: &names)
            result.append(AssembledOutfit(kind: .asPhotographed, name: name, garmentIDs: ordered.map(\.id)))
        }

        // 2. New mixes that use at least one new piece.
        if maxMixes > 0 {
            let options = GeneratorOptions(count: maxMixes * 4, excludedSignatures: seen, seed: seed)
            let generated = OutfitGenerator.generate(from: closet, options: options).suggestions
            var mixes = 0
            for suggestion in generated where mixes < maxMixes {
                if !newGarmentIDs.isEmpty && !suggestion.garmentIDs.contains(where: newGarmentIDs.contains) { continue }
                guard seen.insert(suggestion.signature).inserted else { continue }
                let pieces = suggestion.garmentIDs.compactMap { byID[$0] }
                let name = uniqueName(OutfitNamer.name(for: pieces), in: &names)
                result.append(AssembledOutfit(kind: .mix, name: name, garmentIDs: suggestion.garmentIDs))
                mixes += 1
            }
        }
        return result
    }

    /// A wearable outfit: top + bottom, or a dress.
    public static func isComplete(_ categories: [GarmentCategory]) -> Bool {
        let set = Set(categories)
        return set.contains(.dress) || (set.contains(.top) && set.contains(.bottom))
    }

    static func backToFront(_ pieces: [GarmentSummary]) -> [GarmentSummary] {
        pieces.enumerated()
            .sorted { lhs, rhs in
                lhs.element.category.baseZ != rhs.element.category.baseZ
                    ? lhs.element.category.baseZ < rhs.element.category.baseZ
                    : lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    /// `base`, or `base 2`, `base 3`, ... if taken. Records the chosen name.
    public static func uniqueName(_ base: String, in names: inout Set<String>) -> String {
        var candidate = base
        var n = 2
        while names.contains(candidate) {
            candidate = "\(base) \(n)"
            n += 1
        }
        names.insert(candidate)
        return candidate
    }
}

/// Short, readable outfit names from the main pieces' colours.
public enum OutfitNamer {
    public static func name(for pieces: [GarmentSummary]) -> String {
        let order: [GarmentCategory] = [.dress, .outerwear, .top, .bottom]
        var colors: [String] = []
        for category in order {
            for piece in pieces where piece.category == category {
                let name = ColorNaming.name(for: piece.color)
                if !colors.contains(name) { colors.append(name) }
            }
        }
        guard !colors.isEmpty else { return "Look" }
        return colors.prefix(2).joined(separator: " & ") + " look"
    }
}
