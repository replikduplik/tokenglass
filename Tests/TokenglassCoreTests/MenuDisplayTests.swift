import Foundation
import Testing
@testable import TokenglassCore

struct MenuDisplayTests {
    @Test func choiceIsKeptAndDefaultsToBoth() throws {
        try withDefaults {
            #expect(MenuDisplay.load(from: $0) == .both)
            for display in MenuDisplay.allCases + [.both] {
                display.save(to: $0)
                #expect(MenuDisplay.load(from: $0) == display)
            }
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
