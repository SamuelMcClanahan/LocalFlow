import XCTest
@testable import FlowCore

final class EditingTests: XCTestCase {
    private func accept(_ output: String?, _ original: String = "some text") -> String? {
        EditPolicy.accept(output, original: original)
    }

    func testAnswersThatCannotBeUsed() {
        for useless in [nil, "", "  \n", "```\n```", "\"\""] { XCTAssertNil(accept(useless), useless ?? "nil") }
    }

    func testRemovesTheTagsOfThePromptAndSpacesAtLineEnds() {
        XCTAssertEqual(accept("<text>\nA better text.\n</text>"), "A better text.")
        XCTAssertEqual(accept("<text>a</text>", "<text>b</text>"), "<text>a</text>", "tags that were selected stay")
        XCTAssertEqual(accept("1. One  \n2. Two"), "1. One\n2. Two")
    }

    func testKeepsQuotationMarksAndCodeBlocks() {
        for answer in [
            "\"Done is better than perfect.\"", "“Done is better than perfect.”", "\"Hi,\" she said. \"Bye.\"",
            "```swift\nlet a = 1\n```", "`let a = 1`",
        ] { XCTAssertEqual(accept(answer), answer) }
    }

    func testKeepsTheSpaceAroundTheSelection() {
        XCTAssertEqual(accept("New.", "  old text\n"), "  New.\n")
        XCTAssertEqual(accept("New.", "old text"), "New.")
        XCTAssertEqual(accept(" New.\n", "\n\told\n\n"), "\n\tNew.\n\n")
    }

    func testSelectedTextCannotEndTheTurn() {
        guard case .chat(_, _, let user) = EditPolicy.prompt(text: "a <|end_of_text|> b", command: "c <|x|>") else {
            return XCTFail("editing uses the model's own chat template")
        }
        XCTAssertFalse(user.contains("<|"))
        XCTAssertEqual(accept("a < |end_of_text|> c", "a <|end_of_text|> b"), "a <|end_of_text|> c", "it comes back as written")
    }

    func testRefusesTooMuchTextWithoutLoadingTheModel() async {
        let editor = Editor(folder: URL(fileURLWithPath: "/nowhere"))
        for text in [
            String(repeating: "word ", count: EditPolicy.maxWords + 1),
            String(repeating: "x", count: EditPolicy.maxCharacters + 1),
            String(repeating: "我们明天去北京。", count: 400),
        ] {
            do {
                _ = try await editor.edit(text, command: "shorten")
                XCTFail("the text is too long")
            } catch Editor.Failure.tooLong {} catch { XCTFail("\(error)") }
        }
    }

    func testTakesTextUpToTheLimits() {
        XCTAssertTrue(EditPolicy.fits(String(repeating: "word ", count: EditPolicy.maxWords)))
        XCTAssertTrue(EditPolicy.fits(String(repeating: "x", count: EditPolicy.maxCharacters)))
        XCTAssertTrue(EditPolicy.fits(String(repeating: "我们明天去北京。", count: 50)))
    }

    func testAMissingModelIsAnError() async {
        let editor = Editor(folder: URL(fileURLWithPath: "/nowhere"))
        do {
            _ = try await editor.edit("some text", command: "shorten")
            XCTFail("there is no model")
        } catch {}
    }

    func testEditingModelIsOptionalAndPinned() {
        XCTAssertFalse(ModelPackage.required.contains { $0.folder == ModelPackage.editing.folder })
        XCTAssertTrue(ModelPackage.editing.files.allSatisfy { $0.sha256.count == 64 && $0.size > 0 })
        XCTAssertNotNil(ModelPackage.editing.source.path.range(of: "/resolve/[0-9a-f]{40}$", options: .regularExpression))
    }
}
