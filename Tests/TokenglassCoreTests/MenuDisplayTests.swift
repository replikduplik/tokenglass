import Foundation
import Testing
@testable import TokenglassCore

struct MenuDisplayTests {
    private func withDefaults(_ body: (UserDefaults) -> Void) {
        let name = "tokenglass-test-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        body(d)
        d.removePersistentDomain(forName: name)
    }

    @Test func startsWithBoth() {
        withDefaults { #expect(MenuDisplay.load(from: $0) == .both) }
    }

    @Test(arguments: MenuDisplay.allCases) func choiceIsKept(display: MenuDisplay) {
        withDefaults {
            display.save(to: $0)
            #expect(MenuDisplay.load(from: $0) == display)
        }
    }

    @Test func unknownValueFallsBackToBoth() {
        withDefaults {
            $0.set("sparkles", forKey: MenuDisplay.key)
            #expect(MenuDisplay.load(from: $0) == .both)
        }
    }

    @Test func text() {
        #expect(MenuDisplay.both.text(tokens: 16_400_000, cost: 8.3) == "16.4M · $8.30")
        #expect(MenuDisplay.tokens.text(tokens: 16_400_000, cost: 8.3) == "16.4M")
        #expect(MenuDisplay.cost.text(tokens: 16_400_000, cost: 8.3) == "$8.30")
    }

    @Test func unpricedUsageMarksTheCost() {
        #expect(MenuDisplay.both.text(tokens: 16_400_000, cost: 8.3, partial: true) == "16.4M · $8.30+")
        #expect(MenuDisplay.tokens.text(tokens: 16_400_000, cost: 8.3, partial: true) == "16.4M")
        #expect(MenuDisplay.cost.text(tokens: 16_400_000, cost: 0, partial: true) == "$0.00+")
    }
}
