import ChhokBoardKit
import Testing

@Suite struct TagHashTests {
    @Test("A Tag name always gives the same fixed index")
    func givesFixedValues() {
        #expect(TagHash.index(of: "Files", count: 4) == 1)
        #expect(TagHash.index(of: "Agents", count: 4) == 2)
        #expect(TagHash.index(of: "Files", count: 1000) == 321)
        #expect(TagHash.index(of: "Agents", count: 1000) == 578)
    }

    @Test("The index is always inside the count", arguments: ["", "Bug", "Long distance", "ছক", "🙂"])
    func staysInsideTheCount(_ tag: String) {
        for count in 1...50 {
            #expect((0..<count).contains(TagHash.index(of: tag, count: count)))
        }
    }
}
