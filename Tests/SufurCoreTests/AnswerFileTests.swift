import Foundation
import Testing
@testable import SufurCore

@Test(arguments: [(false, false, []), (true, false, ["windowsPE"]),
                  (false, true, ["specialize", "oobeSystem"]),
                  (true, true, ["windowsPE", "specialize", "oobeSystem"])] as [(Bool, Bool, [String])])
func answerFileHoldsOnlyWhatWasChosen(bypass: Bool, skipAccount: Bool, expected: [String]) throws {
    var options = WriteOptions()
    options.bypassRequirements = bypass
    options.skipMicrosoftAccount = skipAccount
    guard let text = WindowsWriter.answerFile(options: options, architecture: "arm64") else {
        #expect(expected.isEmpty)
        return
    }
    let document = try XMLDocument(xmlString: text)
    let passes = try #require(document.rootElement()).elements(forName: "settings")
        .compactMap { $0.attribute(forName: "pass")?.stringValue }
    #expect(passes == expected)
    #expect(try !document.nodes(forXPath: "//*[@processorArchitecture='arm64']").isEmpty)
    // Accounts are always left to the user.
    #expect(!text.contains("LocalAccount"))
}
