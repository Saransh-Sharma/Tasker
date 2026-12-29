import Foundation

/// English text as words only: "5h 20m" is "five hours twenty", "$20" is
/// "twenty dollars". The bundled voice misreads digits and signs ("3:00 PM"
/// came out as "three zero zero"), so none of them may reach it.
enum SpokenWords {
    private static let small = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
        "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"
    ]
    private static let tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
    private static let ordinals = [
        "", "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh",
        "twelfth", "thirteenth", "fourteenth", "fifteenth", "sixteenth", "seventeenth", "eighteenth", "nineteenth",
        "twentieth", "twenty first", "twenty second", "twenty third", "twenty fourth", "twenty fifth", "twenty sixth",
        "twenty seventh", "twenty eighth", "twenty ninth", "thirtieth", "thirty first"
    ]
    private static let weekdays = [
        "", "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"
    ]
    private static let money = [
        "$": ("dollar", "dollars"), "€": ("euro", "euros"), "£": ("pound", "pounds"),
        "₹": ("rupee", "rupees"), "¥": ("yen", "yen")
    ]

    // MARK: Numbers

    static func number(_ value: Int) -> String {
        func parts(_ size: Int, _ name: String) -> String {
            let rest = value % size
            return "\(number(value / size)) \(name)" + (rest == 0 ? "" : " \(number(rest))")
        }
        switch value {
        case ..<0: return "minus \(number(-value))"
        case ..<20: return small[value]
        case ..<100: return value % 10 == 0 ? tens[value / 10] : "\(tens[value / 10]) \(small[value % 10])"
        case ..<1_000: return parts(100, "hundred")
        case ..<1_000_000: return parts(1_000, "thousand")
        default: return parts(1_000_000, "million")
        }
    }

    static func count(_ value: Int, _ one: String, _ many: String) -> String {
        "\(number(value)) \(value == 1 ? one : many)"
    }

    /// A run of digits in a title: a year as a year, a phone number or "007"
    /// digit by digit.
    private static func run(_ digits: String) -> String {
        guard digits.count <= 6, digits.count == 1 || digits.hasPrefix("0") == false, let value = Int(digits) else {
            return eachDigit(digits)
        }
        guard digits.count == 4, (1_900...2_099).contains(value), (2_000...2_009).contains(value) == false else {
            return number(value)
        }
        let rest = value % 100
        return number(value / 100) + (rest == 0 ? " hundred" : rest < 10 ? " oh \(number(rest))" : " \(number(rest))")
    }

    private static func eachDigit(_ digits: String) -> String {
        digits.compactMap(\.wholeNumberValue).map { small[$0 % 10] }.joined(separator: " ")
    }

    private static func whole(_ digits: String) -> String {
        let plain = digits.replacingOccurrences(of: ",", with: "")
        return plain.count <= 9 ? Int(plain).map(number) ?? eachDigit(plain) : eachDigit(plain)
    }

    private static func ordinal(_ value: Int) -> String? {
        switch value {
        case 1...31: ordinals[value]
        case 32...99: value % 10 == 0 ? "\(tens[value / 10].dropLast())ieth" : "\(tens[value / 10]) \(ordinals[value % 10])"
        default: nil
        }
    }

    // MARK: Days

    /// "Tuesday" within a week of `today`, then "Friday the second".
    static func day(_ date: Date, today: Date, calendar: Calendar) -> String {
        let weekday = weekdays[calendar.component(.weekday, from: date)]
        let away = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: today), to: calendar.startOfDay(for: date)
        ).day ?? 0
        return abs(away) < 7 ? weekday : "\(weekday) the \(ordinals[calendar.component(.day, from: date)])"
    }

    // MARK: Text

    /// An app-made fact: words, with "·" and line breaks as the end of a
    /// sentence.
    static func text(_ fact: String, clock: SpokenClock) -> String {
        fact.components(separatedBy: CharacterSet(charactersIn: "·").union(.newlines))
            .map { plain($0, clock: clock) }
            .filter { $0.isEmpty == false }
            .map(capitalised)
            .joined(separator: ". ")
    }

    /// Sentence case: the first letter only.
    static func capitalised(_ text: String) -> String { text.prefix(1).capitalized + text.dropFirst() }

    /// Digits and signs as words; everything else as written.
    static func plain(_ source: String, clock: SpokenClock) -> String {
        // "3-5pm" is a range; "555-1234" is not.
        let end = #"\d{1,2}(?::\d{2})?(?:\s?[ap]m)?"#
        var text = replacing(#"(?<![\d\-–—])(\#(end))\s*[-–—]\s*(?=\#(end)(?![\d\-–—/]))"#, in: source) { groups in
            groups[1].map { "\($0) to " }
        }
        text = amounts(in: text)
        text = times(in: text, clock: clock)
        text = durations(in: text)
        return numbers(in: signs(in: text)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacingOccurrences(of: #"\s+([,.;:!?)])"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "( ", with: "(")
    }

    /// "$20", "$1,200.50", "$5k", "20 €".
    private static func amounts(in text: String) -> String {
        let value = #"(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d{1,2})(?!\d))?"#
        func say(_ sign: String?, _ digits: String?, _ part: String?, _ scale: String?) -> String? {
            guard let digits, let names = sign.flatMap({ money[$0] }) else { return nil }
            let amount = whole(digits)
            if let scale {
                let word = ["k": "thousand", "m": "million", "bn": "billion"][scale.lowercased()] ?? ""
                return "\(amount)\(part.map { " point \(eachDigit($0))" } ?? "") \(word) \(names.1) "
            }
            let cents = part.flatMap { Int($0.count == 1 ? $0 + "0" : $0) } ?? 0
            return "\(amount) \(digits == "1" ? names.0 : names.1)" + (cents == 0 ? " " : " \(number(cents)) ")
        }
        let leading = replacing(#"([$€£¥₹])\s?\#(value)(?:(k|m|bn)(?![\p{L}\d]))?"#, in: text) { groups in
            say(groups[1], groups[2], groups[3], groups[4])
        }
        return replacing(#"(?<![\p{L}\d.,])\#(value)\s?([$€£¥₹])"#, in: leading) { groups in
            say(groups[3], groups[1], groups[2], nil)
        }
    }

    /// "9:00 AM", "3pm" and "15:00", in the person's own clock.
    private static func times(in text: String, clock: SpokenClock) -> String {
        let named = replacing(
            #"(?<![\p{L}\d.:])(\d{1,2})(?::(\d{2}))?[\s\p{Z}]*([ap])(?:m(?![\p{L}\d])|\.m\.)"#, in: text
        ) { groups in
            guard let hour = groups[1].flatMap(Int.init), (1...12).contains(hour) else { return nil }
            let isEvening = groups[3]?.lowercased() == "p"
            return clock.words(hour: hour % 12 + (isEvening ? 12 : 0), minute: groups[2].flatMap(Int.init) ?? 0)
        }
        return replacing(#"(?<![\d:.])([01]?\d|2[0-3]):([0-5]\d)(?![\d:])"#, in: named) { groups in
            guard let hour = groups[1].flatMap(Int.init), let minute = groups[2].flatMap(Int.init) else { return nil }
            return clock.words(hour: hour, minute: minute)
        }
    }

    /// "5h 20m", "5 hr, 20 min", "1h30", "1.5h" and "45m". A capital H or M
    /// alone is not a unit.
    private static func durations(in text: String) -> String {
        let hours = replacing(
            #"(?<![\p{L}\d.,])(\d{1,3})(?:\.(\d{1,2}))?\s*(?:hours?|hrs?|(?-i:h))(?!\p{L})(?:(?:,?\s*(\d{1,2})\s*(?:minutes?|mins?|(?-i:m))(?!\p{L}))|(\d{2})(?!\d))?"#,
            in: text
        ) { groups in
            guard let hours = groups[1].flatMap(Int.init) else { return nil }
            let rest = (groups[3] ?? groups[4]).flatMap(Int.init).flatMap { $0 > 0 ? " \(number($0))" : nil } ?? ""
            guard let part = groups[2] else { return count(hours, "hour", "hours") + rest }
            if part == "5" { return (hours == 0 ? "half an hour" : "\(number(hours)) and a half hours") + rest }
            return "\(number(hours)) point \(eachDigit(part)) hours" + rest
        }
        return replacing(#"(?<![\p{L}\d.,])(\d{1,3})\s*(?:minutes?|mins?|(?-i:m))(?![\p{L}\d])"#, in: hours) { groups in
            groups[1].flatMap(Int.init).map { count($0, "minute", "minutes") }
        }
    }

    private static func signs(in text: String) -> String {
        var text = text
        for (pattern, word) in [
            (#"(?<![\p{L}\d])w/o(?!\p{L})"#, "without"), (#"(?<![\p{L}\d])w/"#, "with "),
            (#"\s*&\s*"#, " and "), (#"\s*%"#, " percent "), (#"\s*\+\s*"#, " plus "),
            (#"#\s?(?=\d)"#, " number "), (#"[#/$€£¥₹]"#, " "),
            // What is left between digits is a date or a phone number.
            (#"(?<=\d)[-–—:](?=\d)"#, " "),
            // "12-day", "COVID-19".
            (#"(?<=\d)-(?=\p{L})|(?<=\p{L})-(?=\d)"#, " ")
        ] {
            text = text.replacingOccurrences(of: pattern, with: word, options: .regularExpression)
        }
        return text
    }

    /// Whatever digits are left: "2nd", "Q3", "v2.1", "1,250", "2026".
    private static func numbers(in text: String) -> String {
        var text = replacing(#"(?<![\p{L}\d.,])(\d{1,2})(?:st|nd|rd|th)(?!\p{L})"#, in: text) { groups in
            groups[1].flatMap(Int.init).flatMap(ordinal)
        }
        text = text.replacingOccurrences(
            of: #"(?<=\p{L})(?=\d)|(?<=\d)(?=\p{L})"#, with: " ", options: .regularExpression
        )
        text = replacing(#"\d{1,3}(?:,\d{3})+(?!\d)"#, in: text) { groups in groups[0].map(whole) }
        return replacing(#"\d+(?:\.\d+)*"#, in: text) { groups in
            guard let parts = groups[0]?.split(separator: ".").map(String.init), let first = parts.first else { return nil }
            // "2.75" says each digit; "2.10.3" is a version.
            let rest = parts.count == 2 ? [eachDigit(parts[1])] : parts.dropFirst().map(run)
            return ([run(first)] + rest).joined(separator: " point ")
        }
    }

    /// Replaces each match with what `word` makes of its groups; `nil` keeps it.
    private static func replacing(_ pattern: String, in text: String, with word: ([String?]) -> String?) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
        var result = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            let groups = (0..<match.numberOfRanges).map { index in
                Range(match.range(at: index), in: text).map { String(text[$0]) }
            }
            guard let range = Range(match.range, in: result), let spoken = word(groups) else { continue }
            result.replaceSubrange(range, with: spoken)
        }
        return result
    }
}

/// Clock times in the person's own 12 or 24 hour setting.
struct SpokenClock: Equatable, Sendable {
    let uses24Hour: Bool
    let calendar: Calendar
    /// Words that two different times in this briefing share: nine in the
    /// morning and nine in the evening. Only those say which.
    private(set) var ambiguous: Set<String> = []

    init(uses24Hour: Bool, calendar: Calendar, times: [Date] = []) {
        self.uses24Hour = uses24Hour
        self.calendar = calendar
        let spoken = Set(times.map { minuteOfDay($0) }).map { bare(hour: $0 / 60, minute: $0 % 60) }
        ambiguous = Set(Dictionary(grouping: spoken) { $0 }.filter { $0.value.count > 1 }.keys)
    }

    func words(_ date: Date) -> String {
        let minute = minuteOfDay(date)
        return words(hour: minute / 60, minute: minute % 60)
    }

    func words(hour: Int, minute: Int) -> String {
        let time = bare(hour: hour, minute: minute)
        guard ambiguous.contains(time) else { return time }
        return time + (hour < 12 ? " in the morning" : hour < 17 ? " in the afternoon" : " in the evening")
    }

    private func minuteOfDay(_ date: Date) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// "nine", "nine oh five", "two twenty", "noon"; "fourteen hundred" by a
    /// 24 hour clock.
    private func bare(hour: Int, minute: Int) -> String {
        if minute == 0, hour % 12 == 0 { return hour == 12 ? "noon" : "midnight" }
        let spokenHour = uses24Hour ? hour : (hour % 12 == 0 ? 12 : hour % 12)
        let name = SpokenWords.number(spokenHour)
        switch minute {
        case 0: return spokenHour > 12 ? "\(name) hundred" : name
        case 1..<10: return "\(name) oh \(SpokenWords.number(minute))"
        default: return "\(name) \(SpokenWords.number(minute))"
        }
    }
}

/// A title without what cannot be read aloud: emoji, markdown and links.
/// `SpokenWords.plain` then writes out its digits and signs.
enum SpokenTitle {
    static func text(_ title: String) -> String {
        var text = title
        for (pattern, kept) in [
            (#"!?\[([^\]]*)\]\([^)]*\)"#, "$1"),
            (#"(?:https?://|www\.)[^\s)]+"#, ""),
            (#"(?m)^\s*(?:#{1,6}\s+|>\s+|[-*+]\s+(?:\[[ xX]\]\s+)?)"#, ""),
            (#"(\*\*|__|~~|`{1,3})(\S(?:.*?\S)?)\1"#, "$2"),
            (#"(?<![\w*])\*(\S(?:.*?\S)?)\*(?![\w*])"#, "$1"),
            (#"(?<!\w)_(\S(?:.*?\S)?)_(?!\w)"#, "$1"),
            (#"\(\s*\)"#, ""),
            (#"\s*(?:·|\R)\s*"#, ", ")
        ] {
            text = text.replacingOccurrences(of: pattern, with: kept, options: .regularExpression)
        }
        text = String(text.filter { isEmoji($0) == false })
        text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // What a dropped link leaves behind: "Read:".
        return text.trimmingCharacters(in: CharacterSet(charactersIn: " ,:;-–—"))
    }

    /// Letters from outside the Latin script, which the bundled voice cannot say.
    static func hasOtherScript(_ text: String) -> Bool {
        text.range(of: #"[\p{L}&&[^\p{Script=Latin}]]"#, options: .regularExpression) != nil
    }

    private static func isEmoji(_ character: Character) -> Bool {
        let scalars = character.unicodeScalars
        guard let first = scalars.first, first.properties.isEmoji else {
            return scalars.contains { $0.properties.isEmojiPresentation }
        }
        // "3", "#" and "©" count as emoji too, unless a selector draws them as one.
        return first.properties.isEmojiPresentation || first.value >= 0x2190
            || scalars.contains { $0.value == 0xFE0F || $0.value == 0x20E3 }
    }
}
