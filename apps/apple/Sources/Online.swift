import Foundation
import AVFoundation
import Observation

struct Card: Identifiable {
    let value: Fields
    var parts:[Fields] { value["parts"] as? [Fields] ?? [] }
    var title: String { value["name"] as? String ?? "" }
    var source: String { value["source"] as? String ?? "" }
    var kind: String { value["kind"] as? String ?? "" }
    var id: String { source + ":" + kind + ":" + String(describing:value["id"] ?? title) }
    var cover: String { value["cover"] as? String ?? "" }
}

extension Array where Element: Identifiable {
    func unique() -> [Element] {
        var ids = Set<Element.ID>()
        return filter { ids.insert($0.id).inserted }
    }
}

@MainActor @Observable final class Discovery {
    var songs = [Song]()
    var sections = [String:[Card]]()
    var loading = false
    var loaded = false
    var searchSongs = [Song]()
    var entities = [Card]()
    var searching = false
    var searchFailed = false
    private var generation = 0
    private var job: Task<Void,Never>?
    var opening = false
    var detail: Card?
    var tracks = [Song]()
    var categoryItems = [Card]()
    private var openingJob: Task<Void,Never>?
    var pending: [Fields]?
    var scrolling = false {
        didSet { if !scrolling, let pending { apply(pending) } }
    }

    func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        async let tx = home("tx")
        async let wy = home("wy")
        async let kg = home("kg")
        async let kw = home("kw")
        let data = await [tx,wy,kg,kw]
        if Task.isCancelled { return }
        if scrolling { pending = data } else { apply(data) }
    }
    private func home(_ source: String) async -> Fields {
        var data = (try? await Catalog.shared.call("home-lite",["source":source]) as? Fields) ?? [:]
        data["categories"] = (data["categories"] as? [Fields] ?? []).map { $0.merging(["source":source,"kind":"category"]) { _,b in b } }
        return data
    }
    static func charts(_ input:[Card]) -> [Card] {
        var output:[Card] = []
        var indices:[String:Int] = [:]
        for item in input {
            let concept = ["飙升","上升","新歌","热歌","原创"].first(where:item.title.contains)
            guard let concept else { output.append(item); continue }
            let label = (concept == "上升" ? "飙升" : concept) + "榜"
            if let i = indices[label] {
                var combined = output[i].value
                combined["parts"] = output[i].parts + [item.value]
                if output[i].cover.isEmpty { combined["cover"] = item.cover }
                output[i] = Card(value:combined)
            } else {
                indices[label] = output.count
                output.append(Card(value:["name":label,"id":"merged-"+label,"parts":[item.value],"cover":item.cover]))
            }
        }
        return output
    }
    private func apply(_ data:[Fields]) {
        pending = nil; loaded = true
        func weave(_ key: String) -> [Fields] {
            let sets = data.map { $0[key] as? [Fields] ?? [] }
            return (0..<(sets.map(\.count).max() ?? 0)).flatMap { n in sets.compactMap { $0.indices.contains(n) ? $0[n] : nil } }
        }
        let items = weave("newSongs").compactMap(Song.online).unique()
        if items.count > 0 && items.map(\.id) != songs.map(\.id) { songs = items }
        for key in ["recommend","charts","hot","categories"] {
            var rows = weave(key).map(Card.init).unique().filter { !$0.title.isEmpty }
            if key == "charts" { rows = Self.charts(rows) }
            if key == "categories" {
                let covers = (sections["recommend"] ?? []) + (sections["hot"] ?? [])
                rows = rows.map { row in
                    guard let match = covers.first(where:{ $0.title.contains(row.title) && !$0.cover.isEmpty }) else { return row }
                    var value = row.value; value["cover"] = match.cover
                    return Card(value:value)
                }
            }
            if !rows.isEmpty && sections[key]?.map(\.id) != rows.map(\.id) { sections[key] = rows }
        }
    }

    func cancelSearch() {
        generation += 1; job?.cancel(); searching = false; searchFailed = false
        searchSongs = []; entities = []
    }
    func search(_ query: String, source: String, kind: String) {
        cancelSearch()
        let q = query.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        let ticket = generation
        searching = true
        job = Task {
            let platforms = source == "all" ? Platform.publicIDs : [source]
            var active = Set(platforms)
            for page in 1...8 {
                if ticket != generation || active.isEmpty { break }
                let jobs = platforms.filter(active.contains).map { pid in
                    Task { @MainActor () -> (String, Fields?) in
                        let args:Fields = ["query":q,"type":kind,"source":pid,"limit":30,"page":page]
                        let result = try? await Catalog.shared.call(kind == "music" ? "searchMusic":"search",args,seconds:12) as? Fields
                        return (pid,result)
                    }
                }
                defer { for item in jobs { item.cancel() } }
                for item in jobs {
                    let (pid,response) = await withTaskCancellationHandler { await item.value } onCancel: { item.cancel() }
                    guard generation == ticket else { return }
                    guard let rows = response?["items"] as? [Fields], !rows.isEmpty else {
                        active.remove(pid)
                        if response == nil { searchFailed = true }
                        continue
                    }
                    let before = searchSongs.count + entities.count
                    if kind == "music" || kind == "lyric" {
                        let next = rows.compactMap { Song.online($0["song"] as? Fields ?? $0) }
                        searchSongs = (searchSongs + next).unique()
                    } else {
                        entities = (entities + rows.map(Card.init)).unique()
                    }
                    let total = response?["total"] as? Int ?? 0
                    if searchSongs.count + entities.count == before || response?["hasMore"] as? Bool == false ||
                        (total > 0 && page * 30 >= total) || (total == 0 && rows.count < 30) { active.remove(pid) }
                }
            }
            if generation == ticket { searching = false }
        }
    }
    func similar(_ song:Song,blocked:[String],excluded:[String]) {
        close()
        detail = Card(value:["kind":"similar","id":song.id,"name":"相似歌曲"])
        opening = true
        openingJob = Task {
            var fields = song.fields
            fields["name"] = song.name
            fields["singer"] = song.singer
            fields["excludeKeys"] = excluded
            fields["blockedArtists"] = blocked
            let response = try? await Catalog.shared.call("similar-songs",fields,seconds:45) as? Fields
            guard !Task.isCancelled else { return }
            tracks = (response?["items"] as? [Fields] ?? []).compactMap(Song.online).unique().filter { $0.matchKey != song.matchKey }
            opening = false
        }
    }
    func close() { openingJob?.cancel(); tracks = []; categoryItems = []; opening = false; detail = nil }
    func open(_ item: Card) {
        close(); detail = item; opening = true
        openingJob = Task {
            var fields = item.value
            if !item.parts.isEmpty {
                let tasks = item.parts.map { part in
                    Task { @MainActor () -> [Song] in
                        let data = try? await Catalog.shared.call("feed-tracks",part,seconds:50) as? Fields
                        let list = (data?["items"] as? [Fields] ?? []).compactMap(Song.online)
                        let cap = part["count"] as? Int ?? 0
                        return cap > 0 ? Array(list.prefix(cap)) : list
                    }
                }
                var sets:[[Song]] = []
                await withTaskCancellationHandler {
                    for task in tasks { sets.append(await task.value) }
                } onCancel: { for task in tasks { task.cancel() } }
                guard !Task.isCancelled else { return }
                tracks = (0..<(sets.map(\.count).max() ?? 0)).flatMap { i in sets.compactMap { $0.indices.contains(i) ? $0[i] : nil } }.unique()
                opening = false
                return
            }
            if item.kind == "category" {
                for page in 1...4 {
                    let args: Fields = ["source":item.source,"category":fields["id"] ?? "","type":"hot","page":page,"limit":20]
                    let res = try? await Catalog.shared.call("home-section",args) as? Fields
                    guard !Task.isCancelled else { return }
                    let rows = (res?["items"] as? [Fields] ?? []).map(Card.init)
                    let count = categoryItems.count
                    categoryItems = (categoryItems + rows).unique()
                    if count == categoryItems.count || rows.count < 20 { break }
                }
                opening = false
                return
            }
            let operation: String
            if ["artist","album","podcast"].contains(item.kind) {
                operation = "tracks"
                fields["all"] = true
                fields["limit"] = 50
            } else { operation = "feed-tracks" }
            let res = try? await Catalog.shared.call(operation,fields,seconds:90) as? Fields
            guard !Task.isCancelled else { return }
            tracks = (res?["items"] as? [Fields] ?? []).compactMap(Song.online).unique()
            opening = false
        }
    }
}

extension LibraryDisk {
    var scripts: URL { root.appendingPathComponent("user-scripts-v1.json") }
    var downloads: URL { root.appendingPathComponent("Downloads") }
    func offline(_ song: Song) -> URL { downloads.appendingPathComponent(song.id + ".audio") }
}

struct MediaSource:Sendable {
    let url:URL
    let sourceID:String?
}

@MainActor @Observable final class MusicService {
    var scripts: [ScriptSource] = []
    var downloading: Set<String> = []
    var downloads: Set<String> = []
    let disk: LibraryDisk
    init(_ disk: LibraryDisk) {
        self.disk = disk
        scripts = (try? JSONDecoder().decode([ScriptSource].self,from: Data(contentsOf:disk.scripts))) ?? []
        let files = (try? FileManager.default.contentsOfDirectory(at:disk.downloads,includingPropertiesForKeys:nil)) ?? []
        downloads = Set(files.filter { $0.pathExtension == "audio" }.map { $0.deletingPathExtension().lastPathComponent })
    }
    func change(_ next: [ScriptSource]) throws {
        try FileManager.default.createDirectory(at:disk.root,withIntermediateDirectories:true)
        try JSONEncoder().encode(next).write(to:disk.scripts,options:.atomic)
        scripts = next
        Catalog.sources.reset()
    }
    func refreshCapabilities(_ script:ScriptSource) async throws {
        guard script.enabled, let result = try await Catalog.sources.call("capabilities",script.info,seconds:12) as? [String:[String]],
              let i = scripts.firstIndex(where:{ $0.id == script.id && $0.enabled }) else { throw CatalogError.invalid }
        let values = ScriptSource.supported(result)
        guard !values.isEmpty else { throw CatalogError.missing }
        var list = scripts
        list[i].capabilities = values
        try change(list)
    }

    func preference(_ id:String,platform:String,quality:String) throws {
        var next = scripts
        guard let i = next.firstIndex(where:{ $0.id == id && $0.enabled }),
              next[i].capabilities?[platform]?.contains(quality) == true else { throw CatalogError.invalid }
        var prefs = next[i].qualityPrefs ?? [:]
        prefs[platform] = quality
        next[i].qualityPrefs = prefs
        try change(next)
    }
    private func resolve(_ song:Song, enabled:[ScriptSource], rejected:[String]) async throws -> MediaSource {
        let current = active?.id
        let groups = Dictionary(grouping:enabled) { $0.quality(song.source ?? "") }
        return try await withThrowingTaskGroup(of:MediaSource?.self) { group in
            for (quality,items) in groups {
                group.addTask { @MainActor in
                    let args:Fields = ["sources":items.map(\.info),"activeId":items.first(where:{ $0.id == current })?.id ?? items[0].id,"song":song.fields,
                        "quality":quality,"raceAll":true,"excludeUrls":rejected,"forceResolve":true]
                    guard let result = try? await Catalog.sources.call("race-music-url",args,seconds:35) as? Fields,
                          let address = result["url"] as? String, !rejected.contains(address),
                          let url = URL(string:address), PublicTransport.allowed(url) else { return nil }
                    let id = result["sourceId"] as? String
                    return MediaSource(url:url,sourceID:items.first(where:{ $0.id == id })?.id)
                }
            }
            for try await result in group {
                if let result { group.cancelAll(); return result }
            }
            throw CatalogError.missing
        }
    }

    @discardableResult func retrieve(_ song: Song, destination: URL) async throws -> String? {
        let enabled = scripts.filter(\.enabled)
        guard !enabled.isEmpty else { throw CatalogError.noSource }
        var rejected: [String] = []
        for _ in 0..<3 {
            try Task.checkCancellation()
            let resolved = try await resolve(song,enabled:enabled,rejected:rejected)
            let url = resolved.url
            rejected.append(url.absoluteString)
            do {
                let (tmp, response) = try await PublicTransport.shared.session.download(from:url)
                defer { try? FileManager.default.removeItem(at:tmp) }
                try Task.checkCancellation()
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { continue }
                let audio = try AVAudioPlayer(contentsOf:tmp)
                let expected = Double(song.durationMs) / 1000
                if audio.duration <= 0 || (expected > 30 && audio.duration + max(4,expected * 0.04) < expected) { continue }
                let fm = FileManager.default
                try fm.createDirectory(at:destination.deletingLastPathComponent(),withIntermediateDirectories:true)
                try fm.moveItem(at:tmp,to:destination)
                return resolved.sourceID
            } catch { if Task.isCancelled { throw CancellationError() } }
        }
        throw CatalogError.missing
    }
}
