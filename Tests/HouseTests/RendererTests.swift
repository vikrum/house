import XCTest
import AppKit
@testable import House

final class RendererTests: XCTestCase {
    private func render(_ source: String) throws -> Page {
        try Renderer(size: 17, file: URL(fileURLWithPath: "/tmp/sample.md")).render(source)
    }

    func testUnicodeOutline() throws {
        let page = try render("# 🏠 House\n\nText\n\n## One *more*")
        XCTAssertEqual(page.sections.map(\.level), [1, 2])
        XCTAssertEqual(page.sections.last?.offset, (page.text.string as NSString).range(of: "One more").location)
        XCTAssertEqual(Section.slug(page.sections[1].title), "one-more")
    }

    func testInline() throws {
        let page = try render("**Bold** and [next](notes.md) and `code`.")
        XCTAssertEqual(page.text.string, "Bold and next and code.\n")
        let link = page.text.attribute(.link, at: 9, effectiveRange: nil) as? URL
        XCTAssertEqual(link?.path, "/tmp/notes.md")
        let font = try XCTUnwrap(page.text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.bold))
    }

    func testBlocks() throws {
        let page = try render("""
        3. Three
        4. Four

        - [x] Read

        ```swift
        **literal**
        ```

        | A | B |
        |---|---|
        | 1 | 2 |
        """)
        XCTAssertEqual(page.text.string, "3.\tThree\n4.\tFour\n☑\tRead\n**literal**\nA\tB\n1\t2\n")
    }

    func testLargeDocument() throws {
        let page = try render(String(repeating: "## Section\n\nA **short** paragraph.\n\n", count: 2000))
        XCTAssertEqual(page.sections.count, 2000)
    }
}
