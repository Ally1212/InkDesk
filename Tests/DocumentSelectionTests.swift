import Foundation
import XCTest
@testable import InkDesk

final class DocumentSelectionTests: XCTestCase {
    func testTogglesAndExtendsFromAStableAnchorInDisplayedOrder() {
        let rows = (0..<5).map { _ in UUID() }
        var selection = DocumentSelection(ids: [rows[1]], anchor: rows[1], togglesOnClick: false)
        selection.select(rows[4], visible: rows, extendingRange: true, addingRange: false)
        XCTAssertEqual(selection.ids, Set(rows[1...4]))

        selection.select(rows[2], visible: rows, extendingRange: true, addingRange: false)
        XCTAssertEqual(selection.ids, [rows[1], rows[2]])

        selection.select(rows[0], visible: rows, extendingRange: false, addingRange: false)
        XCTAssertEqual(selection.ids, [rows[0], rows[1], rows[2]])
        selection.select(rows[1], visible: rows, extendingRange: false, addingRange: false)
        XCTAssertEqual(selection.ids, [rows[0], rows[2]])
    }

    func testRestrictionsPreventActingOnHiddenDocuments() {
        let rows = (0..<4).map { _ in UUID() }
        var selection = DocumentSelection(togglesOnClick: true)
        selection.selectAll(rows)
        selection.restrict(to: [rows[1], rows[3]])
        XCTAssertEqual(selection.ids, [rows[1], rows[3]])
        XCTAssertNil(selection.anchor)

        selection.select(rows[3], visible: [rows[1], rows[3]], extendingRange: true, addingRange: false)
        XCTAssertEqual(selection.ids, [rows[3]])
        XCTAssertEqual(selection.anchor, rows[3])
    }
}
