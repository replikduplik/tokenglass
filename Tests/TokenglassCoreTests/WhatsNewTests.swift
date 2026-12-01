import Foundation
import Testing
@testable import TokenglassCore

@Suite struct WhatsNewTests {
    func card(_ v: String, seen: String?, hadStore: Bool = true) -> WhatsNew? {
        WhatsNew(version: v, seen: seen, hadStore: hadStore)
    }

    /// Metin sırasıyla "0.10" < "0.5" olurdu.
    @Test func surumlerSayiylaKiyaslanir() {
        #expect(card("0.10", seen: "0.5") != nil && card("0.5", seen: "0.4.1") != nil)
        #expect(card("0.5", seen: "0.10") == nil)
        #expect(card("0.5", seen: "0.5") == nil)
    }

    @Test func yeniKuranGormezEskiKullaniciGorur() {
        #expect(card("0.5", seen: nil, hadStore: false) == nil)
        #expect(card("0.5", seen: nil, hadStore: true) != nil)
        #expect(WhatsNew.seenAtLaunch(nil, version: "0.5", hadStore: false) == "0.5")
        #expect(WhatsNew.seenAtLaunch(nil, version: "0.5", hadStore: true) == nil)
        #expect(WhatsNew.seenAtLaunch("0.4", version: "0.5", hadStore: true) == "0.4")
    }

    @Test func notlarSurumunSayfasinda() {
        #expect(card("0.5", seen: "0.4")?.url.absoluteString == "https://github.com/replikduplik/tokenglass/releases/tag/v0.5")
    }
}
