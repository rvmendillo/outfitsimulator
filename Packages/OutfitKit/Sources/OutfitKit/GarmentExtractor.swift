#if canImport(Vision) && canImport(CoreML)
import CoreGraphics
import Foundation

/// A piece separated from a photo, ready to be reviewed and saved.
public struct ExtractedPiece: Identifiable, @unchecked Sendable {
    public enum Origin: Equatable, Sendable {
        /// Found by the clothing parser on a photo of a person.
        case parsed
        /// A separate object found by subject lifting or background keying.
        case object
    }

    public let id = UUID()
    public var category: GarmentCategory
    public var name: String
    /// Opaque crop of the original photo around the piece.
    public var source: RGBABitmap
    /// Soft mask over `source`.
    public var mask: AlphaMask
    public var anchors: GarmentAnchors
    public var dominantColor: SRGBColor
    public var palette: [SRGBColor]
    /// Share of the photo the piece covers (0...1).
    public var areaFraction: Double
    public var origin: Origin
    /// Where `source` was cropped from, in the processed photo's pixels.
    public var cropRect: PixelRect
    /// Body joints in `source` coordinates (photos of a person only).
    public var pose: PoseJoints?
    /// The photographed person's head height / shoulder width in pixels.
    public var referenceHeadHeight: Double?
    public var referenceShoulderWidth: Double?

    /// Fit guides for another category (when the user re-labels the piece).
    public func anchors(for category: GarmentCategory) -> GarmentAnchors {
        var anchors = AnchorEstimator.estimate(category: category, mask: mask, pose: pose)
        anchors.sourceHeadHeight = referenceHeadHeight
        anchors.sourceShoulderWidth = referenceShoulderWidth
        return anchors
    }

    /// Rebuilds the RGBA cut-out from `source` and `mask`.
    public func cutout() -> RGBABitmap {
        CutoutComposer.compose(source: source, mask: mask)
    }
}

public struct ExtractionResult: @unchecked Sendable {
    public enum Kind: Equatable, Sendable {
        case wornOutfit
        case separateItems
        case nothingFound
    }

    public var kind: Kind
    public var pieces: [ExtractedPiece]
    public var pose: PoseJoints?
}

/// Separates garments from a photo.
///
/// * Photos of a person: the clothing parser labels each pixel (top, trousers,
///   shoes, ...); edges are refined with the person matte and fit guides come
///   from the detected body pose.
/// * Flat-lays / product photos: each foreground object (Vision subject
///   lifting, or background keying as a fallback) becomes a piece, labelled by
///   the parser's majority vote when possible.
public final class GarmentExtractor: @unchecked Sendable {
    public let parser: ClothingParser?
    /// Longest side used for processing and stored cut-outs.
    public var workingMaxSide = 1600

    public init(parser: ClothingParser?) {
        self.parser = parser
    }

    struct Group {
        var category: GarmentCategory
        var labels: Set<ParserLabel>
        var minArea: Double
        var maxComponents: Int
        var refineWithMatte: Bool
        var name: String
    }

    static let groups: [Group] = [
        Group(category: .top, labels: [.upperClothes], minArea: 0.004, maxComponents: 3, refineWithMatte: true, name: "Top"),
        Group(category: .dress, labels: [.dress], minArea: 0.004, maxComponents: 2, refineWithMatte: true, name: "Dress"),
        Group(category: .bottom, labels: [.pants], minArea: 0.004, maxComponents: 2, refineWithMatte: true, name: "Trousers"),
        Group(category: .bottom, labels: [.skirt], minArea: 0.004, maxComponents: 2, refineWithMatte: true, name: "Skirt"),
        Group(category: .shoes, labels: [.leftShoe, .rightShoe], minArea: 0.0012, maxComponents: 2, refineWithMatte: true, name: "Shoes"),
        Group(category: .hat, labels: [.hat], minArea: 0.0008, maxComponents: 1, refineWithMatte: true, name: "Hat"),
        Group(category: .eyewear, labels: [.sunglasses], minArea: 0.0002, maxComponents: 1, refineWithMatte: false, name: "Sunglasses"),
        Group(category: .bag, labels: [.bag], minArea: 0.002, maxComponents: 1, refineWithMatte: false, name: "Bag"),
        Group(category: .scarf, labels: [.scarf], minArea: 0.002, maxComponents: 1, refineWithMatte: true, name: "Scarf"),
        Group(category: .belt, labels: [.belt], minArea: 0.0008, maxComponents: 1, refineWithMatte: true, name: "Belt"),
    ]

    public func extract(from input: CGImage) throws -> ExtractionResult {
        let image = ImageCodec.downscaled(input, maxSide: workingMaxSide)
        guard let bitmap = RGBABitmap(cgImage: image) else { throw ImageError.contextFailed }

        let labelMap = try parser?.parse(image)
        let bodyFraction = labelMap?.fraction(of: Set(ParserLabel.allCases.filter(\.isBodyPart))) ?? 0
        let garmentFraction = labelMap?.fraction(of: Set(ParserLabel.allCases.filter { $0.garmentCategory != nil })) ?? 0

        if let labelMap, bodyFraction >= 0.003, garmentFraction >= 0.004 {
            let pieces = try extractWorn(image: image, bitmap: bitmap, labelMap: labelMap)
            if !pieces.pieces.isEmpty { return pieces }
        }
        let objects = extractObjects(image: image, bitmap: bitmap, labelMap: labelMap)
        return ExtractionResult(kind: objects.isEmpty ? .nothingFound : .separateItems, pieces: objects, pose: nil)
    }

    // MARK: Worn outfits

    func extractWorn(image: CGImage, bitmap: RGBABitmap, labelMap: LabelMap) throws -> ExtractionResult {
        let w = image.width, h = image.height
        let matte = try? PersonSegmenter.matte(for: image)
        let pose = try? PoseDetector.detect(in: image)
        let face = try? FaceAnalyzer.detect(in: image)
        let reference = Self.references(pose: pose, face: face)
        // Upsampling the 512x512 label map leaves stair-stepped edges; blur
        // by about one label pixel and re-sharpen for smooth outlines.
        let smoothing = max(1, Int((Double(max(w, h)) / Double(max(labelMap.width, 1))).rounded()))
        // Exposed body parts: anything of these inside a garment is a stray
        // shape (a hand, an ankle, the neck) or covers fabric that is repainted.
        let body = labelMap.mask(for: [.face, .leftArm, .rightArm, .leftLeg, .rightLeg], width: w, height: h)
            .blurred(radius: smoothing)
            .contrastStretched(low: 90, high: 166)
        var pieces: [ExtractedPiece] = []
        for group in Self.groups {
            guard labelMap.fraction(of: group.labels) >= group.minArea else { continue }
            var mask = labelMap.mask(for: group.labels, width: w, height: h)
                .blurred(radius: smoothing)
                .contrastStretched(low: 90, high: 166)
            if group.refineWithMatte, let matte {
                let refined = mask.multiplied(by: matte)
                // Only trust the matte when it keeps most of the garment.
                if Double(refined.setCount()) >= 0.6 * Double(mask.setCount()) {
                    mask = refined
                }
            }
            mask = mask.keepingLargestComponents(maxCount: group.maxComponents, minRelativeArea: 0.08)
            let cleaned = Self.cleanUpWorn(mask: mask, body: body, category: group.category, maxComponents: group.maxComponents)
            guard var piece = makePiece(bitmap: bitmap, mask: cleaned.mask, category: group.category, baseName: group.name,
                                        pose: pose, origin: .parsed, repaint: cleaned.repaint) else { continue }
            piece.referenceHeadHeight = reference.head
            piece.referenceShoulderWidth = reference.shoulders
            piece.anchors.sourceHeadHeight = reference.head
            piece.anchors.sourceShoulderWidth = reference.shoulders
            pieces.append(piece)
        }
        return ExtractionResult(kind: .wornOutfit, pieces: pieces, pose: pose)
    }

    /// Removes stray shapes from a worn garment and finds the areas to
    /// repaint so the piece looks like the whole garment:
    /// * body parts inside it (hands, neck, ankles) are cut away, thin slivers
    ///   are opened away and only the main pieces kept;
    /// * on tops, coats and dresses, places where an arm or hand crossed the
    ///   garment are closed and repainted with fabric; small holes are closed
    ///   and repainted for every garment. (Gaps are never bridged on trousers
    ///   or shoes, so legs and pairs stay separate.)
    static func cleanUpWorn(mask: AlphaMask, body: AlphaMask, category: GarmentCategory, maxComponents: Int) -> (mask: AlphaMask, repaint: AlphaMask?) {
        guard let box = mask.boundingBox() else { return (mask, nil) }
        let size = max(box.width, box.height)
        let bridge = (category == .top || category == .outerwear || category == .dress) ? max(2, size / 30) : 0
        let margin = bridge + 4
        let crop = box.expanded(by: margin, clampedToWidth: mask.width, height: mask.height)
        var garment = mask.cropped(to: crop)
        let skin = body.cropped(to: crop)

        garment = garment.subtracting(skin.dilated(radius: 1))
        // Shoes: drop anything under 15% of a shoe (ground, socks); same rule
        // as the sole measurement, so nothing visible hangs below the soles.
        garment = garment.opened(radius: max(1, size / 160))
            .keepingLargestComponents(maxCount: maxComponents, minRelativeArea: category == .shoes ? 0.15 : 0.08)
        var repaint = AlphaMask(width: garment.width, height: garment.height)
        if bridge > 0 {
            let closed = garment.dilated(radius: bridge).eroded(radius: bridge)
            let bridged = closed.added(comparedTo: garment)
            // Only bridge across skin (an arm over the jacket), never background.
            repaint = bridged.multiplied(by: skin.thresholded(128))
        }
        let withBridges = garment.union(repaint)
        let holesClosed = withBridges.fillingHoles(maxHoleFraction: 0.04)
        repaint = repaint.union(holesClosed.added(comparedTo: withBridges))
        // Paste back into a full-size mask.
        var out = AlphaMask(width: mask.width, height: mask.height)
        var paint = AlphaMask(width: mask.width, height: mask.height)
        for y in 0..<holesClosed.height {
            for x in 0..<holesClosed.width {
                out[crop.minX + x, crop.minY + y] = holesClosed[x, y]
                paint[crop.minX + x, crop.minY + y] = repaint[x, y]
            }
        }
        return (out, repaint.setCount() > 0 ? paint : nil)
    }

    /// The photographed person's head height (from the face: eye-to-chin is
    /// half a head) and shoulder seam width (from the pose), in pixels.
    static func references(pose: PoseJoints?, face: FaceLandmarks?) -> (head: Double?, shoulders: Double?) {
        var head: Double?
        if let face, face.eyeToChin > 4 {
            head = face.eyeToChin / Anthropometry.eyeLineFraction
        }
        var shoulders: Double?
        if let l = pose?.shoulderL, let r = pose?.shoulderR {
            let d = l.distance(to: r) * (1 + 2 * AnchorEstimator.shoulderJointToSeamExpansion)
            if d > 8 { shoulders = d }
        }
        // Reject inconsistent pairs (e.g. a face from a poster in the background):
        // shoulders are about 1.6-2.6 head heights wide.
        if let hh = head, let sw = shoulders {
            let ratio = sw / hh
            if ratio < 1.2 || ratio > 3.2 { head = nil }
        }
        return (head, shoulders)
    }

    // MARK: Separate items

    func extractObjects(image: CGImage, bitmap: RGBABitmap, labelMap: LabelMap?) -> [ExtractedPiece] {
        var masks: [AlphaMask] = []
        if let instances = try? SubjectSegmenter.instanceMasks(for: image), !instances.isEmpty {
            masks = instances
        } else if let keyed = BackgroundKeyer.foregroundMask(bitmap) {
            masks = BackgroundKeyer.split(keyed)
        }
        let minArea = 0.004 * Double(image.width * image.height)
        var pieces: [ExtractedPiece] = []
        var shoeMasks: [AlphaMask] = []
        let garmentLabels = Set(ParserLabel.allCases.filter { $0.garmentCategory != nil })
        // An instance can contain several disconnected objects; split them.
        let objectMasks = masks.flatMap { BackgroundKeyer.split($0, minAreaFraction: 0.004) }
        for raw in objectMasks {
            let opened = raw.opened(radius: max(1, Int(Double(max(image.width, image.height)) * 0.0025)))
                .keepingLargestComponents(maxCount: 1, minRelativeArea: 0)
            let mask = opened.fillingHoles(maxHoleFraction: 0.04)
            let repaint = mask.added(comparedTo: opened)
            guard Double(mask.setCount()) >= minArea else { continue }
            // Trust the parser's vote only when it clearly covers the object.
            var label: ParserLabel?
            if let vote = labelMap?.dominantLabel(in: mask, among: garmentLabels), vote.coverage >= 0.3 {
                label = vote.label
            }
            let category = label?.garmentCategory ?? Self.guessCategory(for: mask)
            if category == .shoes {
                shoeMasks.append(mask)
                continue
            }
            let name: String
            switch label {
            case .pants?: name = "Trousers"
            case .skirt?: name = "Skirt"
            case .sunglasses?: name = "Sunglasses"
            default: name = category.displayName
            }
            if let piece = makePiece(bitmap: bitmap, mask: mask, category: category, baseName: name, pose: nil, origin: .object,
                                     repaint: repaint.setCount() > 0 ? repaint : nil) {
                pieces.append(piece)
            }
        }
        // A pair of shoes photographed together becomes one piece.
        if !shoeMasks.isEmpty {
            var pairs: [AlphaMask] = []
            var remaining = shoeMasks
            while !remaining.isEmpty {
                var current = remaining.removeFirst()
                if let partnerIndex = remaining.firstIndex(where: { Self.areSimilarSize(current, $0) }) {
                    current = current.union(remaining.remove(at: partnerIndex))
                }
                pairs.append(current)
            }
            for mask in pairs {
                if let piece = makePiece(bitmap: bitmap, mask: mask, category: .shoes, baseName: "Shoes", pose: nil, origin: .object) {
                    pieces.append(piece)
                }
            }
        }
        return pieces.sorted { lhs, rhs in
            let li = GarmentCategory.closetOrder.firstIndex(of: lhs.category) ?? 0
            let ri = GarmentCategory.closetOrder.firstIndex(of: rhs.category) ?? 0
            return li != ri ? li < ri : lhs.areaFraction > rhs.areaFraction
        }
    }

    static func areSimilarSize(_ a: AlphaMask, _ b: AlphaMask) -> Bool {
        let ca = Double(a.setCount()), cb = Double(b.setCount())
        guard ca > 0, cb > 0 else { return false }
        return min(ca, cb) / max(ca, cb) > 0.5
    }

    /// Without the parser, guess from the outline: long → bottom, wide and
    /// short → shoes, otherwise a top.
    static func guessCategory(for mask: AlphaMask) -> GarmentCategory {
        guard let box = mask.boundingBox() else { return .top }
        let aspect = Double(box.height) / Double(max(box.width, 1))
        if aspect > 1.9 { return .bottom }
        if aspect < 0.55 { return .shoes }
        return .top
    }

    // MARK: Piece construction

    func makePiece(bitmap: RGBABitmap, mask fullMask: AlphaMask, category: GarmentCategory, baseName: String, pose: PoseJoints?,
                   origin: ExtractedPiece.Origin, repaint fullRepaint: AlphaMask? = nil) -> ExtractedPiece? {
        guard let box = fullMask.boundingBox(threshold: 100) else { return nil }
        let padding = max(4, Int(Double(max(box.width, box.height)) * 0.03))
        let crop = box.expanded(by: padding, clampedToWidth: bitmap.width, height: bitmap.height)
        var source = bitmap.cropped(to: crop)
        let mask = fullMask.cropped(to: crop)
        guard source.width > 2, source.height > 2 else { return nil }
        if let fullRepaint {
            // Paint over covered or closed-up areas with the surrounding fabric.
            let repaint = fullRepaint.cropped(to: crop)
            let known = mask.thresholded(200).subtracting(repaint)
            GapFiller.fill(pixels: &source.pixels, width: source.width, height: source.height, region: repaint, known: known)
        }
        let localPose = pose?.translated(by: CGPoint(x: crop.minX, y: crop.minY))
        let anchors = AnchorEstimator.estimate(category: category, mask: mask, pose: localPose)
        let cutout = CutoutComposer.compose(source: source, mask: mask)
        let swatches = ColorPalette.dominantColors(samples: CutoutComposer.colorSamples(cutout), k: 3)
        let dominant = swatches.first?.color ?? SRGBColor(r: 0.5, g: 0.5, b: 0.5)
        let colorName = ColorNaming.name(for: dominant)
        return ExtractedPiece(
            category: category,
            name: "\(colorName) \(baseName)",
            source: source,
            mask: mask,
            anchors: anchors,
            dominantColor: dominant,
            palette: swatches.map(\.color),
            areaFraction: Double(fullMask.setCount()) / Double(max(1, bitmap.width * bitmap.height)),
            origin: origin,
            cropRect: crop,
            pose: localPose,
            referenceHeadHeight: nil,
            referenceShoulderWidth: nil
        )
    }
}
#endif
