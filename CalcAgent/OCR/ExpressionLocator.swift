//
//  ExpressionLocator.swift
//  CalcAgent
//
//  Finds the arithmetic question among the lines Vision recognized.
//  Handles these layouts:
//    • one line:        "3 + 44 + 6"
//    • stacked lines:   "3"             "54"
//                       "+ 44"          "÷ 6"
//                       "+ 6"
//      (up to `maximumOperands` numbers)
//  If several questions are visible, the one in the biggest text wins;
//  then the one with more numbers; then the one nearer the top.
//
//  Folder in Xcode: CalcAgent/OCR/
//  Target membership: CalcAgent
//
//  No Vision import here, so it can be unit-tested with made-up lines.
//

import Foundation
import CoreGraphics

/// One line of recognized text.
nonisolated struct RecognizedLine: Sendable, Equatable {
    let text: String
    /// 0...1, how sure Vision is about this line.
    let confidence: Float
    /// Normalized (0...1). Origin at the BOTTOM-left, like Vision.
    let boundingBox: CGRect
    /// Vision's other guesses for the same line (2nd, 3rd best).
    var alternatives: [String] = []
}

nonisolated enum ExpressionLocator {

    /// Most numbers one question may have.
    static let maximumOperands = 10

    /// The most likely question on screen, or nil.
    static func bestExpression(in lines: [RecognizedLine],
                               minimumConfidence: Float = 0.4) -> ParsedExpression? {
        let cleaned = lines
            .filter { $0.confidence >= minimumConfidence }
            .map { line in
                RecognizedLine(text: preferredText(for: line),
                               confidence: line.confidence,
                               boundingBox: line.boundingBox)
            }
            .filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }

        var best: Candidate?
        for candidate in candidates(from: mergeRows(cleaned)) {
            guard let current = best else {
                best = candidate
                continue
            }
            if isBetter(candidate, than: current) {
                best = candidate
            }
        }
        return best?.expression
    }

    // MARK: - Choosing between candidates

    nonisolated struct Candidate {
        let expression: ParsedExpression
        /// Height of the tallest line used (a measure of how big the text is).
        let textHeight: CGFloat
        /// Top edge of the first line (bigger = nearer the top of the screen).
        let top: CGFloat
    }

    private static func isBetter(_ candidate: Candidate, than current: Candidate) -> Bool {
        if candidate.textHeight > current.textHeight * 1.1 { return true }
        let similarSize = abs(candidate.textHeight - current.textHeight) <= current.textHeight * 0.1
        guard similarSize else { return false }

        // Same size: the fuller question wins ("3 + 44 + 6" beats "44 + 6").
        if candidate.expression.operandCount != current.expression.operandCount {
            return candidate.expression.operandCount > current.expression.operandCount
        }
        return candidate.top > current.top
    }

    // MARK: - Building candidates

    static func candidates(from lines: [RecognizedLine]) -> [Candidate] {
        var result: [Candidate] = []

        for first in lines {
            var text = first.text
            var current = first
            var tallest = first.boundingBox.height

            // Step 1: a question on this line, or a vertical question that
            // starts here. Lines are only joined when they look like vertical
            // arithmetic, so "Level 3" above "-1 life" is never read as 3 - 1:
            //   "54"   then "÷ 6"  (or "÷" then "6")
            //   "54 ÷" then "6"
            var found = ExpressionParser.findExpression(in: text)
            if found == nil {
                let normalized = ExpressionParser.normalize(first.text)
                if matches(normalized, pureNumberPattern),
                   let next = continuation(below: first, in: lines) {
                    text += " " + next.text
                    tallest = max(tallest, next.height)
                    current = next.lastLine
                } else if matches(normalized, numberThenOperatorPattern),
                          let below = nearestLine(below: first, in: lines),
                          matches(ExpressionParser.normalize(below.text), pureNumberPattern) {
                    text += " " + below.text
                    tallest = max(tallest, below.boundingBox.height)
                    current = below
                }
                found = ExpressionParser.findExpression(in: text)
            }
            guard var expression = found else { continue }

            // Step 2: keep adding lines that continue the sum, like "+ 6" or
            // "÷ 2" (an operator and a number, nothing else). A lone operator
            // line followed by a number line also counts.
            while expression.operandCount < maximumOperands,
                  let next = continuation(below: current, in: lines) {
                let extendedText = text + " " + next.text
                guard let extended = ExpressionParser.findExpression(in: extendedText),
                      extended.operandCount > expression.operandCount else { break }
                text = extendedText
                expression = extended
                tallest = max(tallest, next.height)
                current = next.lastLine
            }

            result.append(Candidate(expression: expression,
                                    textHeight: tallest,
                                    top: first.boundingBox.maxY))
        }
        return result
    }

    // Patterns for whole lines (after ExpressionParser.normalize).
    private static let pureNumberPattern = #"^\s*-?\d+(?:\.\d+)?\s*$"#                    // "54"
    private static let numberThenOperatorPattern = #"^\s*-?\d+(?:\.\d+)?\s*[-+*/]\s*$"#    // "54 ÷"
    private static let operatorThenNumberPattern = #"^\s*[-+*/]\s*-?\d+(?:\.\d+)?\s*$"#    // "÷ 6"
    private static let loneOperatorPattern = #"^\s*[-+*/]\s*$"#                            // "÷"

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    /// The next line(s) below `upper` if they continue a sum.
    private static func continuation(below upper: RecognizedLine,
                                     in lines: [RecognizedLine])
        -> (text: String, height: CGFloat, lastLine: RecognizedLine)? {
        guard let below = nearestLine(below: upper, in: lines) else { return nil }
        let normalized = ExpressionParser.normalize(below.text)

        // "+ 6", "÷ 2", "-15"
        if matches(normalized, operatorThenNumberPattern) {
            return (below.text, below.boundingBox.height, below)
        }

        // "+" on its own line, then "6" on the next
        if matches(normalized, loneOperatorPattern),
           let number = nearestLine(below: below, in: lines),
           matches(ExpressionParser.normalize(number.text), pureNumberPattern) {
            return (below.text + " " + number.text,
                    max(below.boundingBox.height, number.boundingBox.height),
                    number)
        }
        return nil
    }

    // MARK: - Division sign rescue

    /// "÷" is the symbol OCR gets wrong most often (it may come out as "+" or
    /// "-"). If Vision's best guess has another operator but one of its other
    /// guesses is the same text with "÷" in that place, use the "÷" version.
    static func preferredText(for line: RecognizedLine) -> String {
        let best = ExpressionParser.normalize(line.text)
        guard !best.contains("/") else { return line.text }

        for alternative in line.alternatives {
            let normalized = ExpressionParser.normalize(alternative)
            guard normalized.contains("/") else { continue }
            if skeleton(of: normalized) == skeleton(of: best) {
                return alternative
            }
        }
        return line.text
    }

    /// The text without operators and spaces: "54 ÷ 6" and "54 + 6" -> "546".
    private static func skeleton(of normalized: String) -> String {
        normalized.filter { !"+-*/ ".contains($0) }
    }

    // MARK: - Geometry

    /// Joins pieces that Vision split on one row, e.g. "÷" and "6" -> "÷ 6".
    /// Only pieces very close together are joined (gap under ~1.5 characters),
    /// so separate keypad buttons or columns stay separate.
    static func mergeRows(_ lines: [RecognizedLine]) -> [RecognizedLine] {
        var merged: [RecognizedLine] = []
        for line in lines.sorted(by: { $0.boundingBox.minX < $1.boundingBox.minX }) {
            if let index = merged.lastIndex(where: { isSameRow(left: $0, right: line) }) {
                let left = merged[index]
                merged[index] = RecognizedLine(
                    text: left.text + " " + line.text,
                    confidence: min(left.confidence, line.confidence),
                    boundingBox: left.boundingBox.union(line.boundingBox)
                )
            } else {
                merged.append(line)
            }
        }
        return merged
    }

    private static func isSameRow(left: RecognizedLine, right: RecognizedLine) -> Bool {
        let a = left.boundingBox
        let b = right.boundingBox

        // Must overlap vertically by at least half the smaller height.
        let verticalOverlap = min(a.maxY, b.maxY) - max(a.minY, b.minY)
        guard verticalOverlap >= 0.5 * min(a.height, b.height) else { return false }

        // Horizontal gap compared with the average character width
        // (both measured along x, so the screen's shape doesn't matter).
        let charWidthA = a.width / CGFloat(max(left.text.count, 1))
        let charWidthB = b.width / CGFloat(max(right.text.count, 1))
        let averageCharWidth = (charWidthA + charWidthB) / 2
        let horizontalGap = b.minX - a.maxX
        return horizontalGap > -averageCharWidth && horizontalGap < 1.5 * averageCharWidth
    }

    /// The closest line directly underneath `upper`, if any.
    private static func nearestLine(below upper: RecognizedLine,
                                    in lines: [RecognizedLine]) -> RecognizedLine? {
        lines
            .filter { isStacked($0, below: upper) }
            .min { gap(from: upper, to: $0) < gap(from: upper, to: $1) }
    }

    /// True if `lower` sits right under `upper`: close vertically and
    /// overlapping horizontally.
    static func isStacked(_ lower: RecognizedLine, below upper: RecognizedLine) -> Bool {
        let u = upper.boundingBox
        let l = lower.boundingBox
        guard l.midY < u.midY else { return false }          // must be lower on screen

        let lineHeight = max(u.height, l.height)
        let verticalGap = gap(from: upper, to: lower)
        guard verticalGap > -0.5 * lineHeight, verticalGap < 1.5 * lineHeight else { return false }

        let overlap = min(u.maxX, l.maxX) - max(u.minX, l.minX)
        let centersClose = abs(u.midX - l.midX) < 0.5 * max(u.width, l.width)
        return overlap > 0 || centersClose
    }

    /// Space between the bottom of `upper` and the top of `lower`.
    private static func gap(from upper: RecognizedLine, to lower: RecognizedLine) -> CGFloat {
        upper.boundingBox.minY - lower.boundingBox.maxY
    }
}
