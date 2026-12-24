import Foundation
import MLX
import MLXLMCommon

/// Runs a model whose answer mostly repeats a text it was given, such as a cleaned-up transcript.
///
/// Instead of asking for one word at a time, it guesses that the answer goes on the way the text does
/// and has the model check many words in one go. Every word is still the model's own choice: from the
/// first wrong guess on, the guesses are dropped. Only used inside `ModelContainer.perform`.
final class CopyingGenerator: @unchecked Sendable {
    /// 0 asks for one word at a time, which gives the same answer more slowly.
    private let longestGuess: Int
    /// What every prompt starts with, and the model's state after reading it.
    private var opening: (tokens: [Int], cache: [any KVCache])?

    init(longestGuess: Int) { self.longestGuess = longestGuess }

    /// The answer up to `end`, or nil if it was stopped or reached `maxTokens` first.
    func generate(
        _ prompt: [Int], opening: [Int], copying text: [Int], end: Int, maxTokens: Int,
        context: ModelContext, shouldStop: () -> Bool
    ) throws -> [Int]? {
        var cache = try read(prompt.dropLast(), opening: opening, context)
        // Chosen or given, but not read by the model yet.
        var unread = [prompt[prompt.count - 1]]
        var answer: [Int] = []
        var guesser = Guesser(text: text + [end])
        while answer.count < maxTokens {
            if shouldStop() { return nil }
            // The model adds a word of its own, so this never goes past `maxTokens`.
            let guess = guesser.guess(after: answer, atMost: min(longestGuess, maxTokens - answer.count - 1))
            // Some layers can drop their last words again. The others need a copy from before.
            let before = cache.map { $0.isTrimmable ? nil : $0.copy() }
            let read = unread + guess
            let choices = autoreleasepool {
                let logits = context.model(
                    LMInput.Text(tokens: MLXArray(read)[.newAxis]), cache: cache, state: nil).logits
                let choices = argMax(logits[0, (unread.count - 1)...], axis: -1).asType(.int32)
                eval([choices] + cache.flatMap { $0.innerState() })
                return choices.asArray(Int32.self).map(Int.init)
            }
            let right = zip(guess, choices).prefix { $0 == $1 }.count
            guesser.advance(right)
            // The right guesses, and the word the model chose after them.
            let new = choices[...right]
            if let stop = new.firstIndex(of: end) { return answer + new[..<stop] }
            answer += new
            if right == guess.count {
                unread = [choices[right]]
            } else {
                cache = zip(cache, before).map { layer, copy in
                    if let copy { return copy }
                    layer.trim(read.count)
                    return layer
                }
                unread += new
            }
        }
        return nil
    }

    /// The model's state after reading `prompt`. The opening is read only once.
    private func read(_ prompt: ArraySlice<Int>, opening: [Int], _ context: ModelContext) throws -> [any KVCache] {
        func read(_ tokens: ArraySlice<Int>, into cache: [any KVCache]) {
            guard !tokens.isEmpty else { return }
            _ = context.model.nextTokenLogits(
                LMInput.Text(tokens: MLXArray(Array(tokens))[.newAxis]), cache: cache, state: nil)
            eval(cache.flatMap { $0.innerState() })
        }
        // The last token may turn into another one, depending on what follows.
        let opening = Array(opening.dropLast())
        guard prompt.starts(with: opening) else {
            let cache = try context.model.newCache(parameters: nil)
            read(prompt, into: cache)
            return cache
        }
        if self.opening?.tokens != opening {
            let cache = try context.model.newCache(parameters: nil)
            read(opening[...], into: cache)
            self.opening = (opening, cache)
        }
        let cache = self.opening!.cache.map { $0.copy() }
        read(prompt.dropFirst(opening.count), into: cache)
        return cache
    }
}

/// Guesses how a copy of `text` goes on, from its last two words so far.
struct Guesser {
    private let text: [Int]
    private var position = 0

    init(text: [Int]) { self.text = text }

    mutating func guess(after answer: [Int], atMost count: Int) -> [Int] {
        if let last = answer.last {
            let previous = answer.dropLast().last
            func follows(_ index: Int) -> Bool {
                text[index - 1] == last && (previous == nil || index < 2 || text[index - 2] == previous)
            }
            // Right here, a little further on after something was left out, or anywhere else.
            guard let next = (max(position, 1)..<max(position + 1, text.count)).first(where: { $0 < text.count && follows($0) })
                ?? text.indices.dropFirst().first(where: follows)
            else { return [] }
            position = next
        }
        return Array(text[position...].prefix(count))
    }

    /// The first `count` words of the last guess were right.
    mutating func advance(_ count: Int) { position = min(position + count, text.count) }
}
