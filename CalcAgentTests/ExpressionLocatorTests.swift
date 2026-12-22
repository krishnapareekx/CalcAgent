//
//  ExpressionLocatorTests.swift
//  CalcAgentTests
//
//  Tests for finding questions among OCR lines, including questions written
//  vertically ("3" / "+ 44" / "+ 6"). Line positions are measured from real
//  screenshots (1179 × 2377 pixels).
//
//  Folder in Xcode: CalcAgentTests/
//  Target membership: CalcAgentTests ONLY
//

import Testing
import CoreGraphics
@testable import CalcAgent

struct ExpressionLocatorTests {

    private let screenWidth: CGFloat = 1179
    private let screenHeight: CGFloat = 2377

    /// Builds a line from pixel coordinates (origin top-left, like a screenshot).
    private func line(_ text: String, _ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat,
                      alternatives: [String] = []) -> RecognizedLine {
        RecognizedLine(
            text: text,
            confidence: 0.9,
            boundingBox: CGRect(x: x1 / screenWidth,
                                y: 1 - y2 / screenHeight,        // Vision: origin bottom-left
                                width: (x2 - x1) / screenWidth,
                                height: (y2 - y1) / screenHeight),
            alternatives: alternatives
        )
    }

    private func answer(for lines: [RecognizedLine]) -> String? {
        guard let expression = ExpressionLocator.bestExpression(in: lines),
              case .success(let value) = CalculatorEngine.evaluate(expression) else { return nil }
        return CalculatorEngine.format(value)
    }

    private var keypad: [RecognizedLine] {
        [
            line("1", 200, 1640, 225, 1690), line("2", 575, 1640, 605, 1690), line("3", 950, 1640, 985, 1690),
            line("4", 200, 1805, 225, 1860), line("5", 575, 1805, 605, 1860), line("6", 950, 1805, 985, 1860),
            line("7", 200, 1975, 225, 2025), line("8", 575, 1975, 605, 2025), line("9", 950, 1975, 985, 2025),
        ]
    }

    private var header: [RecognizedLine] {
        [
            line("krishn...", 180, 60, 325, 90),
            line("1075", 180, 100, 245, 128),
            line("14", 100, 195, 138, 228),
            line("TYPE OUT YOUR ANSWER", 428, 1335, 750, 1357),
        ]
    }

    // MARK: Two numbers, stacked

    @Test func stackedDivision() {
        let lines = header + keypad + [
            line("54", 580, 780, 680, 835),
            line("÷ 6", 572, 880, 678, 940),
        ]
        #expect(answer(for: lines) == "9")
    }

    @Test func stackedDivisionWithSignReadSeparately() {
        let lines = header + keypad + [
            line("54", 580, 780, 680, 835),
            line("÷", 572, 890, 605, 930),
            line("6", 634, 880, 678, 940),
        ]
        #expect(answer(for: lines) == "9")
    }

    @Test func operatorOnFirstLine() {
        let lines = keypad + [
            line("54 ÷", 560, 780, 700, 835),
            line("6", 634, 880, 678, 940),
        ]
        #expect(answer(for: lines) == "9")
    }

    // MARK: Three to five numbers, stacked

    @Test func threeStackedNumbers() {
        // From the screenshot: "3" / "+ 44" / "+ 6", with an old answer in the floating window.
        let lines = header + keypad + [
            line("CALCAGENT", 607, 37, 870, 67),
            line("3 + 44 = 47", 610, 100, 870, 148),
            line("47", 635, 215, 840, 345),
            line("3", 635, 705, 675, 755),
            line("+ 44", 518, 805, 680, 860),
            line("+ 6", 572, 905, 678, 960),
        ]
        #expect(answer(for: lines) == "53")
    }

    @Test func threeStackedNumbersWithSignsReadSeparately() {
        let lines = header + keypad + [
            line("3", 635, 705, 675, 755),
            line("+", 518, 815, 552, 850), line("44", 578, 805, 680, 860),
            line("+", 572, 915, 606, 950), line("6", 634, 905, 678, 960),
        ]
        #expect(answer(for: lines) == "53")
    }

    @Test func fiveStackedNumbers() {
        let lines = header + keypad + [
            line("3", 635, 600, 675, 655),
            line("+ 44", 518, 700, 680, 755),
            line("+ 6", 572, 800, 678, 855),
            line("+ 12", 518, 900, 680, 955),
            line("+ 8", 572, 1000, 678, 1055),
        ]
        #expect(answer(for: lines) == "73")
    }

    @Test func fiveStackedMixedOperators() {
        // 12 + 7 - 4 × 3 ÷ 2 = 12 + 7 - 6 = 13
        let lines = keypad + [
            line("12", 600, 600, 680, 655),
            line("+ 7", 560, 700, 680, 755),
            line("- 4", 560, 800, 680, 855),
            line("× 3", 560, 900, 680, 955),
            line("÷ 2", 560, 1000, 680, 1055),
        ]
        #expect(answer(for: lines) == "13")
    }

    // MARK: Division sign rescue

    @Test func divisionSignMisreadAsPlus() {
        // Vision's best guess says "+", but another guess says "÷".
        let lines = keypad + [
            line("54", 580, 780, 680, 835),
            line("+ 6", 572, 880, 678, 940, alternatives: ["÷ 6", "-6"]),
        ]
        #expect(answer(for: lines) == "9")
    }

    @Test func divisionSignSplitIntoMinusColon() {
        let lines = keypad + [
            line("54", 580, 780, 680, 835),
            line("-: 6", 572, 880, 678, 940),
        ]
        #expect(answer(for: lines) == "9")
    }

    // MARK: Things that must NOT be read as questions

    @Test func singleLineCalculatorIgnoresOwnWindow() {
        let lines = [
            line("5 + 5 = 10", 627, 92, 855, 135),   // floating window: ignored
            line("10", 648, 210, 845, 335),
            line("5+5", 795, 620, 1125, 760),
            line("÷", 960, 915, 1048, 995),
            line("9", 697, 1190, 757, 1275),
        ]
        #expect(answer(for: lines) == "10")
    }

    @Test func unrelatedStackedTextIsIgnored() {
        let lines = [
            line("Score", 100, 100, 300, 150),
            line("120", 100, 160, 250, 210),
            line("Level 3", 100, 220, 300, 270),
            line("-1 life", 100, 280, 300, 330),
        ]
        #expect(ExpressionLocator.bestExpression(in: lines) == nil)
    }

    @Test func textBelowIsNotAddedToSum() {
        let lines = [
            line("3 + 44", 518, 805, 680, 860),
            line("-1 life", 518, 905, 700, 960),
        ]
        #expect(answer(for: lines) == "47")
    }

    @Test func keypadButtonsAreNotMerged() {
        #expect(ExpressionLocator.mergeRows(keypad).count == keypad.count)
    }
}
