//
//  CalculatorEngineTests.swift
//  CalcAgentTests
//
//  Tests for ExpressionParser and CalculatorEngine (Phase 2).
//  Run with Product → Test (⌘U). The iPhone simulator is fine for these.
//
//  Folder in Xcode: CalcAgentTests/
//  Target membership: CalcAgentTests ONLY (not the app target)
//

import Testing
@testable import CalcAgent

struct CalculatorEngineTests {

    // Helper: the answer string, or nil if the calculation failed.
    private func answer(_ text: String) -> String? {
        try? CalculatorEngine.calculate(text).get()
    }

    // MARK: Four operations

    @Test func addition() {
        #expect(answer("25 + 35") == "60")
        #expect(answer("125 + 250") == "375")
        #expect(answer("90 + 2") == "92")
    }

    @Test func subtraction() {
        #expect(answer("90 - 45") == "45")
        #expect(answer("500 - 275") == "225")
        #expect(answer("5 - 8") == "-3")
    }

    @Test func multiplication() {
        #expect(answer("12 × 8") == "96")
        #expect(answer("12 * 8") == "96")
        #expect(answer("12 x 8") == "96")
        #expect(answer("125 × 4") == "500")
    }

    @Test func division() {
        #expect(answer("144 ÷ 12") == "12")
        #expect(answer("144 / 12") == "12")
        #expect(answer("10 ÷ 4") == "2.5")
        #expect(answer("10 ÷ 3") == "3.333333")
    }

    // MARK: Decimals, negatives, precedence

    @Test func decimals() {
        #expect(answer("0.1 + 0.2") == "0.3")
        #expect(answer("2.5 × 4") == "10")
    }

    @Test func negativeNumbers() {
        #expect(answer("-5 + 3") == "-2")
        #expect(answer("5 - -3") == "8")
        #expect(answer("-4 × -2") == "8")
    }

    @Test func multiplicationBeforeAddition() {
        #expect(answer("2 + 3 × 4") == "14")
        #expect(answer("20 - 10 ÷ 2") == "15")
    }

    // MARK: Errors

    @Test func divisionByZero() {
        #expect(CalculatorEngine.calculate("5 ÷ 0") == .failure(.divisionByZero))
    }

    @Test func invalidExpressions() {
        #expect(CalculatorEngine.calculate("hello") == .failure(.invalidExpression))
        #expect(CalculatorEngine.calculate("12 +") == .failure(.invalidExpression))
        #expect(CalculatorEngine.calculate("42") == .failure(.invalidExpression))
    }

    // MARK: OCR-style text

    @Test func findsExpressionInsideText() {
        #expect(answer("Q3: What is 12 × 8 = ?") == "96")
        #expect(answer("25+35=") == "60")
        #expect(answer("1,250 + 250") == "1500")
        #expect(answer("90 − 45") == "45")   // Unicode minus sign
    }

    @Test func ignoresSolvedEquations() {
        // CalcAgent's own floating window shows these; they must be ignored.
        #expect(ExpressionParser.findExpression(in: "12 × 8 = 96") == nil)
        #expect(ExpressionParser.findExpression(in: "12 ÷ 0 = Error") == nil)
    }

    @Test func ignoresDates() {
        #expect(ExpressionParser.findExpression(in: "2026-12-14") == nil)
        #expect(ExpressionParser.findExpression(in: "12/14/2026") == nil)
        #expect(ExpressionParser.findExpression(in: "10:30") == nil)
        // A single tight minus or slash is fine.
        #expect(answer("90-45=?") == "45")
        #expect(answer("90-45") == "45")
        #expect(answer("54/6") == "9")
    }

    // MARK: Division variants (ways OCR may read ÷)

    @Test func divisionVariants() {
        #expect(answer("54 ÷ 6") == "9")
        #expect(answer("54 ➗ 6") == "9")
        #expect(answer("54 : 6") == "9")
        #expect(answer("54 -: 6") == "9")
        #expect(answer("54 :- 6") == "9")
        #expect(answer("100 ÷ 4 ÷ 5") == "5")
    }

    // MARK: Many numbers

    @Test func fiveNumbers() {
        #expect(answer("3 + 44 + 6 + 12 + 8") == "73")
        #expect(answer("12 + 7 - 4 × 3 ÷ 2") == "13")
        #expect(ExpressionParser.parse("3 + 44 + 6 + 12 + 8")?.operandCount == 5)
    }

    @Test func displayText() {
        #expect(ExpressionParser.parse("12*8")?.displayText == "12 × 8")
        #expect(ExpressionParser.parse("90 - 45")?.displayText == "90 − 45")
    }
}
