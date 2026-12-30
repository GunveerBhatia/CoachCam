import Foundation

/// What a model says is happening in the view, after validation. Every text in it passed the
/// rules below; anything that failed was dropped, never replaced with made-up words.
struct SceneReading: Codable, Equatable, Sendable {
    enum Distance: String, Codable, CaseIterable, Sendable { case close, medium, wide }
    /// Camera height: advice only (an angle), separate from the lens.
    enum Height: String, Codable, CaseIterable, Sendable { case low, chest, eye, high }

    struct Idea: Codable, Equatable, Sendable {
        var name: String
        var distance: Distance
        var height: Height
        var tip: String
    }

    /// 2–5 exact words ("Woman reading menu"), or nil when the model's caption broke the rules.
    var caption: String?
    var subject: String
    var action: String
    var setting: String
    /// What must stay in frame for the photo to make sense ("her face", "the menu"). ≤ 4.
    var mustKeep: [String]
    /// 3–4 clearly different shots, at least 2 different distances.
    var ideas: [Idea]
    /// Which model said it.
    var source: SceneModel
    /// How long it took, in milliseconds.
    var ms: Int
}

/// A model's raw answer before validation (Gemini JSON, or Apple's guided generation mapped
/// onto it). Lenient: any field may be missing or wrong.
struct RawSceneReading: Decodable, Equatable, Sendable {
    struct RawIdea: Decodable, Equatable, Sendable {
        var name: String?
        var distance: String?
        var height: String?
        var tip: String?
    }
    var caption: String?
    var subject: String?
    var action: String?
    var setting: String?
    var mustKeep: [String]?
    var ideas: [RawIdea]?
}

enum SceneValidator {
    /// Vague words that say nothing about the photo. A caption with any of them is dropped.
    static let banned: Set<String> = [
        "object", "thing", "item", "detail", "person", "people", "scene", "image", "photo",
        "picture", "stuff", "subject",
    ]
    /// More words that make a caption generic ("Something on table", "Close-up shot", "View of
    /// room"). Captions only: idea names may say "close-up" or "view" ("Face close-up").
    static let bannedInCaptions: Set<String> = [
        "something", "someone", "shot", "view", "area", "background", "close-up", "closeup",
    ]

    static let maxCaptionChars = 40
    static let maxTipChars = 80
    static let maxFieldChars = 80

    /// The validated reading, or nil if it isn't usable (fewer than 3 good ideas, or all at one
    /// distance). A bad caption alone only drops the caption.
    static func validate(_ raw: RawSceneReading, source: SceneModel, ms: Int) -> SceneReading? {
        var ideas: [SceneReading.Idea] = []
        var names = Set<String>()
        for r in raw.ideas ?? [] {
            guard let idea = Self.idea(r) else { continue }
            let key = idea.name.lowercased()
            guard !names.contains(key) else { continue }
            names.insert(key)
            ideas.append(idea)
            if ideas.count == 4 { break }
        }
        guard ideas.count >= 3, Set(ideas.map(\.distance)).count >= 2 else { return nil }
        return SceneReading(
            caption: raw.caption.flatMap { Self.caption($0) },
            subject: Self.field(raw.subject),
            action: Self.field(raw.action),
            setting: Self.field(raw.setting),
            mustKeep: Self.mustKeep(raw.mustKeep ?? []),
            ideas: ideas,
            source: source,
            ms: ms)
    }

    /// 2–5 words, ≤ 40 characters, only letters, spaces, apostrophes and hyphens, no vague word.
    static func caption(_ s: String) -> String? {
        let t = tidy(s)
        let words = t.split(separator: " ").map(String.init)
        guard (2...5).contains(words.count), t.count <= maxCaptionChars, plainWords(t),
              !words.contains(where: isBannedInCaption) else { return nil }
        return capitalized(t)
    }

    /// An idea: 2–3 word name (plain words, no vague word), known distance, a tip ≤ 80 chars.
    static func idea(_ r: RawSceneReading.RawIdea) -> SceneReading.Idea? {
        guard let name = r.name.map(tidy), let tip = r.tip.map(tidy), !tip.isEmpty, tip.count <= maxTipChars,
              let d = r.distance.flatMap({ SceneReading.Distance(rawValue: $0.lowercased().trimmingCharacters(in: .whitespaces)) })
        else { return nil }
        let words = name.split(separator: " ").map(String.init)
        guard (2...3).contains(words.count), name.count <= 30, plainWords(name),
              !words.contains(where: isBanned) else { return nil }
        // Height is advice only: an unknown one becomes chest height (where a phone is held).
        let h = r.height.flatMap { SceneReading.Height(rawValue: $0.lowercased().trimmingCharacters(in: .whitespaces)) } ?? .chest
        return SceneReading.Idea(name: capitalized(name), distance: d, height: h, tip: capitalized(tip))
    }

    /// ≤ 4 items, each 1–3 words, no duplicates.
    static func mustKeep(_ items: [String]) -> [String] {
        var out: [String] = []
        for i in items {
            let t = tidy(i)
            let n = t.split(separator: " ").count
            guard (1...3).contains(n), t.count <= 30, !out.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) else { continue }
            out.append(t)
            if out.count == 4 { break }
        }
        return out
    }

    static func field(_ s: String?) -> String {
        guard let t = s.map(tidy), t.count <= maxFieldChars else { return "" }
        return t
    }

    static func isBanned(_ word: String) -> Bool { isListed(word, in: banned) }

    /// Banned anywhere, or one of the extra caption words.
    static func isBannedInCaption(_ word: String) -> Bool {
        isListed(word, in: banned) || isListed(word, in: bannedInCaptions)
    }

    static func isListed(_ word: String, in list: Set<String>) -> Bool {
        let w = word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "'-"))
        if list.contains(w) { return true }
        // Plurals ("things", "details", "photos").
        return w.hasSuffix("s") && list.contains(String(w.dropLast()))
    }

    static func plainWords(_ s: String) -> Bool {
        s.allSatisfy { $0.isLetter || $0 == " " || $0 == "'" || $0 == "’" || $0 == "-" }
    }

    /// Trims spaces, quotes and a closing full stop; collapses inner spaces.
    static func tidy(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"“”*.")))
        return t.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func capitalized(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
}
