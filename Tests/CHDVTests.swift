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

    func testModelCatalogLogicFilterAndFastPower() {
        let m1 = ModelOption(json: ["model": "AIShop/claude-haiku-4-5", "display_name": "Claude Haiku 4.5", "provider": "AIShop", "max_context_size": 200000])
        let m2 = ModelOption(json: ["model": "AIShop/claude-opus-4-6", "display_name": "Claude Opus 4.6", "provider": "AIShop", "max_context_size": 200000])
        let m3 = ModelOption(json: ["model": "OpenAI/gpt-x", "display_name": "GPT X", "provider": "OpenAI", "max_context_size": 128000])
        XCTAssertTrue(ModelCatalogLogic.isFast(m1))
        XCTAssertTrue(ModelCatalogLogic.isPower(m2))
        XCTAssertEqual(ModelCatalogLogic.filter(models: [m1, m2, m3], query: "", filter: "prov:OpenAI", favorites: []).count, 1)
        XCTAssertEqual(ModelCatalogLogic.filter(models: [m1, m2, m3], query: "", filter: "fav", favorites: [m2.alias]).first?.alias, m2.alias)
        XCTAssertEqual(ModelCatalogLogic.filter(models: [m1, m2, m3], query: "haiku", filter: "all", favorites: []).count, 1)
    }

    func testTokenBalanceFormatting() {
        XCTAssertEqual(ModelCatalogLogic.fullTokens(1110448701), "1 110 448 701")
        XCTAssertTrue(ModelCatalogLogic.compactTokens(1_110_448_701).hasSuffix("млрд"))
        XCTAssertTrue(ModelCatalogLogic.compactTokens(54_841_493).contains("млн"))
    }

    func testQuickTemplatesAndContextLabels() {
        let list = [QuickTaskTemplate(title: "Проверка", prompt: "Проверь диски", folder: "/home/denya")]
        let enc = FeatureLogic.encodeTemplates(list)
        let dec = FeatureLogic.decodeTemplates(enc)
        XCTAssertEqual(dec.count, 1)
        XCTAssertEqual(dec.first?.title, "Проверка")
        XCTAssertEqual(FeatureLogic.contextGroupLabel("tool"), "Вывод команд и файлов")
        XCTAssertTrue(FeatureLogic.decodeTemplates("bad-json").count >= 3)
    }
}
