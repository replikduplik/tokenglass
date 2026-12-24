import Foundation
import Testing
@testable import TokenglassCore

struct ThemeTests {
    @Test func choiceIsKeptAndDefaultsToStandard() throws {
        try withDefaults("theme") {
            #expect(AppTheme.load(from: $0) == .standard)
            for theme in [AppTheme.neonCoast, .standard] {
                theme.save(to: $0)
                #expect(AppTheme.load(from: $0) == theme)
            }
            $0.set("midnight", forKey: AppTheme.key)
            #expect(AppTheme.load(from: $0) == .standard)
        }
    }

    /// Saklanan değerler sürümler arasında sabit.
    @Test func storedValuesAreStable() {
        #expect(AppTheme.allCases.map(\.rawValue) == ["default", "neonCoast"])
    }
}
