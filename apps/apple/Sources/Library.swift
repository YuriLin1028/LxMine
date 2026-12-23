import Foundation

struct Song: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let singer: String
    let albumName: String
    let durationMs: Int
    let ext: String
    var remote: Data? = nil
    var source: String? = nil
    var coverURL: String? = nil
    var filename: String { "\(id).\(ext)" }
    func matches(_ query: String) -> Bool {
        query.isEmpty || [name, singer, albumName].contains { $0.localizedStandardContains(query) }
    }
}

struct Playlist: Codable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var ids: [String] = []
    var portableID: String? = nil
}

enum PlayMode: String, Codable, CaseIterable {
    case loop = "列表循环", single = "单曲循环", shuffle = "随机播放", ordered = "顺序播放"
    var icon: String {
        switch self {
        case .loop: "ic_repeat"
        case .single: "ic_repeat_one"
        case .shuffle: "ic_shuffle"
        case .ordered: "ic_order_seq"
        }
    }
}

struct Library: Codable, Sendable {
    var songs: [Song] = []
    var liked: [String] = []
    var recent: [String] = []
    var lists: [Playlist] = []
    var queue: [String] = []
    var current: String?
    var mode = PlayMode.loop
    var volume: Float = 1
    var position = 0.0
    var resume = false
    private var shuffled: Set<String> = []
    private var history: [String] = []
    private var priority: String?

    mutating func select(_ id: String, from ids: [String]? = nil) {
        if let ids {
            queue = ids
            shuffled = []
            history = []
        }
        if !queue.contains(id) { queue.append(id) }
        current = id
        position = 0
        priority = nil
        shuffled.insert(id)
    }

    mutating func playNext(_ id: String) {
        guard id != current else { return }
        queue.removeAll { $0 == id }
        guard let current, let i = queue.firstIndex(of: current) else {
            select(id, from: [id])
            return
        }
        queue.insert(id, at: i + 1)
        priority = id
    }

    func neighbor(_ step: Int, natural: Bool = false) -> String? {
        guard let current, let i = queue.firstIndex(of: current) else { return queue.first }
        if natural && mode == .single { return current }
        if step > 0, let priority, queue.contains(priority) { return priority }
        if mode == .shuffle && queue.count > 1 {
            if step < 0, let previous = history.last { return previous }
            let remaining = queue.filter { !shuffled.contains($0) }
            return (remaining.isEmpty ? queue.filter { $0 != current } : remaining).randomElement()
        }
        if natural && mode == .ordered && i == queue.count - 1 { return nil }
        return queue[(i + step + queue.count) % queue.count]
    }

    mutating func advance(_ step: Int, natural: Bool = false) -> Bool {
        guard let id = neighbor(step, natural: natural) else { position = 0; return false }
        if mode == .shuffle, let current {
            if step > 0 {
                history = Array((history + [current]).suffix(200))
                if shuffled.isSuperset(of: queue) { shuffled = [] }
            } else { _ = history.popLast() }
        }
        select(id)
        return true
    }

    mutating func recordPlayed() {
        guard let current, recent.first != current else { return }
        recent.removeAll { $0 == current }
        recent.insert(current, at: 0)
    }

    mutating func removeFromQueue(_ ids: Set<String>) {
        let replacement = current.flatMap { queue.firstIndex(of: $0) }.flatMap { i in
            queue.dropFirst(i + 1).first { !ids.contains($0) }
        }
        queue.removeAll { ids.contains($0) }
        history.removeAll { ids.contains($0) }
        shuffled.subtract(ids)
        if let priority, ids.contains(priority) { self.priority = nil }
        if let current, ids.contains(current) {
            self.current = replacement ?? queue.first
            position = 0
        }
    }

    mutating func remove(_ ids: Set<String>) {
        removeFromQueue(ids)
        songs.removeAll { ids.contains($0.id) }
        liked.removeAll { ids.contains($0) }
        recent.removeAll { ids.contains($0) }
        for i in lists.indices { lists[i].ids.removeAll { ids.contains($0) } }
    }
}

struct LibraryDisk: Sendable {
    let root: URL
    var state: URL { root.appendingPathComponent("library-v1.json") }
    func url(_ song: Song) -> URL { root.appendingPathComponent(song.filename) }
    func artwork(_ id: String) -> URL { root.appendingPathComponent(id + ".jpg") }

    func read() throws -> Library {
        guard FileManager.default.fileExists(atPath: state.path) else { return Library() }
        let lib = try JSONDecoder().decode(Library.self, from: Data(contentsOf: state))
        let ids = Set(lib.songs.map(\.id))
        guard ids.count == lib.songs.count, ids.isSuperset(of: lib.queue),
              lib.songs.allSatisfy({ $0.id.count == 64 && $0.id.allSatisfy(\.isHexDigit)
                  && !$0.ext.isEmpty && $0.ext.allSatisfy({ $0.isLetter || $0.isNumber }) })
        else { throw CocoaError(.fileReadCorruptFile) }
        return lib
    }

    func save(_ lib: Library) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(lib).write(to: state, options: .atomic)
    }
}
