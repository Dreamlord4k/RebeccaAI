import Foundation

public enum DialogueOverlap {
    private static let expression = try? NSRegularExpression(pattern: #"[\p{L}\p{N}]+"#)
    private static func words(_ text: String) -> [String] {
        guard let expression else { return [] }
        let value = text.lowercased() as NSString
        return expression.matches(in: value as String, range: NSRange(location: 0, length: value.length)).map { value.substring(with: $0.range) }
    }
    private static func grams(_ words: [String], size: Int) -> Set<[String]> {
        guard words.count >= size else { return [] }
        return Set((0...(words.count - size)).map { Array(words[$0..<$0 + size]) })
    }
    public static func stronglyMatches(_ answer: String, examples: [CharacterDialogueExample]) -> Bool {
        let actual = words(answer)
        return examples.contains { example in
            let reference = words(example.assistant)
            guard reference.count >= 3, actual.count >= 3 else { return false }
            let size = min(5, reference.count)
            let referenceGrams = grams(reference, size: size), answerGrams = grams(actual, size: size)
            let matched = referenceGrams.intersection(answerGrams).count
            return matched > 0 && Double(matched) / Double(referenceGrams.count) >= 0.5
        }
    }
}
