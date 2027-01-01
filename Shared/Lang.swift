import Foundation
import SwiftUI
#if canImport(WidgetKit)
import WidgetKit
#endif

/// App language. The code keeps its English text; `tr` swaps it for the chosen language using `<code>.lproj/Localizable.strings`.
/// First run follows the device; the choice made in the app is kept (and handed to the system for dates and standard buttons).
final class Lang: ObservableObject, @unchecked Sendable {
    static let all: [(code: String, name: String)] = [
        ("en", "English"), ("zh-Hans", "中文"), ("ja", "日本語"), ("es", "Español"), ("fr", "Français"), ("de", "Deutsch"), ("pt", "Português"),
        ("ru", "Русский"), ("ar", "العربية"), ("hi", "हिन्दी"), ("ta", "தமிழ்"), ("id", "Bahasa Indonesia"), ("ko", "한국어"),
    ]
    static let shared = Lang()

    /// The group folder of apps that have a widget, so the widget speaks the chosen language too.
    static let group: String? = (Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String).flatMap { $0.isEmpty ? nil : $0 }
    private static let key = "app.language"

    @Published private(set) var code: String
    private var words: LangDictionary?
    private let lock = NSLock()

    private init() {
        let saved = Self.store.string(forKey: Self.key) ?? UserDefaults.standard.string(forKey: Self.key)
        code = Self.known(saved) ?? Self.known(Bundle.main.preferredLocalizations.first) ?? "en"
        words = Self.load(code)
    }

    private static var store: UserDefaults { group.flatMap { UserDefaults(suiteName: $0) } ?? .standard }

    private static func known(_ c: String?) -> String? {
        guard let c else { return nil }
        return all.first { $0.code == c || $0.code.prefix(2) == c.prefix(2) }?.code
    }

    /// Dates and numbers: the chosen language with the device's region, Western digits in Arabic.
    static var locale: Locale {
        var c = Locale.Components(locale: .current)
        c.languageComponents = Locale.Language.Components(identifier: shared.code)
        if shared.code == "ar" { c.numberingSystem = Locale.NumberingSystem("latn") }
        return Locale(components: c)
    }

    /// The chosen language with a 12- or 24-hour clock, for time pickers.
    static func locale(use24h: Bool) -> Locale {
        var c = Locale.Components(locale: locale)
        c.hourCycle = use24h ? .zeroToTwentyThree : .oneToTwelve
        return Locale(components: c)
    }

    /// Weekday names, 1 = Monday.
    static func weekday(_ iso: Int, letter: Bool = false) -> String {
        var c = Calendar(identifier: .gregorian)
        c.locale = locale
        return (letter ? c.veryShortStandaloneWeekdaySymbols : c.shortStandaloneWeekdaySymbols)[iso % 7]
    }

    static var months: [String] {
        var c = Calendar(identifier: .gregorian)
        c.locale = locale
        return c.shortStandaloneMonthSymbols
    }

    var name: String { Self.all.first { $0.code == code }?.name ?? "English" }

    func set(_ new: String) {
        guard let c = Self.known(new), c != code else { return }
        let w = Self.load(c)
        lock.lock(); words = w; lock.unlock()
        UserDefaults.standard.set(c, forKey: Self.key)
        Self.store.set(c, forKey: Self.key)
        UserDefaults.standard.set([c], forKey: "AppleLanguages")
        code = c
        #if canImport(WidgetKit)
        if Self.group != nil { WidgetCenter.shared.reloadAllTimelines() }
        #endif
    }

    func translate(_ s: String) -> String {
        lock.lock(); let w = words; lock.unlock()
        return w?.translate(s) ?? s
    }

    private static func load(_ code: String) -> LangDictionary? {
        guard code != "en", let url = Bundle.main.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: code),
              let d = NSDictionary(contentsOf: url) as? [String: String] else { return nil }
        return LangDictionary(d)
    }
}

/// English text in the chosen language; text without a translation stays as it is.
func tr(_ s: String) -> String { Lang.shared.translate(s) }

/// English → another language: whole text first, then text with values ("{0} days left"), then the words around numbers.
final class LangDictionary: @unchecked Sendable {
    private struct Pattern { let lits: [String]; let word: String; let letters: Int; let to: String; let regex: NSRegularExpression }
    private let words: [String: String]
    private let lower: [String: String]
    private let patterns: [Pattern]
    private var cache: [String: String] = [:]
    private let lock = NSLock()

    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: [.dotMatchesLineSeparators]) }
    private static let hole = re("\\{\\d+\\}"), letters = re("[A-Za-z]{2}"), space = re("\\s+")
    private static let edge = re("^([^A-Za-z]*)(.*?)([^A-Za-z)]*)$")
    private static let dot = re("\\s*[·|•]\\s*"), separator = re("\\s*[·|•:/,]\\s*|\\s+[–—-]\\s+|\\d[\\d.,:%×x]*")
    private static let plural: Set<String> = ["", "s", "es", "ies", "y"]

    init(_ w: [String: String]) {
        words = w
        var low: [String: String] = [:], pats: [Pattern] = []
        for (k, v) in w {
            if !k.contains("{") { low[k.lowercased()] = v; continue }
            let lits = Self.split(k, Self.hole, keep: false)
            guard lits.count > 1 else { continue }
            let n = lits.reduce(0) { $0 + $1.unicodeScalars.filter { $0.isASCII && $0.properties.isAlphabetic }.count }
            guard n >= 2 else { continue }
            let rx = Self.re("^" + lits.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "(.*?)") + "$")
            pats.append(Pattern(lits: lits, word: lits.max { $0.count < $1.count }!.trimmingCharacters(in: .whitespacesAndNewlines), letters: n, to: v, regex: rx))
        }
        lower = low
        patterns = pats.sorted { ($0.letters, $1.to) > ($1.letters, $0.to) }
    }

    func translate(_ s: String) -> String {
        guard s.count <= 1500, Self.has(s, Self.letters) else { return s }
        lock.lock(); let hit = cache[s]; lock.unlock()
        if let hit { return hit }
        let n = Self.space.stringByReplacingMatches(in: s, range: Self.all(s), withTemplate: " ").trimmingCharacters(in: .whitespaces)
        var out = s
        // Several lines: as one text when it is known, else line by line.
        if s.contains("\n"), exact(n) == nil { out = s.components(separatedBy: "\n").map(translate).joined(separator: "\n") }
        if out == s, let r = find(n, 2) { out = Self.pad(s, r) }
        lock.lock(); if cache.count > 4000 { cache.removeAll() }; cache[s] = out; lock.unlock()
        return out
    }

    private func exact(_ s: String) -> String? {
        if let t = words[s] { return t }
        let m = Self.edge.firstMatch(in: s, range: Self.all(s)).map { Self.groups($0, s) }
        if let m, !m[1].isEmpty, m[1] != s, let t = words[m[1]] { return m[0] + t + m[2] }
        // Headings the app draws in capitals.
        if s.count > 2, s == s.uppercased() {
            if let t = lower[s.lowercased()] { return t.uppercased() }
            if let m, let t = lower[m[1].lowercased()] { return m[0] + t.uppercased() + m[2] }
        }
        return nil
    }

    private func find(_ s: String, _ depth: Int) -> String? {
        if let t = exact(s) { return t }
        for p in patterns where s.contains(p.word) {
            guard let m = p.regex.firstMatch(in: s, range: Self.all(s)) else { continue }
            let g = Self.groups(m, s)
            if g.contains(where: { Self.has($0, Self.dot) }) { continue } // pieces between dots come one by one below
            var out = "", at = p.to.startIndex
            for h in Self.hole.matches(in: p.to, range: Self.all(p.to)) {
                let r = Range(h.range, in: p.to)!
                out += p.to[at..<r.lowerBound]
                at = r.upperBound
                let i = Int(p.to[r].dropFirst().dropLast()) ?? 0
                guard i < g.count else { continue }
                let v = g[i]
                if p.lits[i].last?.isLetter == true, Self.plural.contains(v) { continue }
                out += depth > 0 && Self.has(v, Self.letters) ? (find(v.trimmingCharacters(in: .whitespaces), depth - 1).map { Self.pad(v, $0) } ?? v) : v
            }
            return out + p.to[at...]
        }
        // "5 left · Paused": each piece on its own; a name or a value in between stays.
        if depth > 0, Self.has(s, Self.dot) {
            var some = false
            let out = Self.split(s, Self.dot, keep: true).map { part -> String in
                guard Self.has(part, Self.letters), let t = find(part.trimmingCharacters(in: .whitespaces), depth - 1) else { return part }
                some = true
                return Self.pad(part, t)
            }
            if some { return out.joined() }
        }
        let parts = Self.split(s, Self.separator, keep: true)
        if parts.count < 2 { return nil }
        var known = false, out = ""
        for part in parts {
            guard part.unicodeScalars.contains(where: { $0.isASCII && $0.properties.isAlphabetic }) else { out += part; continue }
            guard let t = exact(part.trimmingCharacters(in: .whitespaces)) else { return nil }
            known = true
            out += Self.pad(part, t)
        }
        return known ? out : nil
    }

    // MARK: helpers

    private static func all(_ s: String) -> NSRange { NSRange(s.startIndex..., in: s) }
    private static func has(_ s: String, _ r: NSRegularExpression) -> Bool { r.firstMatch(in: s, range: all(s)) != nil }
    private static func groups(_ m: NSTextCheckingResult, _ s: String) -> [String] {
        (1..<max(m.numberOfRanges, 1)).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
    }
    /// The spaces around `s` put around `t`.
    private static func pad(_ s: String, _ t: String) -> String {
        String(s.prefix { $0.isWhitespace }) + t + String(s.reversed().prefix { $0.isWhitespace }.reversed())
    }
    private static func split(_ s: String, _ r: NSRegularExpression, keep: Bool) -> [String] {
        var out: [String] = [], at = s.startIndex
        for m in r.matches(in: s, range: all(s)) {
            let x = Range(m.range, in: s)!
            out.append(String(s[at..<x.lowerBound]))
            if keep { out.append(String(s[x])) }
            at = x.upperBound
        }
        return out + [String(s[at...])]
    }
}
