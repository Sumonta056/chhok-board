import ChhokBoardKit
import Foundation
import Testing

private let start = "<!-- chhok-board:start -->"
private let end = "<!-- chhok-board:end -->"

private let ownTexts = [
    "",
    "\n",
    "One line",
    "One line\n",
    "One line\n\n\n",
    "\n\n# My rules\n\nKeep this.\n",
    "# My rules\r\n\r\nKeep this.\r\n",
    "# My rules\r\n\r\nKeep this.",
    "  Spaces at the end  ",
    "Cafe\u{301} and বাংলা\n",
    "<!-- My own comment -->\n",
]

private let brokenTexts = [
    "Before\n\(start)\nMiddle\n",
    "Before\n\(end)\nMiddle\n",
    "Before\n\(end)\nMiddle\n\(start)\nLast\n",
    "\(start)",
    "\(end)",
]

private let inlineMarkers = [
    "Write `\(start)` first and `\(end)` last.\n",
    "The note begins with \(start)\nMiddle\nThe note ends with \(end)\n",
    "\(start) opens the note.\nMiddle\n\(end) closes the note.\n",
    "\(start)\nMiddle\nThe note ends with \(end)\n",
    "The note begins with \(start)\nMiddle\n\(end)\n",
    "\(start)\(end)",
]

private let indentedMarkers = [
    "    \(start)\n    Middle\n    \(end)\n",
    "\t\(start)\n\tMiddle\n\t\(end)\n",
    " \(start)\nMiddle\n\(end)\n",
    "\(start)\nMiddle\n \(end)\n",
    "- Example:\r\n\r\n  \(start)\r\n  Middle\r\n  \(end)\r\n",
]

private func count(_ part: String, in text: String) -> Int {
    text.components(separatedBy: part).count - 1
}

private func lines(_ text: String) -> [String] {
    text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
}

private func filledLines(_ text: String) -> [String] {
    lines(text).filter { !$0.isEmpty }
}

private func hasSameBytes(_ first: String, _ second: String) -> Bool {
    Array(first.utf8) == Array(second.utf8)
}

private func startsWithBytes(_ text: String, _ start: String) -> Bool {
    text.utf8.starts(with: start.utf8)
}

@Suite struct AgentTextTests {
    @Suite struct NoteBlockTests {
        @Test("T14-03 A new note comes after the text of the person", arguments: ownTexts)
        func aNewNoteComesAfterTheText(own: String) {
            let text = NoteBlock.adding("My note", to: own)

            #expect(startsWithBytes(text, own))
            #expect(!NoteBlock.isPresent(in: own))
            #expect(NoteBlock.isPresent(in: text))
            #expect(count("My note", in: text) == 1)
        }

        @Test("T14-03 The markers and the note have their own lines", arguments: ownTexts)
        func theMarkersHaveTheirOwnLines(own: String) throws {
            let lines = lines(NoteBlock.adding("First line\nSecond line", to: own))

            let first = try #require(lines.firstIndex(of: start))
            let last = try #require(lines.firstIndex(of: end))
            try #require(first < last)
            #expect(lines[first...last].filter { !$0.isEmpty } == [start, "First line", "Second line", end])
        }

        @Test("T14-04 A second note replaces the first note", arguments: ownTexts)
        func aSecondNoteReplacesTheFirst(own: String) {
            let first = NoteBlock.adding("One old note", to: own)
            let second = NoteBlock.adding("Two new note", to: first)

            #expect(!second.contains("One old note"))
            #expect(count("Two new note", in: second) == 1)
            #expect(count(start, in: second) == 1 && count(end, in: second) == 1)
            #expect(hasSameBytes(second, NoteBlock.adding("Two new note", to: own)))
        }

        @Test("T14-04 The same note again changes nothing", arguments: ownTexts)
        func theSameNoteAgainChangesNothing(own: String) {
            let first = NoteBlock.adding("One\n\nTwo\n", to: own)

            #expect(hasSameBytes(NoteBlock.adding("One\n\nTwo\n", to: first), first))
        }

        @Test("T14-05 Text after the note stays")
        func textAfterTheNoteStays() {
            let own = "# My rules\n\nKeep this.\n"
            let first = NoteBlock.adding("One", to: own)
            let second = NoteBlock.adding("Two", to: first + "After\n")

            #expect(second.hasPrefix(own) && second.hasSuffix("After\n"))
            #expect(!second.contains("One") && second.contains("Two"))
            #expect(hasSameBytes(second, NoteBlock.adding("Two", to: own) + "After\n"))
            #expect(hasSameBytes(NoteBlock.removing(from: second), own + "After\n"))
        }

        @Test("T14-06 Removal gives the original text", arguments: ownTexts)
        func removalGivesTheOriginalText(own: String) {
            let first = NoteBlock.adding("One", to: own)
            let second = NoteBlock.adding("Two\nThree\n", to: first)

            #expect(hasSameBytes(NoteBlock.removing(from: first), own))
            #expect(hasSameBytes(NoteBlock.removing(from: second), own))
            #expect(!NoteBlock.isPresent(in: NoteBlock.removing(from: second)))
        }

        @Test("T14-06 Removal without a note changes nothing", arguments: ownTexts)
        func removalWithoutANoteChangesNothing(own: String) {
            #expect(hasSameBytes(NoteBlock.removing(from: own), own))
        }

        @Test("T14-07 Broken markers are no note, and removal changes nothing", arguments: brokenTexts)
        func brokenMarkersAreNoNote(own: String) {
            #expect(!NoteBlock.isPresent(in: own))
            #expect(hasSameBytes(NoteBlock.removing(from: own), own))
        }

        @Test("T14-07 A note after broken markers keeps the text of the person", arguments: brokenTexts)
        func aNoteAfterBrokenMarkersKeepsTheText(own: String) {
            let first = NoteBlock.adding("One old note", to: own)
            let second = NoteBlock.adding("Two new note", to: first)

            #expect(startsWithBytes(first, own))
            #expect(NoteBlock.isPresent(in: first))
            #expect(startsWithBytes(second, own))
            #expect(!second.contains("One old note") && count("Two new note", in: second) == 1)
            #expect(hasSameBytes(NoteBlock.removing(from: second), own))
        }

        @Test("T14-21 Removal keeps the text before and after the note on separate lines", arguments: [
            "One line", "First\nLast", "# My rules\r\n\r\nKeep this.", "  Spaces at the end  ", "One line\n", "",
        ])
        func removalKeepsSeparateLines(own: String) {
            let first = NoteBlock.adding("One", to: own) + "After\nEnd"
            let second = NoteBlock.adding("Two", to: first)

            for text in [first, second] {
                let rest = NoteBlock.removing(from: text)
                #expect(startsWithBytes(rest, own))
                #expect(filledLines(rest) == filledLines(own) + ["After", "End"])
                #expect(rest.hasSuffix("After\nEnd"))
            }
        }

        @Test("T14-22 A marker inside a sentence is not a marker", arguments: inlineMarkers)
        func aMarkerInsideASentenceIsNoMarker(own: String) {
            #expect(!NoteBlock.isPresent(in: own))
            #expect(hasSameBytes(NoteBlock.removing(from: own), own))

            let first = NoteBlock.adding("One old note", to: own)
            let second = NoteBlock.adding("Two new note", to: first)

            #expect(startsWithBytes(first, own) && startsWithBytes(second, own))
            #expect(NoteBlock.isPresent(in: second))
            #expect(!second.contains("One old note") && count("Two new note", in: second) == 1)
            #expect(hasSameBytes(NoteBlock.removing(from: second), own))
        }

        @Test("T14-22 A marker inside a sentence after the note stays", arguments: inlineMarkers)
        func aMarkerInsideASentenceAfterTheNoteStays(after: String) {
            let first = NoteBlock.adding("One old note", to: "Before\n") + after
            let second = NoteBlock.adding("Two new note", to: first)

            #expect(!second.contains("One old note") && count("Two new note", in: second) == 1)
            #expect(second.hasSuffix(after))
            #expect(hasSameBytes(NoteBlock.removing(from: second), "Before\n" + after))
        }

        @Test("T14-23 Two complete notes become one note or none", arguments: [
            ["Before", "Between", "After"], ["Before", "", "After"], ["", "Between", ""], ["", "", ""],
        ])
        func twoCompleteNotesBecomeOneOrNone(parts: [String]) {
            let own = parts.map { $0.isEmpty ? "" : $0 + "\n" }
            let text = own[0] + "\(start)\nOld one\n\(end)\n" + own[1] + "\(start)\nOld two\n\(end)\n" + own[2]
            let added = NoteBlock.adding("New note", to: text)
            let removed = NoteBlock.removing(from: text)

            #expect(NoteBlock.isPresent(in: text) && NoteBlock.isPresent(in: added))
            #expect(count(start, in: added) == 1 && count(end, in: added) == 1)
            #expect(count("New note", in: added) == 1 && !added.contains("Old"))
            #expect(filledLines(added).filter(parts.contains) == parts.filter { !$0.isEmpty })
            #expect(!NoteBlock.isPresent(in: removed))
            #expect(filledLines(removed) == parts.filter { !$0.isEmpty })
        }

        @Test("T14-24 Blanks and CRLF after a marker do not hide the note", arguments: [
            "\r\n", "  \n", "\t\n", " \t\r\n",
        ], ["", "After\n"])
        func blanksAfterAMarkerDoNotHideTheNote(lineEnd: String, after: String) {
            let text = "Before\n\(start)\(lineEnd)Old\(lineEnd)\(end)\(lineEnd)\(after)"
            let added = NoteBlock.adding("New note", to: text)
            let rest = ["Before"] + filledLines(after)

            #expect(NoteBlock.isPresent(in: text))
            #expect(count(start, in: added) == 1 && count(end, in: added) == 1)
            #expect(!added.contains("Old") && count("New note", in: added) == 1)
            #expect(filledLines(NoteBlock.removing(from: text)) == rest)
            #expect(filledLines(NoteBlock.removing(from: added)) == rest)
        }

        @Test("T14-24 The last marker can end with blanks and no line break", arguments: ["", "  ", "\t"])
        func theLastMarkerCanEndTheFile(blanks: String) {
            let text = "Before\n\(start)\nOld\n\(end)\(blanks)"

            #expect(NoteBlock.isPresent(in: text))
            #expect(filledLines(NoteBlock.removing(from: text)) == ["Before"])
        }

        @Test("T14-24 A file that an editor changed to CRLF gives its text back", arguments: [
            "", "One line", "One line\n", "# My rules\n\nKeep this.\n",
        ])
        func aFileWithNewLineEndsGivesItsTextBack(own: String) {
            func withCRLF(_ text: String) -> String { text.replacingOccurrences(of: "\n", with: "\r\n") }
            let text = withCRLF(NoteBlock.adding("One", to: own))

            #expect(NoteBlock.isPresent(in: text))
            #expect(hasSameBytes(NoteBlock.removing(from: text), withCRLF(own)))
        }

        @Test("T14-26 A marker with blanks before it is not a marker", arguments: indentedMarkers)
        func aMarkerWithBlanksBeforeItIsNoMarker(own: String) {
            #expect(!NoteBlock.isPresent(in: own))
            #expect(hasSameBytes(NoteBlock.removing(from: own), own))

            for (before, after) in [(own, ""), ("Before\n", own)] {
                let first = NoteBlock.adding("One old note", to: before) + after
                let second = NoteBlock.adding("Two new note", to: first)

                #expect(startsWithBytes(second, before) && second.hasSuffix(after))
                #expect(!second.contains("One old note") && count("Two new note", in: second) == 1)
                #expect(hasSameBytes(NoteBlock.removing(from: second), before + after))
            }
        }

        @Test("T14-27 Removal takes the inner note and the markers around it away", arguments: ["", "\(start)\nOld two\n\(end)\n"])
        func removalTakesTheMarkersAroundTheNote(next: String) {
            let text = "Before\n\(start)\nM\n\(start)\nOld one\n\(end)\nL\n\(end)\n\(next)After\n"
            let rest = NoteBlock.removing(from: text)

            #expect(NoteBlock.isPresent(in: text))
            #expect(filledLines(rest) == ["Before", "M", "L", "After"])
            #expect(!NoteBlock.isPresent(in: rest))
            #expect(hasSameBytes(NoteBlock.removing(from: rest), rest))
        }

        @Test("T14-27 All markers around the inner note go away, and all text of the person stays")
        func allMarkersAroundTheNoteGoAway() {
            let text = "\(start)\nA\n\(start)\nB\n\(start)\nOld\n\(end)\nC\n\(end)\nD\n\(end)\n"
            let rest = NoteBlock.removing(from: text)

            #expect(filledLines(rest) == ["A", "B", "C", "D"])
            #expect(hasSameBytes(NoteBlock.removing(from: rest), rest))
        }

        @Test("T14-07 T14-27 One marker without a partner stays when the note goes away", arguments: [
            ("\(start)\nM\n", "L\n"), ("M\n", "L\n\(end)\n"), ("\(end)\nM\n", "L\n\(start)\n"),
        ])
        func aMarkerWithoutAPartnerStays(before: String, after: String) {
            let rest = NoteBlock.removing(from: "\(before)\(start)\nOld\n\(end)\n\(after)")

            #expect(filledLines(rest) == filledLines(before + after))
            #expect(!NoteBlock.isPresent(in: rest))
            #expect(hasSameBytes(NoteBlock.removing(from: rest), rest))
        }

        @Test("T14-27 A new note in nested markers keeps the text of the person", arguments: ["", "\(start)\nOld two\n\(end)\n"])
        func aNewNoteInNestedMarkersKeepsTheText(next: String) {
            let text = "Before\n\(start)\nM\n\(start)\nOld one\n\(end)\nL\n\(end)\n\(next)After\n"
            let first = NoteBlock.adding("New note", to: text)
            let second = NoteBlock.adding("Last note", to: first)

            for (text, note) in [(first, "New note"), (second, "Last note")] {
                #expect(NoteBlock.isPresent(in: text))
                #expect(count(note, in: text) == 1)
                #expect(filledLines(text).filter { ![note, start, end].contains($0) } == ["Before", "M", "L", "After"])
                #expect(filledLines(NoteBlock.removing(from: text)) == ["Before", "M", "L", "After"])
            }
        }
    }

    @Suite struct AgentGuideTests {
        private let project = BoardProject(id: "chhok-board", name: "Chhok Board")

        private var rules: String {
            AgentGuide.text
                .replacingOccurrences(of: AgentGuide.exampleTask, with: " ")
                .replacingOccurrences(of: AgentGuide.exampleProject, with: " ")
        }

        private var sentences: [String] {
            rules.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ").components(separatedBy: ". ")
        }

        private func place(of words: String..., forbids: Bool = false) -> Int? {
            sentences.firstIndex { sentence in
                words.allSatisfy(sentence.contains)
                    && (!forbids || ["never", "do not", "don't", "must not"].contains(where: sentence.contains))
            }
        }

        @Test("T14-01 The examples in the guide are valid")
        func theExamplesInTheGuideAreValid() throws {
            let project = try ProjectFile.decode(AgentGuide.exampleProject, id: "chhok-board")
            let task = try TaskFile.decode(AgentGuide.exampleTask, id: "k7m2", defaultStatus: "To Do")

            #expect(task.tags == ["Files"])
            #expect(!task.title.isEmpty)
            #expect(project.statuses.count == 3)
            #expect(project.repository != nil)
            #expect(project.status(named: task.status)?.closed == false)
            #expect(AgentGuide.text.contains(AgentGuide.exampleTask))
            #expect(AgentGuide.text.contains(AgentGuide.exampleProject))
        }

        @Test("T14-01 The app loads the examples from files without a problem")
        func theAppLoadsTheExamples() async throws {
            let board = TemporaryBoard()
            board.write("chhok-board/project.md", AgentGuide.exampleProject)
            board.write("chhok-board/k7m2.md", AgentGuide.exampleTask)

            let snapshot = try await BoardDisk(root: board.root).load()

            #expect(snapshot.problems.isEmpty)
            #expect(snapshot.projects.map(\.id) == ["chhok-board"])
            #expect(Array(snapshot.tasks.keys) == [TaskKey(project: "chhok-board", id: "k7m2")])
        }

        @Test("T14-02 The guide forbids to delete a Task or an Attachment")
        func theGuideForbidsToDelete() {
            #expect(place(of: "delete", "task", forbids: true) != nil)
            #expect(place(of: "delete", "attachment", forbids: true) != nil)
        }

        @Test("T14-02 The guide forbids to move a Task to a closed Status")
        func theGuideForbidsToClose() {
            #expect(place(of: "status", "closed", forbids: true) != nil)
            #expect(place(of: "person", "close") != nil)
            #expect(place(of: "result", "description") != nil)
        }

        @Test("T14-02 The guide explains the ID and the new file of a Task")
        func theGuideExplainsTheID() {
            #expect(rules.contains("<id>.md"))
            #expect(place(of: "letter, digit, letter, digit") != nil)
            #expect(place(of: "only", "`title`", "required") != nil)
        }

        @Test("T14-02 The guide keeps unknown keys and asks for a new read before a change")
        func theGuideKeepsUnknownKeys() {
            #expect(place(of: "keep", "unknown", "key") != nil)
            #expect(place(of: "read", "again", "before") != nil)
        }

        @Test("T14-02 The guide explains the search for the Project, the start of a Task and git")
        func theGuideExplainsTheOtherRules() {
            #expect(place(of: "`repository`", "project.md") != nil)
            #expect(place(of: "`status`", "`in progress`") != nil)
            #expect(place(of: "git", forbids: true) != nil)
        }

        @Test("T14-02 The rules have the order of the ticket")
        func theRulesHaveTheOrderOfTheTicket() throws {
            let places = [
                try #require(place(of: "project", "folder", "task", "file")),
                try #require(place(of: "`repository`", "project.md")),
                try #require(place(of: "letter, digit, letter, digit")),
                try #require(place(of: "`status`", "`in progress`")),
                try #require(place(of: "status", "closed", forbids: true)),
                try #require(place(of: "delete", "task", forbids: true)),
                try #require(place(of: "unknown", "key")),
                try #require(place(of: "git", forbids: true)),
            ]

            #expect(places == places.sorted())
        }

        @Test("T14-02 The guide names each key and each allowed value")
        func theGuideNamesEachKeyAndValue() {
            let keys = [
                "id", "title", "status", "priority", "tags", "due", "remind", "order", "checklist",
                "name", "icon", "repository", "statuses",
            ]
            let icons = [
                "board", "pot", "server", "code", "book", "globe", "phone", "cart", "leaf", "home", "flask", "music",
            ]
            let words = Set(rules.split { !$0.isLetter }.map(String.init))

            for word in keys + icons + Priority.allCases.map(\.rawValue) + StatusColor.allCases.map(\.rawValue) {
                #expect(words.contains(word), "The guide does not explain \(word)")
            }
        }

        @Test("T14-20 The global note names the folder of the board and its guide", arguments: ["/tmp/board", "/tmp/My Board"])
        func theGlobalNoteNamesTheGuide(root: String) {
            let note = AgentGuide.globalNote(root: root)

            #expect(note.contains("My task board is in \(root)."))
            #expect(note.contains("\(root)/AGENTS.md"))
            #expect(note.contains("repository"))
        }

        @Test("T14-20 The repository note names the folder of its Project", arguments: ["/tmp/board", "/tmp/My Board"])
        func theRepositoryNoteNamesTheProject(root: String) {
            let note = AgentGuide.repositoryNote(root: root, project: project)

            #expect(note.contains("\(root)/chhok-board"))
            #expect(note.contains("\(root)/AGENTS.md"))
        }

        @Test("T14-28 A note shows the home folder as ~", arguments: ["/ChhokBoard", "/ChhokBoard/", "/My Boards/Work"])
        func aNoteShowsTheHomeFolderAsATilde(path: String) {
            let root = NSHomeDirectory() + path
            let shown = "~" + (path.hasSuffix("/") ? String(path.dropLast()) : path)
            let global = AgentGuide.globalNote(root: root)
            let direct = AgentGuide.repositoryNote(root: root, project: project)

            #expect(global.contains("My task board is in \(shown)."))
            #expect(global.contains("\(shown)/AGENTS.md"))
            #expect(direct.contains("\(shown)/chhok-board"))
            #expect(direct.contains("\(shown)/AGENTS.md"))
            #expect(!global.contains(NSHomeDirectory()) && !direct.contains(NSHomeDirectory()))
        }

        @Test("T14-28 A folder with a name that starts like the home folder stays as it is")
        func aFolderNextToTheHomeFolderStays() {
            let root = NSHomeDirectory() + "-other/board"

            #expect(AgentGuide.globalNote(root: root).contains("\(root)/AGENTS.md"))
            #expect(AgentGuide.repositoryNote(root: root, project: project).contains("\(root)/chhok-board"))
        }

        @Test("T14-06 The real notes go in and out without a change")
        func theRealNotesGoInAndOut() {
            let own = "# My rules\n"
            let global = AgentGuide.globalNote(root: "/tmp/board")
            let direct = AgentGuide.repositoryNote(root: "/tmp/board", project: project)
            let text = NoteBlock.adding(direct, to: NoteBlock.adding(global, to: own))

            #expect(text.contains(direct) && !text.contains(global))
            #expect(NoteBlock.removing(from: text) == own)
        }
    }
}
