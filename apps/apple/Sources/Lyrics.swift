import Foundation

struct LyricWord: Codable, Equatable {
    var text: String
    var timeMs: Int
    var durationMs: Int
}
struct LyricLine: Codable, Equatable {
    var timeMs: Int
    var text: String
    var words: [LyricWord] = []
    var translation: String?
}

enum Lyrics {
    private static let stamps = #"\[(\d{1,3}):(\d\d)(?:[.:](\d{1,3}))?\]"#
    private static func matches(_ pattern: String, _ text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let s = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: s.length)).map { m in
            (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : s.substring(with: m.range(at: $0)) }
        }
    }
    private static func stamp(_ row: [String]) -> Int {
        let mins = Int(row[1]) ?? 0, seconds = Int(row[2]) ?? 0
        return mins * 60000 + seconds * 1000 + (Int((row[3] + "000").prefix(3)) ?? 0)
    }
    private static func number(_ value: String) -> Int { Int(Int32(value) ?? 0) }

    static func parse(_ raw: String) -> [LyricLine] {
        let offset = matches(#"(?i)\[offset:([+-]?\d+)\]"#, raw).first.map { number($0[1]) } ?? 0
        var lines: [LyricLine] = []
        for piece in raw.split(whereSeparator: \.isNewline) {
            let row = String(piece).trimmingCharacters(in: .whitespaces)
            let tags = matches(stamps, row)
            let lx = matches(#"^\[(\d+),(\d+)\](.*)$"#, row).first
            let body = lx?[3] ?? row.replacingOccurrences(of: stamps, with: "", options: .regularExpression)
            let times = lx.map { [number($0[1])] } ?? tags.map(stamp)
            guard let start = times.first, times.count <= 128 else { continue }
            var words: [LyricWord] = []
            if let first = body.first, first == "(" || (first == "<" && lx != nil) {
                for token in matches(#"([<(])(\d+),(\d+)(?:,\d+)?[>)]([^<(]*)"#, body) {
                    words.append(.init(text: token[4], timeMs: number(token[2]) + (token[1] == "<" ? start : 0), durationMs: number(token[3])))
                }
            }
            if words.isEmpty {
                for token in matches(#"([^()]+)\((\d+),(\d+)(?:,\d+)?\)"#,body) {
                    words.append(.init(text: token[1], timeMs: number(token[2]), durationMs: number(token[3])))
                }
            }
            if words.isEmpty {
                for token in matches(#"<(\d{1,3}):(\d\d)(?:[.:](\d{1,3}))?>([^<]*)"#, body) where !token[4].isEmpty {
                    words.append(.init(text: token[4], timeMs: stamp(token), durationMs: 0))
                }
            }
            let text = (words.isEmpty ? body : words.map(\.text).joined()).trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            for time in times {
                let shifted = words.map { LyricWord(text: $0.text, timeMs: $0.timeMs + time - start + offset, durationMs: $0.durationMs) }
                lines.append(.init(timeMs: time + offset, text: text, words: shifted))
            }
        }
        lines.sort { $0.timeMs < $1.timeMs }
        for i in lines.indices {
            var words = lines[i].words
            for j in words.indices where words[j].durationMs == 0 {
                let next = j+1 < words.count ? words[j+1].timeMs : (i+1 < lines.count ? lines[i+1].timeMs : words[j].timeMs + 1800)
                words[j].durationMs = max(0, next - words[j].timeMs)
            }
            lines[i].words = words
        }
        return lines
    }

    static func merged(_ base: String, _ aux: [String]) -> [LyricLine] {
        var result = parse(base)
        for track in aux where !track.isEmpty {
            let other = parse(track)
            var j = 0
            for i in result.indices where j < other.count {
                let t = result[i].timeMs
                while j + 1 < other.count && abs(other[j+1].timeMs - t) < abs(other[j].timeMs - t) { j += 1 }
                if abs(other[j].timeMs - t) < 450, other[j].text != result[i].text {
                    result[i].translation = [result[i].translation,other[j].text].compactMap { $0 }.joined(separator: "\n")
                    j += 1
                }
            }
        }
        return result
    }

    static func index(_ lines: [LyricLine], at ms: Int) -> Int? {
        var a = 0, b = lines.count
        while a < b {
            let mid = (a + b) / 2
            if lines[mid].timeMs <= ms { a = mid + 1 } else { b = mid }
        }
        return a > 0 ? a - 1 : nil
    }
}

extension LibraryDisk {
    func lyric(_ id: String) -> URL { root.appendingPathComponent(id + ".lrc") }
    func writeLyric(_ url: URL, id: String) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= 2_000_000, let text = String(data: data, encoding: .utf8),
              !Lyrics.parse(text).isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        try data.write(to: lyric(id), options: .atomic)
    }
}
