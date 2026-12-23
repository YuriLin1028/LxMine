import AVFoundation
import Observation

@MainActor @Observable
final class Player: NSObject, AVAudioPlayerDelegate {
    #if os(macOS)
    let keys = AppKeys()
    #endif
    let sleep = SleepTimer()
    let radio = Radio()
    let disk: LibraryDisk
    let music: MusicService
    private var preparing: Task<Void,Never>?
    private var lyricTask: Task<Void,Never>?
    private var temporary: URL?
    private(set) var mediaSourceID:String?
    private(set) var formatLabel = ""
    var bannerID:String?
    var resolving = false
    private let importer: AudioImporter
    private var audio: AVAudioPlayer?
    private var route:EffectsRoute?
    var processingEffects:Bool { route != nil }
    private(set) var effects:Equalizer
    func editEffects(_ edit:(inout Equalizer)->Void) {
        var next = effects
        edit(&next)
        guard next != effects else { return }
        do {
            try FileManager.default.createDirectory(at:disk.root,withIntermediateDirectories:true)
            try JSONEncoder().encode(next).write(to:disk.root.appendingPathComponent("effects.json"),options:.atomic)
        } catch { message = "音效设置保存失败。"; return }
        effects = next
        if let route, next.enabled { route.apply(next); return }
        guard playing, (route != nil || next.enabled) else { return }
        tick()
        endRoute()
        start()
    }
    private func endRoute() {
        route?.stop()
        route = nil
        audio?.delegate = nil
        audio?.stop()
        audio = nil
    }
    private var readFailed = false
    private(set) var library = Library()
    private(set) var byID: [String: Song] = [:]
    private(set) var playing = false
    private(set) var busy = false
    var message: String?
    var elapsed = 0.0
    var detail = false
    var dialLocked = false
    var lines: [LyricLine] = []
    var lyricRevision = 0
    var liveTime: Double { route?.position ?? audio?.currentTime ?? elapsed }
    func playbackURL(_ song: Song) -> URL {
        if song.remote == nil { return disk.url(song) }
        return temporary ?? disk.offline(song)
    }
    func retain(_ songs:[Song]) {
        for song in songs where byID[song.id] == nil {
            byID[song.id] = song
            library.songs.append(song)
        }
    }
    func download(_ song: Song) {
        guard song.remote != nil, !music.downloads.contains(song.id), music.downloading.insert(song.id).inserted else { return }
        retain([song]); save()
        Task {
            defer { music.downloading.remove(song.id) }
            do {
                try await music.retrieve(song,destination:disk.offline(song))
                music.downloads.insert(song.id)
            } catch { message = music.scripts.isEmpty ? "请先在设置中导入你有权使用的音源。" : "下载失败，未取得可验证的完整音频。" }
        }
    }
    func removeDownload(_ song: Song) {
        do { try FileManager.default.removeItem(at:disk.offline(song)); music.downloads.remove(song.id) }
        catch { message = "无法移除下载文件。" }
    }
    func importLists(_ text: String, source: String) async {
        do {
            let result = try await Catalog.shared.call("import",["input":text,"source":source],seconds:120)
            let lists = (result as? [Fields]) ?? (result as? Fields).map { [$0] } ?? []
            var count = 0
            for row in lists {
                let songs = (row["songs"] as? [Fields] ?? []).compactMap(Song.online).unique()
                if songs.isEmpty { continue }
                retain(songs)
                let title = row["name"] as? String ?? "导入的歌单"
                var name = title, suffix = 2
                while library.lists.contains(where: { $0.name == name }) { name = title + " (" + String(suffix) + ")"; suffix += 1 }
                create(name,songs:songs.map(\.id)); count += 1
            }
            message = count > 0 ? "已导入 " + String(count) + " 个歌单" : "没有可导入的歌曲。"
        } catch { message = "无法读取歌单，请检查链接、平台或文件格式。" }
    }
    func mergePlaylists(_ rows:[Fields]) throws {
        guard rows.count <= 100 else { throw CatalogError.invalid }
        let checkpoint = library
        let index = byID
        do {
            for row in rows {
                guard let key = row["id"] as? String, !key.isEmpty, key.count <= 128,
                      let name = row["name"] as? String, let raw = row["songs"] as? [Fields],
                      raw.count <= 5000 else { throw CatalogError.invalid }
                let songs = raw.compactMap(Song.online).unique()
                retain(songs)
                if row["isFavorite"] as? Bool == true {
                    var known = Set(library.liked)
                    library.liked += songs.map(\.id).filter { known.insert($0).inserted }
                } else if let i = library.lists.firstIndex(where: { ($0.portableID ?? $0.id.uuidString) == key }) {
                    var known = Set(library.lists[i].ids)
                    library.lists[i].ids += songs.map(\.id).filter { known.insert($0).inserted }
                } else {
                    library.lists.append(Playlist(name:String(name.prefix(80)),ids:songs.map(\.id),portableID:key))
                }
            }
            guard save() else { throw CatalogError.invalid }
        } catch { library = checkpoint; byID = index; throw error }
    }

    func handoff(song:Song, queue:[Song], claim:() async throws -> Double) async throws {
        let previous = library.current
        let cached = music.downloads.contains(song.id)
        let file = cached ? disk.offline(song) : FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".audio")
        var committed = false
        defer { if !committed && !cached { try? FileManager.default.removeItem(at:file) } }
        if !cached { try await music.retrieve(song,destination:file) }
        let probe = try AVAudioPlayer(contentsOf:file)
        guard probe.prepareToPlay(), library.current == previous else { throw CatalogError.invalid }
        try Task.checkCancellation()
        let time = try await claim()
        guard library.current == previous else { throw CatalogError.cancelled }
        radio.leave(self)
        stop()
        let songs = queue.contains(where: { $0.id == song.id }) ? queue : [song] + queue
        retain(songs)
        library.select(song.id,from:songs.map(\.id))
        if !cached { temporary = file }
        elapsed = max(0,min(time,probe.duration-0.1))
        committed = true
        start()
    }
    func rename(_ id: UUID, _ input:String) {
        let name = input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty, !library.lists.contains(where: { $0.name == name && $0.id != id }),
              let index = library.lists.firstIndex(where: { $0.id == id }) else { message = "请输入不重复的歌单名称"; return }
        library.lists[index].name = name
        save()
    }
    func loadLyrics(_ song: Song) {
        let text = (try? String(contentsOf: disk.lyric(song.id), encoding:.utf8)) ?? ""
        lines = Lyrics.parse(text)
        lyricRevision += 1
        lyricTask?.cancel()
        guard song.remote != nil && lines.isEmpty else { return }
        lyricTask = Task {
            guard let assets = try? await Catalog.shared.call("song-assets",song.fields) as? Fields,
                  !Task.isCancelled, self.library.current == song.id else { return }
            var aux: [String] = []
            if !UserDefaults.standard.bool(forKey:"lx.hideTranslation") { aux.append(assets["tlyric"] as? String ?? "") }
            if UserDefaults.standard.bool(forKey:"lx.showRoma") { aux.append(assets["romalrc"] as? String ?? "") }
            self.lines = Lyrics.merged(assets["lyric"] as? String ?? "",aux)
            self.lyricRevision += 1
        }
    }
    var selected: Song? { library.current.flatMap { byID[$0] } }
    var duration: Double { route?.duration ?? audio?.duration ?? Double(selected?.durationMs ?? 0) / 1000 }

    init(root: URL = URL.applicationSupportDirectory.appendingPathComponent("LxMine/Local-v1")) {
        let disk = LibraryDisk(root: root)
        self.disk = disk
        effects = Equalizer.read(disk.root.appendingPathComponent("effects.json"))
        music = MusicService(disk)
        importer = AudioImporter(disk: disk)
        super.init()
        do {
            library = try disk.read()
            byID = Dictionary(uniqueKeysWithValues: library.songs.map { ($0.id, $0) })
            elapsed = min(max(library.position, 0), duration)
            if let selected { loadLyrics(selected) }
            if library.resume && selected != nil { start() }
        } catch {
            readFailed = true
            message = "无法读取本地曲库，已保留原有数据。请检查存储空间和文件权限。"
        }
    }

    @discardableResult
    func save() -> Bool {
        guard !readFailed else { message = "曲库读取失败，已停止写入。"; return false }
        SystemPlayback.shared.update()
        library.position = elapsed
        do { try disk.save(library); return true }
        catch { message = "无法保存本地曲库，请检查存储空间。"; return false }
    }

    func add(_ urls: [URL]) async {
        guard !busy && !readFailed else { return }
        busy = true
        defer { busy = false }
        let added = await importer.collect(urls, excluding: Set(byID.keys))
        for song in added.songs {
            byID[song.id] = song
            library.songs.append(song)
        }
        guard save() else { return }
        let count = added.songs.count
        if added.failed > 0 {
            message = "已添加 \(count) 首，\(added.failed) 个文件无法读取或格式不支持。"
        } else if count == 0 {
            message = added.duplicates > 0 ? "没有新增音频（可能已添加过）" : "未找到支持的音频文件"
        }
    }

    func remove(_ ids: Set<String>) {
        guard !readFailed, !busy else { return }
        let old = library
        let oldTime = elapsed
        let changing = library.current.map(ids.contains) ?? false
        library.remove(ids)
        if changing { elapsed = 0 }
        guard save() else { library = old; elapsed = oldTime; return }
        if changing { radio.leave(self); stop() }
        for id in ids {
            guard let song = byID.removeValue(forKey: id) else { continue }
            try? FileManager.default.removeItem(at: disk.url(song))
            try? FileManager.default.removeItem(at: disk.lyric(song.id))
            try? FileManager.default.removeItem(at: disk.artwork(song.id))
        }
    }

    func toggleLike(_ id: String) {
        if library.liked.contains(id) { library.liked.removeAll { $0 == id } }
        else if byID[id] != nil { library.liked.insert(id, at: 0) }
        save()
    }

    func create(_ name: String, songs: [String] = []) {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !library.lists.contains(where: { $0.name == title }) else {
            message = "请输入不重复的歌单名称"; return
        }
        library.lists.append(Playlist(name: title, ids: songs))
        save()
    }

    func edit(_ list: UUID, ids: [String], remove: Bool = false) {
        guard let i = library.lists.firstIndex(where: { $0.id == list }) else { return }
        if remove { let keys = Set(ids); library.lists[i].ids.removeAll { keys.contains($0) } }
        else {
            var known = Set(library.lists[i].ids)
            library.lists[i].ids += ids.filter { byID[$0] != nil && known.insert($0).inserted }
        }
        save()
    }

    func deleteList(_ list: UUID) { library.lists.removeAll { $0.id == list }; save() }
    func audioFailed() {
        pause()
        audio = nil
        message = "无法解码这首歌曲，请检查音频文件。"
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let active = self.audio, ObjectIdentifier(active) == id else { return }
            self.audioFailed()
        }
    }

    func sortQueue(_ order:SongOrder) {
        let sorted = order.sort(library.queue.compactMap { byID[$0] })
        library.queue = sorted.map(\.id)
        save()
    }
    func replace(_ old:Song, with song:Song, in playlist:UUID?) {
        guard old.id != song.id, song.remote != nil else { return }
        func swapped(_ ids:[String]) -> [String] {
            ids.filter { $0 != song.id }.map { $0 == old.id ? song.id : $0 }
        }
        if let playlist {
            guard let index = library.lists.firstIndex(where:{ $0.id == playlist && $0.ids.contains(old.id) }) else { return }
            retain([song])
            library.lists[index].ids = swapped(library.lists[index].ids)
        } else {
            guard library.queue.contains(old.id) else { return }
            retain([song])
            let queue = swapped(library.queue)
            if library.current == old.id {
                let active = playing || resolving
                let time = liveTime
                stop()
                library.select(song.id,from:queue)
                seek(time)
                if active { start() } else { loadLyrics(song) }
            } else {
                library.removeFromQueue([old.id])
                library.queue = queue
            }
        }
        save()
    }
    func setMode(_ mode: PlayMode) { library.mode = mode; save() }
    func setResume(_ resume: Bool) { library.resume = resume; save() }
    func setVolume(_ value: Float) { library.volume = value; audio?.volume = value; route?.node.volume = value }
    func playNext(_ id: String) {
        guard byID[id] != nil else { return }
        radio.leave(self)
        library.playNext(id)
        save()
    }
    func dequeue(_ id: String) {
        if id == library.current { radio.leave(self); stop() }
        library.removeFromQueue([id])
        save()
    }

    func play(_ song: Song, among songs: [Song], radioPosition:Double? = nil) {
        bannerID = nil
        if radioPosition == nil { radio.leave(self) }
        retain(songs)
        guard byID[song.id] != nil else { return }
        stop()
        library.select(song.id, from: songs.map(\.id))
        if let time = radioPosition { seek(time) }
        start()
    }

    func tick() {
        guard playing else { return }
        if let route { elapsed = route.position; return }
        guard let audio else { return }
        elapsed = duration > 0 ? min(duration, audio.currentTime) : audio.currentTime
    }
    func seek(_ seconds: Double) {
        elapsed = min(max(seconds, 0), max(0, duration - 0.01))
        audio?.currentTime = elapsed
        if let route,playing {
            do { try route.play(from:elapsed,volume:library.volume) }
            catch { audioFailed() }
        }
        SystemPlayback.shared.update()
    }

    func pause() {
        preparing?.cancel(); preparing = nil; resolving = false
        tick()
        audio?.pause()
        route?.stop(); route = nil
        playing = false
        save()
    }
    func toggle() { if playing || resolving { pause() } else { start() } }

    private func stop() {
        preparing?.cancel(); preparing = nil; resolving = false
        lyricTask?.cancel()
        lines = []; lyricRevision += 1
        endRoute()
        mediaSourceID = nil
        formatLabel = ""
        if let temporary { try? FileManager.default.removeItem(at:temporary); self.temporary = nil }
        playing = false
        elapsed = 0
    }

    private func start() {
        guard let song = selected else { return }
        if audio == nil { loadLyrics(song) }
        if song.remote != nil && audio == nil && temporary == nil && !music.downloads.contains(song.id) {
            resolving = true
            preparing = Task {
                let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".audio")
                do {
                    let source = try await music.retrieve(song,destination:target)
                    guard !Task.isCancelled, self.selected?.id == song.id else { try? FileManager.default.removeItem(at:target); return }
                    self.mediaSourceID = source
                    self.temporary = target
                    self.resolving = false
                    self.start()
                } catch {
                    guard !Task.isCancelled, self.selected?.id == song.id else { return }
                    self.resolving = false
                    self.message = self.music.scripts.filter(\.enabled).isEmpty ? "请在设置中导入或启用你有权使用的音源。" : "未找到可播放的完整音频，请检查音源和网络。"
                }
            }
            return
        }
        do {
            #if os(iOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback)
            try session.setActive(true)
            #endif
            if formatLabel.isEmpty { formatLabel = Self.format(playbackURL(song)) }
            if effects.enabled {
                do {
                    let next = try EffectsRoute(url:playbackURL(song),config:effects)
                    next.completed = { [weak self,weak next] in
                        guard let self,self.playing,self.route === next else { return }
                        self.step(1,natural:true)
                    }
                    try next.play(from:elapsed >= next.duration ? 0:elapsed,volume:library.volume)
                    audio?.delegate = nil
                    audio = nil
                    route = next
                    playing = true
                    library.recordPlayed()
                    save()
                    return
                } catch {
                    message = "当前音频或输出设备不支持所选音效，已用原声播放。"
                }
            }
            let player = try audio ?? AVAudioPlayer(contentsOf: playbackURL(song))
            player.delegate = self
            player.volume = library.volume
            player.currentTime = elapsed >= player.duration ? 0 : elapsed
            guard player.play() else { throw CocoaError(.fileReadUnknown) }
            audio = player
            playing = true
            library.recordPlayed()
            save()
        } catch {
            playing = false
            SystemPlayback.shared.update()
            message = "无法播放「\(song.name)」，请检查音频文件和当前输出设备。"
        }
    }

    static func format(_ url:URL) -> String {
        guard let file = try? AVAudioFile(forReading:url) else { return "" }
        let format = file.fileFormat.streamDescription.pointee
        let tags:[AudioFormatID:String] = [kAudioFormatFLAC:"FLAC",kAudioFormatMPEGLayer3:"MP3",kAudioFormatAppleLossless:"ALAC",kAudioFormatMPEG4AAC:"AAC",kAudioFormatLinearPCM:"PCM"]
        var text = [String]()
        if let type = tags[format.mFormatID] { text.append(type) }
        if format.mBitsPerChannel > 0 { text.append("\(format.mBitsPerChannel) bit") }
        if format.mSampleRate > 0 { text.append(String(format:"%g kHz",format.mSampleRate/1000)) }
        return text.joined(separator:" · ")
    }
    func step(_ direction: Int, natural: Bool = false) {
        if natural && sleep.minutes == -1 {
            sleep.schedule(0,player:self)
            pause()
            seek(0)
            save()
            return
        }
        if radio.active { radio.skip(self,direction:direction,natural:natural); return }
        stop()
        if library.advance(direction, natural: natural) { start() } else { save() }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let active = self.audio, self.playing, ObjectIdentifier(active) == id else { return }
            if flag { self.step(1, natural: true) }
            else { self.pause(); self.message = "播放中断，请检查音频文件。" }
        }
    }
}
