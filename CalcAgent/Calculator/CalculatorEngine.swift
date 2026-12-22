//
//  CalculatorEngine.swift
//  CalcAgent
//
//  Calculates a ParsedExpression safely with Decimal (no floating-point
//  surprises such as 0.1 + 0.2 = 0.30000000000000004).
//  Multiplication and division are done before addition and subtraction.
//
//  Folder in Xcode: CalcAgent/Calculator/
//  Target membership: CalcAgent
//

import Foundation

nonisolated enum CalculationError: Error, Equatable, Sendable {
    case invalidExpression
    case divisionByZero
    case resultOutOfRange

    /// Short text shown in the app and in PiP.
    var message: String {
        switch self {
        case .invalidExpression: return "Invalid expression"
        case .divisionByZero: return "Can't divide by 0"
        case .resultOutOfRange: return "Number too large"
        }
    }
}

nonisolated enum CalculatorEngine {

    /// Answers are rounded to this many decimal places.
    static let maximumFractionDigits = 6

    /// Parses and calculates in one step. Handy for tests.
    static func calculate(_ text: String) -> Result<String, CalculationError> {
        guard let expression = ExpressionParser.parse(text) else {
            return .failure(.invalidExpression)
        }
        return evaluate(expression).map(format)
    }

    /// Calculates an already-parsed expression.
    static func evaluate(_ expression: ParsedExpression) -> Result<Decimal, CalculationError> {
        let tokens = expression.tokens

        // Structure check: number (op number)*
        guard tokens.count >= 3, tokens.count % 2 == 1 else { return .failure(.invalidExpression) }

        guard case .number(let firstValue) = tokens[0] else { return .failure(.invalidExpression) }

        // Pass 1: do × and ÷, keep + and − for later.
        var values: [Decimal] = [firstValue]
        var pendingOperators: [ArithmeticOperator] = []

        var index = 1
        while index < tokens.count {
            guard case .op(let op) = tokens[index],
                  case .number(let right) = tokens[index + 1] else {
                return .failure(.invalidExpression)
            }

            switch op {
            case .multiply:
                values[values.count - 1] = values[values.count - 1] * right
            case .divide:
                if right.isZero { return .failure(.divisionByZero) }
                values[values.count - 1] = values[values.count - 1] / right
            case .add, .subtract:
                pendingOperators.append(op)
                values.append(right)
            }
            index += 2
        }

        // Pass 2: + and − from left to right.
        var result = values[0]
        for (offset, op) in pendingOperators.enumerated() {
            let right = values[offset + 1]
            result = (op == .add) ? result + right : result - right
        }

        guard !result.isNaN, result.isFinite else { return .failure(.resultOutOfRange) }
        return .success(result)
    }

    /// Formats an answer: no trailing zeros, at most 6 decimals.
    /// 92 -> "92", 2.5 -> "2.5", 10 ÷ 3 -> "3.333333"
    static func format(_ value: Decimal) -> String {
        var input = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &input, maximumFractionDigits, .plain)
        if rounded.isZero { return "0" }
        return NSDecimalNumber(decimal: rounded).stringValue
    }
}
