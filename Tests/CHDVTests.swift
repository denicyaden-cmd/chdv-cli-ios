import XCTest
@testable import CHDVCLI

final class CHDVCoreTests: XCTestCase {
    func testMarkdownTableAndCodeSplit() {
        let md = "Заголовок\n\n| Кол1 | Кол2 |\n| --- | --- |\n| A | B |\n\n```swift\nlet x = 1\n```"
        let blocks = RichMarkdownParser.parse(md)
        XCTAssertTrue(blocks.contains(where: { if case .table(let h, let r) = $0 { return h.count == 2 && r.count == 1 } else { return false } }))
        XCTAssertTrue(blocks.contains(where: { if case .code(let l, let c) = $0 { return l == "swift" && c.contains("let x") } else { return false } }))
    }

    func testThemeContrastTextThreshold() {
        XCTAssertTrue(ThemeManager.isLightHex("00E9A5"))
        XCTAssertFalse(ThemeManager.isLightHex("161616"))
        XCTAssertFalse(ThemeManager.isLightHex("4D6BFE"))
    }

    func testDiffAddedRemovedLines() {
        let lines = DiffComputer.make(old: "a\nb\nc", new: "a\nB\nc")
        XCTAssertEqual(lines.filter { $0.kind == .added }.count, 1)
        XCTAssertEqual(lines.filter { $0.kind == .removed }.count, 1)
        XCTAssertEqual(lines.filter { $0.kind == .context }.count, 2)
    }

    func testPromptExtrasIncludedInBody() {
        var ex = PromptExtras()
        ex.goalObjective = "Собрать релиз"
        ex.swarmMode = true
        ex.disabledTools = ["Bash"]
        let body = APIClient().buildPromptBody(text: "Старт", model: "AIShop/test", permissionMode: "auto", planMode: true, thinking: "low", attachments: [], extras: ex)
        XCTAssertEqual(body["model"] as? String, "AIShop/test")
        XCTAssertEqual(body["plan_mode"] as? Bool, true)
        XCTAssertEqual(body["swarm_mode"] as? Bool, true)
        XCTAssertEqual(body["goal_objective"] as? String, "Собрать релиз")
        XCTAssertEqual(body["disabled_tools"] as? [String], ["Bash"])
    }

    func testToolGroupMediaParsing() {
        let raw: [String: Any] = [
            "type": "tool_call", "item_id": "t1", "name": "ReadMediaFile", "status": "ended", "output": "ok",
            "media": [["kind": "image", "file_id": "f_123abc"]]
        ]
        let item = ChatItem.from(json: raw, turnId: "turn1")
        XCTAssertEqual(item.mediaRefs.count, 1)
        XCTAssertEqual(item.mediaRefs.first?.fileId, "f_123abc")
        XCTAssertEqual(item.mediaRefs.first?.isImage, true)
    }
}
