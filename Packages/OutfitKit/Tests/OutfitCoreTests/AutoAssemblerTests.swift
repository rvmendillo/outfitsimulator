import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import XCTest
@testable import OutfitCore

final class AutoAssemblerTests: XCTestCase {
    private func g(_ category: GarmentCategory, _ hex: String) -> GarmentSummary {
        GarmentSummary(id: UUID(), category: category, color: SRGBColor(hex: hex)!)
    }

    func testPhotoOfAPersonBecomesThatOutfit() throws {
        let top = g(.top, "#B98B5B"), jeans = g(.bottom, "#5B7DA8"), shoes = g(.shoes, "#C8C8C8"), hat = g(.hat, "#3B3B3F")
        let closet = [top, jeans, shoes, hat]
        let result = AutoAssembler.assemble(closet: closet, newGarmentIDs: Set(closet.map(\.id)),
                                            photoGroups: [[top.id, jeans.id, shoes.id, hat.id]],
                                            existingSignatures: [], maxMixes: 0, seed: 1)
        XCTAssertEqual(result.count, 1)
        let look = try XCTUnwrap(result.first)
        XCTAssertEqual(look.kind, .asPhotographed)
        XCTAssertEqual(Set(look.garmentIDs), Set(closet.map(\.id)))
        // Back-to-front: shoes, bottom, top, hat.
        XCTAssertEqual(look.garmentIDs, [shoes.id, jeans.id, top.id, hat.id])
        XCTAssertEqual(look.name, "Camel & Denim look")
    }

    func testIncompletePhotosAreNotTurnedIntoOutfits() {
        let hat = g(.hat, "#151515"), shoes = g(.shoes, "#151515"), top = g(.top, "#FFFFFF")
        let result = AutoAssembler.assemble(closet: [hat, shoes, top], newGarmentIDs: [hat.id, shoes.id, top.id],
                                            photoGroups: [[hat.id, shoes.id, top.id]], existingSignatures: [], maxMixes: 0, seed: 1)
        XCTAssertTrue(result.isEmpty, "a top without a bottom is not a full outfit")
    }

    func testDuplicateCategoriesKeepTheFirstAndDressWinsOverSeparates() throws {
        let pants = g(.bottom, "#151515"), skirt = g(.bottom, "#C62828"), top = g(.top, "#FFFFFF")
        let a = AutoAssembler.assemble(closet: [pants, skirt, top], newGarmentIDs: [], photoGroups: [[top.id, pants.id, skirt.id]],
                                       existingSignatures: [], maxMixes: 0, seed: 1)
        XCTAssertEqual(Set(try XCTUnwrap(a.first).garmentIDs), [top.id, pants.id])

        let dress = g(.dress, "#6D1A2B"), shoes = g(.shoes, "#151515")
        let b = AutoAssembler.assemble(closet: [dress, top, shoes], newGarmentIDs: [], photoGroups: [[top.id, dress.id, shoes.id]],
                                       existingSignatures: [], maxMixes: 0, seed: 1)
        XCTAssertEqual(Set(try XCTUnwrap(b.first).garmentIDs), [dress.id, shoes.id])
    }

    func testMixesAlwaysUseANewPieceAndNeverRepeat() {
        let old = [g(.top, "#FFFFFF"), g(.top, "#1F2A44"), g(.bottom, "#151515"), g(.bottom, "#D6C3A3"), g(.shoes, "#6B4428")]
        let new = [g(.top, "#C62828"), g(.bottom, "#5B7DA8"), g(.shoes, "#F4F4F2")]
        let closet = old + new
        let existing: Set<[UUID]> = [[old[0].id, old[2].id].sorted { $0.uuidString < $1.uuidString }]
        let result = AutoAssembler.assemble(closet: closet, newGarmentIDs: Set(new.map(\.id)), photoGroups: [],
                                            existingSignatures: existing, maxMixes: 6, seed: 42)
        XCTAssertEqual(result.count, 6)
        XCTAssertTrue(result.allSatisfy { $0.kind == .mix })
        let newIDs = Set(new.map(\.id))
        for look in result {
            XCTAssertTrue(look.garmentIDs.contains(where: newIDs.contains), "uses a new piece")
            XCTAssertFalse(existing.contains(look.signature))
            let categories = look.garmentIDs.compactMap { id in closet.first { $0.id == id }?.category }
            XCTAssertTrue(AutoAssembler.isComplete(categories))
        }
        XCTAssertEqual(Set(result.map(\.signature)).count, result.count)
        XCTAssertEqual(Set(result.map(\.name)).count, result.count, "names are unique")
    }

    func testPhotoOutfitIsNotDuplicatedAsAMix() throws {
        let top = g(.top, "#FFFFFF"), bottom = g(.bottom, "#151515")
        let result = AutoAssembler.assemble(closet: [top, bottom], newGarmentIDs: [top.id, bottom.id],
                                            photoGroups: [[top.id, bottom.id]], existingSignatures: [], maxMixes: 5, seed: 3)
        XCTAssertEqual(result.count, 1, "the only combination is the photographed one")
        XCTAssertEqual(try XCTUnwrap(result.first).kind, .asPhotographed)
    }

    func testDeterministicAndEmptyInputs() {
        let closet = [g(.top, "#FFFFFF"), g(.top, "#C62828"), g(.bottom, "#151515"), g(.bottom, "#5B7DA8")]
        let ids = Set(closet.map(\.id))
        let a = AutoAssembler.assemble(closet: closet, newGarmentIDs: ids, photoGroups: [], existingSignatures: [], seed: 9)
        let b = AutoAssembler.assemble(closet: closet, newGarmentIDs: ids, photoGroups: [], existingSignatures: [], seed: 9)
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.count, 4, "2 tops x 2 bottoms")
        XCTAssertTrue(AutoAssembler.assemble(closet: [], newGarmentIDs: [], photoGroups: [], existingSignatures: [], seed: 1).isEmpty)
    }

    func testUniqueNames() {
        var names: Set<String> = ["Navy look", "Navy look 2"]
        XCTAssertEqual(AutoAssembler.uniqueName("Navy look", in: &names), "Navy look 3")
        XCTAssertEqual(AutoAssembler.uniqueName("Red look", in: &names), "Red look")
        XCTAssertTrue(names.contains("Navy look 3"))
        XCTAssertEqual(OutfitNamer.name(for: []), "Look")
        XCTAssertEqual(OutfitNamer.name(for: [g(.dress, "#C62828"), g(.shoes, "#151515")]), "Red look")
    }
}
