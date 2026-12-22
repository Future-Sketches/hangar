import Testing
@testable import CompanionCore

@Suite struct ConfigDocumentTests {
    func nonBlankLines(_ s: String) -> [String] {
        s.split(whereSeparator: \.isNewline).map { String($0) }.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.sorted()
    }

    @Test func extractsBothTablesFromSampleFile() throws {
        let original = try fixture("aerospace-sample.toml")
        let r = ConfigDocument.extractSetupTables(from: original)
        #expect(r.setupText.contains("1 = ['built-in', 'main']"))
        #expect(r.setupText.contains("inner.horizontal = 8"))
        #expect(!r.base.contains("[gaps]"))
        #expect(!r.base.contains("[workspace-to-monitor-force-assignment]"))
        #expect(r.base.contains("[key-mapping]"))
        let count = { (s: String) in s.components(separatedBy: "[[on-window-detected]]").count - 1 }
        #expect(count(r.base) == count(original))
        #expect(count(original) > 0)
        #expect(nonBlankLines(r.base + r.setupText) == nonBlankLines(original))
        #expect(r.notes.isEmpty)
        // order preserved: force-assignment table first, then gaps
        let fa = r.setupText.range(of: "[workspace-to-monitor-force-assignment]")!.lowerBound
        let g = r.setupText.range(of: "[gaps]")!.lowerBound
        #expect(fa < g)
        // the comment that describes the next table stays with it in the base
        #expect(r.base.contains("# Everything on Hyper"))
        #expect(!r.setupText.contains("# Everything on Hyper"))
    }

    @Test func renderThenParseRoundTrips() throws {
        let r = ConfigDocument.extractSetupTables(from: try fixture("aerospace-sample.toml"))
        let doc = try ConfigDocument.parse(ConfigDocument(base: r.base, managed: r.setupText).render())
        #expect(doc.managed == r.setupText)
        #expect(try ConfigDocument.parse(doc.render()) == doc)
    }

    @Test func parseIsIdempotentOnSecondRun() throws {
        let r = ConfigDocument.extractSetupTables(from: try fixture("aerospace-sample.toml"))
        let once = ConfigDocument(base: r.base, managed: r.setupText).render()
        let doc = try ConfigDocument.parse(once)
        #expect(doc.managed == r.setupText)
        #expect(!doc.base.contains(">>> aerospace-companion"))
        #expect(doc.render() == once)
        // extracting from the generated base again moves nothing
        let again = ConfigDocument.extractSetupTables(from: doc.base)
        #expect(again.setupText.isEmpty)
        #expect(again.base == doc.base)
    }

    @Test func parseWithoutBlock() throws {
        let doc = try ConfigDocument.parse("a = 1\n")
        #expect(doc.managed == nil)
        #expect(doc.base == "a = 1\n")
    }

    @Test func crlfPreserved() throws {
        let text = "a = 1\r\n[gaps]\r\ninner.horizontal = 8\r\n[key-mapping]\r\npreset = 'qwerty'\r\n"
        let r = ConfigDocument.extractSetupTables(from: text)
        #expect(r.base == "a = 1\r\n[key-mapping]\r\npreset = 'qwerty'\r\n")
        #expect(r.setupText == "[gaps]\r\ninner.horizontal = 8\r\n")
        let out = ConfigDocument(base: r.base, managed: r.setupText).render()
        #expect(out.components(separatedBy: "\n").count == out.components(separatedBy: "\r\n").count)
        #expect(try ConfigDocument.parse(out).managed == r.setupText)
    }

    @Test func noTrailingNewline() {
        let r = ConfigDocument.extractSetupTables(from: "a = 1\n[gaps]\ninner.horizontal = 8")
        #expect(r.base == "a = 1\n")
        #expect(r.setupText == "[gaps]\ninner.horizontal = 8\n")
        #expect(ConfigDocument(base: "a = 1", managed: nil).render() == "a = 1\n")
    }

    @Test func headerWithComment() {
        let r = ConfigDocument.extractSetupTables(from: "[gaps] # mine\ninner.horizontal = 8\n[key-mapping]\npreset = 'x'\n")
        #expect(r.setupText == "[gaps] # mine\ninner.horizontal = 8\n")
        #expect(r.base == "[key-mapping]\npreset = 'x'\n")
    }

    @Test func tableArrayAfterGaps() {
        let r = ConfigDocument.extractSetupTables(from: "[gaps]\ninner.horizontal = 8\n[[on-window-detected]]\nrun = 'x'\n")
        #expect(r.base == "[[on-window-detected]]\nrun = 'x'\n")
        #expect(r.setupText == "[gaps]\ninner.horizontal = 8\n")
    }

    @Test func dottedGapsLeftInBase() {
        let text = "gaps.inner.horizontal = 8\n[mode.main.binding]\nalt-h = 'focus left'\n"
        let r = ConfigDocument.extractSetupTables(from: text)
        #expect(r.notes == ["gaps written as dotted keys; left in base"])
        #expect(r.setupText.isEmpty)
        #expect(r.base == text)
    }

    @Test func dottedGapsInsideOtherTableNotFlagged() {
        let r = ConfigDocument.extractSetupTables(from: "[mode.main.binding]\ngaps.x = 1\n")
        #expect(r.notes.isEmpty)
    }

    @Test func textAfterEndMarkerIsKept() throws {
        let text = "a = 1\n\n# >>> aerospace-companion: managed, do not edit\n[gaps]\nx = 1\n# <<< aerospace-companion\nb = 2\n"
        let doc = try ConfigDocument.parse(text)
        #expect(doc.managed == "[gaps]\nx = 1\n")
        #expect(doc.base.contains("a = 1") && doc.base.contains("b = 2"))
    }

    @Test func oddMarkersAreAnError() {
        let s = ConfigDocument.startMarker, e = ConfigDocument.endMarker
        let cases = [
            "a = 1\n\(s)\nmine = 1\n",                        // lone start
            "a = 1\n\(e)\n",                                   // lone end
            "\(e)\nx = 1\n\(s)\n",                           // end before start
            "\(s)\nx = 1\n\(e)\n\(s)\ny = 2\n\(e)\n",   // two blocks
            "\(s)\nx = 1\n\(s)\ny = 2\n\(e)\n",           // two starts, one end
        ]
        for text in cases {
            #expect(throws: ConfigDocument.ParseError.self) { try ConfigDocument.parse(text) }
        }
    }

    @Test func mergeAddsMissingTablesAndKeys() throws {
        let merged = try ConfigDocument.merge(
            moved: "[gaps]\ninner.vertical = 5\n\n[workspace-to-monitor-force-assignment]\n9 = 'main'\n",
            into: "[gaps]\ninner.horizontal = 2\n").get()
        #expect(merged == "[gaps]\ninner.horizontal = 2\ninner.vertical = 5\n\n[workspace-to-monitor-force-assignment]\n9 = 'main'\n")
    }

    @Test func mergeNeverGuessesBetweenTwoValues() {
        let r = ConfigDocument.merge(moved: "[gaps]\ninner.horizontal = 9\n", into: "[gaps]\ninner.horizontal = 2\n")
        #expect(r == .failure(ConfigDocument.MergeConflict(keys: ["[gaps] inner.horizontal"])))
    }

    @Test func mergeTreatsSameValueKeysAsDuplicatesAndAddsTheNewOnes() throws {
        // After an Undo past adoption: the config holds the setup's own tables plus a new desktop.
        let merged = try ConfigDocument.merge(
            moved: "[workspace-to-monitor-force-assignment]\n1 = ['built-in', 'main']\n2 = 'main'\n7 = ['ARZOPA', 'main']\n\n[gaps]\ninner.horizontal = 8\n",
            into: "[workspace-to-monitor-force-assignment]\n1 = ['built-in','main']\n2 = 'main'\n\n[gaps]\ninner.horizontal =   8\n").get()
        #expect(merged == "[workspace-to-monitor-force-assignment]\n1 = ['built-in','main']\n2 = 'main'\n7 = ['ARZOPA', 'main']\n\n[gaps]\ninner.horizontal =   8\n")
    }

    @Test func replacingBasePreservesManagedBlockByteForByte() throws {
        let s = ConfigDocument.startMarker, e = ConfigDocument.endMarker
        let file = "# top\r\nalt-1 = 'workspace 1'\r\n\r\n\(s)\r\n[gaps]\r\ninner.horizontal = 8  # mine\r\n\(e)\r\n"
        let doc = try ConfigDocument.parse(file)
        #expect(doc.replacingBase(doc.base) == file)
        let editedBase = doc.base.replacing("alt-1", with: "alt-9")
        let out = doc.replacingBase(editedBase)
        let expected = "# top\r\nalt-9 = 'workspace 1'\r\n\r\n\(s)\r\n[gaps]\r\ninner.horizontal = 8  # mine\r\n\(e)\r\n"
        #expect(Array(out.utf8) == Array(expected.utf8))
    }

    @Test func replacingBaseWithoutManagedBlockReturnsNewBaseVerbatim() throws {
        let file = "# keep me\nalt-1 = 'workspace 1'\n"
        let doc = try ConfigDocument.parse(file)
        let edited = "# keep me\nalt-9 = 'workspace 1'\n"
        #expect(doc.replacingBase(edited) == edited)
    }
}
