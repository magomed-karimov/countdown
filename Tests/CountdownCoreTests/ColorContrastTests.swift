import Testing
@testable import CountdownCore

@Suite("ColorContrast")
struct ColorContrastTests {
    @Test func contrastRatioMatchesWCAGReferenceValues() {
        #expect(abs(ColorContrast.ratio("#FFFFFF", "#000000") - 21) < 0.01)
        #expect(abs(ColorContrast.ratio("#FFFFFF", "#FFFFFF") - 1) < 0.01)
        // #767676 is the classic "just passes 4.5:1 on white" grey.
        #expect(ColorContrast.ratio("#767676", "#FFFFFF") >= 4.5)
    }

    @Test func cardBaseAlwaysPassesWithWhiteText() {
        for hex in ["#0A84FF", "#5E5CE6", "#BF5AF2", "#FF375F", "#FF453A", "#FF9F0A", "#D9A400", "#30B94D", "#30B0C7", "#8E8E93", "#FFFFFF", "#FFFF00"] {
            let base = ColorContrast.cardBase(for: hex)
            #expect(ColorContrast.ratio(base, "#FFFFFF") >= 4.5, "\(hex) -> \(base)")
        }
    }

    @Test func alreadyDarkColorsAreUnchanged() {
        #expect(ColorContrast.cardBase(for: "#1C3D7A") == "#1C3D7A")
    }

    @Test func invalidHexFallsBackToAccessibleBlue() {
        #expect(ColorContrast.ratio(ColorContrast.cardBase(for: "nope"), "#FFFFFF") >= 4.5)
    }
}
