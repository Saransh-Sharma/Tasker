import SwiftUI
import XCTest
@testable import KnowledgeFeature

@MainActor
final class NoteEditorWidthTests: XCTestCase {
    func testCommandBarFitsEveryPhoneWidth() {
        for width in [320, 375, 402, 440] as [CGFloat] {
            let bar = KnowledgeNoteCommandBar(
                hasTextStyles: true,
                isImportingPhoto: false,
                photoSelection: .constant(nil),
                symbol: { _ in "plus" },
                onInsert: { _ in },
                onAttachFile: {},
                onLinkNote: {},
                onCommand: { _ in }
            )
            let size = UIHostingController(rootView: bar).sizeThatFits(in: CGSize(width: width, height: 400))
            XCTAssertLessThanOrEqual(size.width, width)
            XCTAssertLessThan(size.height, 90, "The tools should stay on one row at \(width) pt")
        }
    }

    func testReturnInATitleLeavesOneParagraph() {
        XCTAssertEqual(KnowledgeTitleReturn.singleParagraph("Secret plan\n"), "Secret plan")
        XCTAssertEqual(KnowledgeTitleReturn.singleParagraph("Secret\nplan"), "Secret plan")
    }
}
