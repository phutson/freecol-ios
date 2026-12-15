import Foundation
import FreeColCore
import FreeColTestSupport
import Testing

/// The languages offered, and the choice for a device's languages.
struct LanguagesTests {

    static let strings = ReferenceDumps.repositoryRoot.appendingPathComponent("data/strings")

    /// As Java's getLanguageIdList: every message file but qqq, with
    /// English for the base file.
    @Test func ids() {
        let ids = Languages.ids(directory: Self.strings)
        #expect(ids.count == 60)
        #expect(ids.contains("en") && ids.contains("pt_BR") && ids.contains("zh-hant") && ids.contains("be-tarask"))
        #expect(!ids.contains("qqq") && !ids.contains(""))
        #expect(Languages.id(fileName: "plurals.xml") == nil)
    }

    @Test func best() {
        let ids = Languages.ids(directory: Self.strings)
        func best(_ p: String...) -> String { Languages.best(preferred: p, available: ids) }
        #expect(best("de-DE") == "de")
        #expect(best("de-AT") == "de")
        #expect(best("it-US") == "it_IT")
        #expect(best("pt-BR") == "pt_BR")
        #expect(best("pt-PT") == "pt_PT")
        #expect(best("pt") == "pt_BR")
        #expect(best("nl-BE") == "nl_BE")
        #expect(best("nl-NL") == "nl")
        #expect(best("en-GB") == "en_GB")
        #expect(best("en-US") == "en")
        #expect(best("zh-Hans-CN") == "zh_CN")
        #expect(best("zh-Hant-TW") == "zh-hant")
        #expect(best("zh-TW") == "zh-hant")
        #expect(best("sr-Latn-RS") == "sr-ec")
        #expect(best("be-BY") == "be-tarask")
        #expect(best("nb-NO") == "nb_NO")
        #expect(best("es-MX") == "es_ES")
        #expect(best("sw-KE", "fr-CA") == "fr")
        #expect(best("sw-KE") == "en")
        #expect(best() == "en")
    }

    /// Each language's name, in itself.
    @Test func names() {
        #expect(Languages.name("de") == "Deutsch")
        #expect(Languages.name("fr") == "Français")
        #expect(Languages.name("pt_BR").hasPrefix("Português"))
        #expect(Languages.name("nds") == "Plattdüütsch")
        for id in Languages.ids(directory: Self.strings) { #expect(!Languages.name(id).isEmpty) }
    }

    /// The messages load for every language, in that language.
    @Test func loads() throws {
        let numberRules = try NumberRules(data: Data(contentsOf: Self.strings.appendingPathComponent("plurals.xml")))
        let de = MessageBundle.load(directory: Self.strings, languageId: "de", numberRules: numberRules)
        #expect(de.value("cancel") == "Abbrechen")
        let it = MessageBundle.load(directory: Self.strings, languageId: "it_IT", numberRules: numberRules)
        #expect(it.value("cancel") != "Cancel")
    }
}
