import Foundation

/// The character n-gram model of architecture D11 (third source): per language, how plausible a
/// string is as a word of it, learnt from that language's frequency list. It scores the words no
/// dictionary knows — slang, neologisms, rare word forms (R4).
public struct NGramModel: WordModel, Sendable {
    private let languages: [Language: CharacterModel]

    public init(dictionaries: [FrequencyDictionary]) {
        var languages: [Language: CharacterModel] = [:]
        for dictionary in dictionaries {
            let language = dictionary.language
            precondition(languages[language] == nil, "two frequency lists for \(language)")
            languages[language] = CharacterModel(words: dictionary.words)
        }
        self.languages = languages
    }

    public func plausibility(_ word: String, in language: Language) -> Double {
        guard let model = languages[language] else {
            preconditionFailure("no frequency list for \(language)")
        }
        return model.plausibility(Array(word))
    }
}

/// Interpolated Kneser–Ney over the symbols of one language's words, each padded with boundary
/// markers: of KN and Witten–Bell it gave the better held-out log-likelihood, and Ney's per-order
/// discount D = n1 / (n1 + 2·n2) comes from the data, not a tuned constant.
/// Each word counts once (type counts): on held-out list words this beat log-count and raw-count
/// weighting in log-likelihood and in own-versus-other-layout margin — the model scores words
/// beyond the list, shaped like its rare tail, not its top. Every count is an integer, so the model
/// is a pure function of the word set, whatever order a Set hands the words out in.
struct CharacterModel: Sendable {
    private let symbols: [Character: Int]
    private let unknown: Int
    /// Number of symbol ids (boundary, letters, unknown): the base n-grams are packed in.
    private let radix: Int
    /// Index 0 is order 1; the last is `order`.
    private let levels: [Level]
    /// The order-0 model: every letter and the end marker equally likely.
    private let uniform: Double
    /// Log-probability of a symbol the language never showed, and the least any symbol scores: a
    /// symbol unseen in N training predictions is rarer than one seen once, so log 1 / (N + 1).
    private let floor: Double

    init(words: Set<String>) {
        precondition(!words.isEmpty, "an n-gram model needs words")
        let letters = Set(words.joined()).sorted()
        var symbols: [Character: Int] = [:]
        for (index, letter) in letters.enumerated() { symbols[letter] = index + 1 }
        let radix = letters.count + 2
        let window = power(radix, order - 1)

        var top: [Int: Int] = [:]
        var predictions = 0
        for word in words {
            var key = 0
            for symbol in word.map({ symbols[$0]! }) + [boundary] {
                key = key % window * radix + symbol
                top[key, default: 0] += 1
                predictions += 1
            }
        }
        // Lower orders count continuations (Kneser–Ney): how many distinct symbols precede an n-gram.
        var byOrder = [top]
        for length in stride(from: order - 1, through: 1, by: -1) {
            let modulus = power(radix, length)
            var continuations: [Int: Int] = [:]
            for key in byOrder[byOrder.count - 1].keys { continuations[key % modulus, default: 0] += 1 }
            byOrder.append(continuations)
        }

        self.symbols = symbols
        self.unknown = letters.count + 1
        self.radix = radix
        self.levels = byOrder.reversed().map { Level(counts: $0, radix: radix) }
        self.uniform = 1 / Double(letters.count + 1)
        self.floor = -log(Double(predictions + 1))
    }

    /// Mean natural-log probability per predicted symbol, the end marker included.
    func plausibility(_ characters: [Character]) -> Double {
        let ids = [Int](repeating: boundary, count: order - 1)
            + characters.map { symbols[$0] ?? unknown } + [boundary]
        var total = 0.0
        for position in (order - 1)..<ids.count { total += logProbability(ids, at: position) }
        return total / Double(ids.count - (order - 1))
    }

    private func logProbability(_ ids: [Int], at position: Int) -> Double {
        let symbol = ids[position]
        guard symbol != unknown else { return floor }
        var probability = uniform
        var context = 0
        var scale = 1
        for (offset, level) in levels.enumerated() {
            if let backoff = level.backoff[context] {
                probability = (level.discounted[context * radix + symbol] ?? 0) + backoff * probability
            }
            if offset + 1 < levels.count {
                context += ids[position - offset - 1] * scale
                scale *= radix
            }
        }
        return max(log(probability), floor)
    }
}

/// One order of the model, ready to score: the discounted n-gram estimates and, per context, the
/// probability mass left for the order below.
private struct Level: Sendable {
    /// max(c(h·w) − D, 0) / c(h·) for every n-gram h·w seen at this order.
    let discounted: [Int: Double]
    /// D · |{w : c(h·w) > 0}| / c(h·) for every context h seen at this order.
    let backoff: [Int: Double]

    init(counts: [Int: Int], radix: Int) {
        var singletons = 0
        var doubletons = 0
        var totals: [Int: Int] = [:]
        var types: [Int: Int] = [:]
        for (key, count) in counts {
            if count == 1 { singletons += 1 }
            if count == 2 { doubletons += 1 }
            totals[key / radix, default: 0] += count
            types[key / radix, default: 0] += 1
        }
        // Ney's estimate D = n1 / (n1 + 2·n2); with neither singletons nor doubletons it tends to 0.
        let estimateBase = singletons + 2 * doubletons
        let discount = estimateBase == 0 ? 0 : Double(singletons) / Double(estimateBase)
        var discounted: [Int: Double] = [:]
        discounted.reserveCapacity(counts.count)
        for (key, count) in counts {
            discounted[key] = max(Double(count) - discount, 0) / Double(totals[key / radix]!)
        }
        var backoff: [Int: Double] = [:]
        backoff.reserveCapacity(totals.count)
        for (context, total) in totals {
            backoff[context] = discount * Double(types[context]!) / Double(total)
        }
        self.discounted = discounted
        self.backoff = backoff
    }
}

/// Model order, four symbols (three of context): on held-out list words it scored −2.04 (ru) and
/// −2.20 (en) nats per symbol against −2.30 and −2.36 for order 3.
private let order = 4
/// Symbol id of the word boundary, both the start padding and the end marker; 0 keeps the
/// padding out of the packed keys.
private let boundary = 0

private func power(_ base: Int, _ exponent: Int) -> Int {
    (0..<exponent).reduce(1) { product, _ in product * base }
}
