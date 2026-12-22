//
//  ExpressionParser.swift
//  CalcAgent
//
//  Turns OCR text such as "Q3: 12 × 8 = ?" into a list of numbers and
//  operators. It never evaluates code; it only reads digits and the four
//  arithmetic symbols.
//
//  Folder in Xcode: CalcAgent/Calculator/
//  Target membership: CalcAgent
//

import Foundation

/// The four supported operators.
nonisolated enum ArithmeticOperator: String, Sendable {
    case add = "+"
    case subtract = "-"
    case multiply = "*"
    case divide = "/"

    /// How the operator is shown to the user (in the app and in PiP).
    var displaySymbol: String {
        switch self {
        case .add: return "+"
        case .subtract: return "−"
        case .multiply: return "×"
        case .divide: return "÷"
        }
    }
}

/// One piece of an expression: a number or an operator.
nonisolated enum ExpressionToken: Equatable, Sendable {
    case number(Decimal)
    case op(ArithmeticOperator)
}

/// A validated expression, ready for CalculatorEngine.
nonisolated struct ParsedExpression: Equatable, Sendable {
    /// Always number, operator, number, operator, number ...
    let tokens: [ExpressionToken]

    /// How many numbers the expression has ("3 + 44 + 6" -> 3).
    var operandCount: Int { (tokens.count + 1) / 2 }

    /// Human-friendly text, for example "12 × 8".
    var displayText: String {
        tokens.map { token in
            switch token {
            case .number(let value): return CalculatorEngine.format(value)
            case .op(let op): return op.displaySymbol
            }
        }
        .joined(separator: " ")
    }
}

nonisolated enum ExpressionParser {

    // MARK: - Public API

    /// Finds the first arithmetic question inside a line of OCR text.
    /// Returns nil if the line holds no question, or only an already
    /// answered one such as "12 + 3 = 15".
    static func findExpression(in text: String) -> ParsedExpression? {
        let normalized = normalize(text)
        let nsText = normalized as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        for match in candidateRegex.matches(in: normalized, range: fullRange) {
            let candidate = nsText.substring(with: match.range)
            let afterIndex = match.range.location + match.range.length
            let trailing = nsText.substring(from: afterIndex)

            // Skip solved equations, e.g. CalcAgent's own PiP text "12 × 8 = 96".
            if isAnsweredEquation(trailing) { continue }

            guard let tokenized = tokenize(candidate) else { continue }

            // "2024-12-14" or "12/14/2026" look like maths but are dates:
            // two or more '-' or '/' with no spaces, and no other operators.
            // Those only count if the text clearly asks a question ("=" or "?").
            // A single tight one, like "54/6" or "90-45", is accepted.
            if tokenized.looksLikeDate && !asksForAnswer(trailing) { continue }

            return ParsedExpression(tokens: tokenized.tokens)
        }
        return nil
    }

    /// Convenience used by tests: parse a whole string.
    static func parse(_ text: String) -> ParsedExpression? {
        findExpression(in: text)
    }

    // MARK: - Normalization

    /// Converts the many symbols OCR can return into plain + - * /.
    /// Dedicated maths symbols get spaces around them so they are never
    /// mistaken for date separators later.
    static func normalize(_ text: String) -> String {
        var result = text

        let multiplySymbols = ["×", "✕", "✖", "⨯", "∗", "·", "•"]
        let divideSymbols = ["÷", "／", "∕", "➗", "∶", "⁄"]
        let minusSymbols = ["−", "–", "—", "‒", "﹣", "－"]
        let plusSymbols = ["＋", "﹢"]

        for symbol in multiplySymbols { result = result.replacingOccurrences(of: symbol, with: " * ") }
        for symbol in divideSymbols { result = result.replacingOccurrences(of: symbol, with: " / ") }
        for symbol in minusSymbols { result = result.replacingOccurrences(of: symbol, with: " - ") }
        for symbol in plusSymbols { result = result.replacingOccurrences(of: symbol, with: " + ") }

        // OCR sometimes splits "÷" into "-:" or ":-" (between two numbers,
        // or at the start of a line in vertical questions: "-: 6").
        result = brokenDivideRegex.stringByReplacingMatches(
            in: result,
            range: NSRange(location: 0, length: (result as NSString).length),
            withTemplate: " / "
        )

        // A colon with a space next to it between numbers means divide:
        // "54 : 6", "54 :6", or ": 6" at the start of a line.
        // "10:30" (a time, no spaces) and "Time: 10" are left alone.
        result = spacedColonRegex.stringByReplacingMatches(
            in: result,
            range: NSRange(location: 0, length: (result as NSString).length),
            withTemplate: " / "
        )

        // The letter x or X between two numbers means multiply: "12x8", "12 X 8".
        result = letterXRegex.stringByReplacingMatches(
            in: result,
            range: NSRange(location: 0, length: (result as NSString).length),
            withTemplate: " * "
        )

        // Remove thousands separators: "1,250" -> "1250".
        result = thousandsCommaRegex.stringByReplacingMatches(
            in: result,
            range: NSRange(location: 0, length: (result as NSString).length),
            withTemplate: ""
        )

        return result
    }

    // MARK: - Private helpers

    /// number (operator number)+ ; a number may have a leading minus and decimals.
    /// The look-behind stops matches that start in the middle of a word or number.
    nonisolated(unsafe) private static let candidateRegex = try! NSRegularExpression(
        pattern: #"(?<![\w.])-?\d+(?:\.\d+)?(?:\s*[-+*/]\s*-?\d+(?:\.\d+)?)+"#
    )

    nonisolated(unsafe) private static let letterXRegex = try! NSRegularExpression(
        pattern: #"(?<=\d)\s*[xX]\s*(?=-?\d)"#
    )

    nonisolated(unsafe) private static let brokenDivideRegex = try! NSRegularExpression(
        pattern: #"(?:(?<=\d)|^)\s*(?:-\s*:|:\s*-)\s*(?=-?\d)"#
    )

    nonisolated(unsafe) private static let spacedColonRegex = try! NSRegularExpression(
        pattern: #"(?:(?<=\d)(?:\s+:\s*|:\s+)|^\s*:\s*)(?=-?\d)"#
    )

    nonisolated(unsafe) private static let thousandsCommaRegex = try! NSRegularExpression(
        pattern: #"(?<=\d),(?=\d{3}(?!\d))"#
    )

    /// True for text starting with "= <number>" or "= <word>", meaning the
    /// answer is already shown ("12 + 3 = 15", CalcAgent's own "12 ÷ 0 = Error").
    /// "= ?", "= ___" and a bare "=" still count as questions.
    private static func isAnsweredEquation(_ trailing: String) -> Bool {
        trailing.range(of: #"^\s*=\s*(-?\d|[A-Za-z])"#, options: .regularExpression) != nil
    }

    /// True if the text right after the expression starts with "=" or "?".
    private static func asksForAnswer(_ trailing: String) -> Bool {
        trailing.range(of: #"^\s*[=?]"#, options: .regularExpression) != nil
    }

    nonisolated private struct TokenizeResult {
        let tokens: [ExpressionToken]
        /// Two or more '-' or '/' without spaces and nothing else: "2026-12-14".
        let looksLikeDate: Bool
    }

    /// Splits a candidate such as "12 * -3 + 4.5" into tokens.
    private static func tokenize(_ text: String) -> TokenizeResult? {
        let chars = Array(text)
        var index = 0
        var tokens: [ExpressionToken] = []
        var expectingNumber = true
        var tightCount = 0
        var operatorCount = 0

        func skipSpaces() {
            while index < chars.count, chars[index].isWhitespace { index += 1 }
        }

        while true {
            skipSpaces()
            if index >= chars.count { break }

            if expectingNumber {
                var numberText = ""
                if chars[index] == "-" {
                    numberText.append("-")
                    index += 1
                }
                while index < chars.count,
                      (chars[index].isASCII && chars[index].isNumber) || chars[index] == "." {
                    numberText.append(chars[index])
                    index += 1
                }
                guard let value = Decimal(string: numberText, locale: Locale(identifier: "en_US_POSIX")),
                      numberText != "-", !numberText.isEmpty else {
                    return nil
                }
                tokens.append(.number(value))
                expectingNumber = false
            } else {
                guard let op = ArithmeticOperator(rawValue: String(chars[index])) else { return nil }
                let spaceBefore = index > 0 && chars[index - 1].isWhitespace
                let spaceAfter = index + 1 < chars.count && chars[index + 1].isWhitespace
                if (op == .subtract || op == .divide) && !spaceBefore && !spaceAfter {
                    tightCount += 1
                }
                operatorCount += 1
                tokens.append(.op(op))
                index += 1
                expectingNumber = true
            }
        }

        // A valid expression ends with a number and has at least one operator.
        guard !expectingNumber, tokens.count >= 3 else { return nil }
        let looksLikeDate = tightCount >= 2 && tightCount == operatorCount
        return TokenizeResult(tokens: tokens, looksLikeDate: looksLikeDate)
    }
}
