import Foundation
import Testing
@testable import TokenglassCore

struct ThemeTests {
    private func withDefaults(_ body: (UserDefaults) -> Void) {
        let name = "tokenglass-test-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        body(d)
        d.removePersistentDomain(forName: name)
    }

    @Test func startsWithDefault() {
        withDefaults { #expect(AppTheme.load(from: $0) == .standard) }
    }

    @Test(arguments: AppTheme.allCases) func choiceIsKept(theme: AppTheme) {
        withDefaults {
            theme.save(to: $0)
            #expect(AppTheme.load(from: $0) == theme)
        }
    }

    @Test func canGoBackToDefault() {
        withDefaults {
            AppTheme.neonCoast.save(to: $0)
            AppTheme.standard.save(to: $0)
            #expect(AppTheme.load(from: $0) == .standard)
        }
    }

    @Test func unknownValueFallsBack() {
        withDefaults {
            $0.set("midnight", forKey: AppTheme.key)
            #expect(AppTheme.load(from: $0) == .standard)
        }
    }

    /// Saklanan değerler ve menüdeki adlar sürümler arasında sabit.
    @Test func storedValuesAreStable() {
        #expect(AppTheme.allCases.map(\.rawValue) == ["default", "neonCoast"])
        #expect(AppTheme.allCases.map(\.title) == ["Default", "Neon Coast"])
    }
}
