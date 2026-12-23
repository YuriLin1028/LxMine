import Foundation
import AVFoundation

@main struct Check {
    enum Failure: Error { case failed(String) }
    static func check(_ ok: Bool, _ label: String) throws {
        if !ok { print("FAIL",label); throw Failure.failed(label) }
        print("PASS",label)
    }

    @MainActor static func main() async throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let src = tmp.appendingPathComponent("input")
        let dir = tmp.appendingPathComponent("library")
        try fm.createDirectory(at: src, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
        for n in 1...3 {
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100 * AVAudioFrameCount(n))!
            buffer.frameLength = buffer.frameCapacity
            buffer.floatChannelData![0].initialize(repeating: 0, count: Int(buffer.frameLength))
            let file = try AVAudioFile(forWriting: src.appendingPathComponent("测试\(n).wav"), settings: format.settings)
            try file.write(from: buffer)
        }
        let original = src.appendingPathComponent("测试1.wav")
        try fm.copyItem(at: original, to: src.appendingPathComponent("重复.wav"))
        try Data("非音频".utf8).write(to: src.appendingPathComponent("bad.wav"))
        let player = Player(root: dir)
        await player.add([src])
        let tracks = player.library.songs.sorted { $0.durationMs < $1.durationMs }
        try check(tracks.count == 3 && player.message?.contains("1 个文件") == true,"扫描、去重、跳过坏文件")
        try check(tracks.map(\.durationMs) == [1000,2000,3000],"实际音频时长")
        await player.add([original])
        try check(player.library.songs.count == 3 && player.message?.contains("没有新增") == true,"再次导入不重复")
        player.message = nil
        let ids = tracks.map(\.id)
        var lib = player.library
        lib.select(ids[0], from: ids)
        lib.mode = .single
        try check(lib.advance(1,natural:true) && lib.current == ids[0],"单曲循环自然结束")
        try check(lib.advance(1) && lib.current == ids[1],"手动下一首跳过单曲循环")
        lib.mode = .ordered
        _ = lib.advance(1)
        try check(!lib.advance(1,natural:true) && lib.current == ids[2],"顺序播放末尾停止")
        lib.mode = .shuffle
        lib.select(ids[0], from: ids)
        for _ in 0..<30 {
            var round = Set<String>()
            for _ in 0..<ids.count {
                round.insert(lib.current!)
                _ = lib.advance(1)
            }
            guard round.count == 3 else { throw Failure.failed("随机播放重复") }
        }
        try check(true,"随机播放连续 30 轮不重复")
        let prev = lib.current!
        _ = lib.advance(1)
        _ = lib.advance(-1)
        try check(lib.current == prev,"随机播放后退")
        lib.playNext(ids.first(where: { $0 != prev })!)
        let next = lib.queue[lib.queue.firstIndex(of: prev)! + 1]
        try check(lib.advance(1) && lib.current == next && lib.queue.count == 3,"下一首优先且去重")
        player.toggleLike(ids[0])
        player.create("本地歌单",songs: [ids[0]])
        player.edit(player.library.lists[0].id, ids: ids)
        try check(player.library.lists[0].ids == ids,"歌单追加去重")
        player.playNext(ids[0])
        player.seek(0.52)
        player.save()
        let restored = Player(root: dir)
        try check(!restored.playing && restored.selected == tracks[0] && restored.elapsed == 0.52,"重启恢复歌曲与进度并暂停")
        try check(restored.library.liked == [ids[0]] && restored.library.lists[0].ids == ids,"收藏与歌单持久化")
        restored.remove([ids[0]])
        try check(fm.fileExists(atPath: original.path) && !fm.fileExists(atPath: restored.disk.url(tracks[0]).path),"只删除沙箱副本")
        try check(restored.library.queue.isEmpty && restored.library.current == nil && restored.library.liked.isEmpty &&
            restored.library.lists[0].ids == Array(ids.dropFirst()),"删除后清理引用")
        if CommandLine.arguments.contains("--play") {
            restored.play(tracks[2], among: Array(tracks.dropFirst()))
            try await Task.sleep(for: .milliseconds(550))
            restored.tick()
            try check(restored.playing && restored.elapsed > 0,"AVAudioPlayer 静音播放时钟")
            restored.pause()
            restored.seek(1.2)
            restored.toggle()
            try await Task.sleep(for: .milliseconds(200))
            restored.pause()
            try check(restored.elapsed >= 1.2 && restored.library.recent == [ids[2]],"暂停、定位、继续与最近播放去重")
            restored.seek(0.25)
            restored.editEffects { $0.choose(AudioPreset.all.first { $0.id == "live" }!) }
            restored.toggle()
            try await Task.sleep(for:.milliseconds(450))
            restored.tick()
            try check(restored.processingEffects && restored.playing && restored.elapsed > 0.3,"音效引擎静音播放、环绕与音乐厅混响")
            restored.editEffects { $0.adjust(0,20) }
            restored.seek(1.15)
            try await Task.sleep(for:.milliseconds(240))
            restored.tick()
            try check(restored.elapsed >= 1.15 && restored.effects.bands[0] == 12 && restored.effects.preset == "custom","音效播放期间定位与均衡器限幅")
            restored.editEffects { $0.choose(AudioPreset.all[0]) }
            try check(!restored.processingEffects && restored.playing && restored.elapsed >= 1.15 && restored.effects.custom[0] == 12,"切回原声保留播放进度和自定义均衡")
            restored.pause()
        }
        let timed = Lyrics.parse("[offset:-100]\n[00:01.25][00:05.2]重复\n[00:03.000]中间")
        try check(timed.map(\.timeMs) == [1150,2900,5100], "歌词偏移、重复时间与排序")
        try check(Lyrics.index(timed,at:1149) == nil && Lyrics.index(timed,at:2900) == 1,"歌词定位边界")
        let enhanced = Lyrics.parse("[00:01]<00:01.00>星<00:01.25>河")
        try check(enhanced.first?.words.first?.durationMs == 250 && enhanced.first?.text == "星河","增强逐字 LRC")
        let lx = Lyrics.parse("[1000,400]<0,200,0>星<200,200,0>河")
        try check(lx == Lyrics.parse("[1000,400]星(1000,200)河(1200,200)") && lx.first?.words.last?.timeMs == 1200,"LX 相对时间与逐字绝对时间")
        let merged = Lyrics.merged("[00:01]星河\n[00:02]夜",["[00:01.1]Galaxy\n[00:03]Night","[00:01]xing he"])
        try check(merged.first?.translation == "Galaxy\nxing he" && merged.last?.translation == nil,"翻译和罗马音对齐，忽略超窗文本")
        let charts = Discovery.charts(["飙升榜","上升榜","原创榜","华语榜"].map { Card(value:["name":$0]) })
        try check(charts.count == 3 && charts.first?.parts.count == 2,"同概念榜单合并")
        try check(SyncFormat.endpoint(" 172.16.1.12:51001 ")?.path == "/lxlia-sync","局域网直连地址")
        try check(["192.168.1.255:1","10.0.0.1:0","172.32.1.1:1234","127.0.0.1:8080","example.com:123","10.0.0.1:65536"].allSatisfy { SyncFormat.endpoint($0) == nil },"拒绝非局域网地址与无效端口")
        let remote:Fields = ["source":"wy","id":"7","name":"星河","durationMs":120000,"privateNote":"仅本地"]
        let list:Fields = ["name":"另一台设备","id":"remote","songs":[remote,remote]]
        let fav:Fields = ["name":"我的收藏","id":"favorites","isFavorite":true,"songs":[remote]]
        try restored.mergePlaylists([list,fav])
        try restored.mergePlaylists([list,fav])
        let song = Song.online(remote)!
        try check(restored.library.liked == [song.id] && restored.library.lists.count == 2 && restored.library.lists.last?.ids == [song.id],"歌单与收藏重复同步不重复添加")
        let mixed = Playlist(name:"混合",ids:[ids[1],song.id])
        let sent = SyncFormat.portable(mixed,favorite:false,byID:restored.byID)["songs"] as? [Fields]
        try check(sent?.count == 1 && sent?.first?["privateNote"] == nil && sent?.first?["source"] as? String == "wy","同步排除本机音频与额外字段")
        let another:Fields = ["name":"回滚","id":"invalid","songs":[["name":"夜","source":"tx","id":"9"]]]
        let before = restored.byID.count
        do { try restored.mergePlaylists([another,[:]]); throw Failure.failed("无效同步") } catch CatalogError.invalid {}
        try check(restored.byID.count == before && restored.library.lists.count == 2,"同步出错回滚曲库与索引")
        restored.remove(Set(CollectionPage.local.songs(restored).map(\.id)))
        let clean = Player(root:dir)
        try check(clean.byID.count == 1 && clean.library.liked == [song.id] && clean.byID[song.id]?.source == "wy","清空本地音乐保留在线收藏与元数据")
        let capabilities = ScriptSource.supported(["wy":["flac","studio","128k","flac"],"tx":["320k"],"unknown":["flac"]])
        var script = ScriptSource(id:"first",name:"A",script:"",capabilities:capabilities)
        script.qualityPrefs = ["wy":"flac","tx":"flac"]
        let second = ScriptSource(id:"other",name:"B",script:"",capabilities:capabilities)
        try check(capabilities.count == 2 && script.quality("wy") == "flac" && script.quality("tx") == "320k" && second.quality("wy") == "128k","音源与平台音质隔离，忽略未声明的档位")
        let other = Song.online(["source":"tx","id":"7","name":"夜","durationMs":120000])!
        clean.retain([other])
        clean.playNext(song.id)
        clean.playNext(other.id)
        clean.seek(8)
        clean.sortQueue(.name)
        try check(clean.selected?.id == song.id && clean.elapsed == 8 && clean.library.queue.count == 2,"队列排序保留当前曲目和进度")
        clean.replace(song,with:other,in:clean.library.lists.last!.id)
        try check(clean.library.lists.last?.ids == [other.id] && clean.selected?.id == song.id && clean.library.liked == [song.id],"歌单切换平台不影响收藏和播放队列")
        clean.replace(song,with:other,in:nil)
        try check(clean.library.queue == [other.id] && clean.elapsed == 8 && !clean.playing,"队列切换平台去重并保留暂停进度")
        try check(PublicTransport.allowed(URL(string:"https://music.163.com/")!) && !PublicTransport.allowed(URL(string:"http://music.163.com/")!) && !PublicTransport.allowed(URL(string:"https://127.0.0.1/")!),"公开目录传输限制")
        var turn = Rotation()
        turn.sample(.pi - 0.03); turn.sample(-.pi + 0.04)
        try check(abs(turn.angle - 0.07) < 0.001 && turn.direction == 0,"转盘跨越正负半圈边界不误切歌")
        turn.sample(-.pi + 0.8)
        try check(turn.direction == 1,"转盘累计到阈值才切歌")
        try check(turn.steps == 3 && turn.position(from:10,duration:100)==16,"转盘每 12 度移动 2 秒")
        let firstVersion = Song.online(["source":"wy","id":"11","name":"晴天 (Live)","singer":"歌手甲、歌手乙"])!
        let secondVersion = Song.online(["source":"tx","id":"123","name":"晴 天","singer":"歌手甲"])!
        let radio = Radio()
        radio.dislikes = [firstVersion.matchKey]
        radio.artists = []
        try check(!radio.allowed(secondVersion),"不感兴趣按主歌手和歌名跨平台生效")
        radio.dislikes = []; radio.artists = ["歌手乙"]
        try check(!radio.allowed(firstVersion) && radio.allowed(secondVersion),"屏蔽合唱歌手不误伤其他歌手独唱")
        try check(AudioPreset.all.count == 16 && AudioPreset.all.allSatisfy({ $0.bands.count == 5 }),"16 个原版音效档位和五段频率")
        let suite = "LxMineTest-"+UUID().uuidString
        let settings = UserDefaults(suiteName:suite)!
        defer { settings.removePersistentDomain(forName:suite) }
        let keyMap = AppKeys(defaults:settings)
        keyMap.editing = "playPause"
        keyMap.assign("Alt+Up")
        try check(keyMap.conflict != nil && keyMap.key(AppAction.all[0]) == "Space","自定义快捷键冲突不覆盖原值")
        keyMap.assign("Cmd+P")
        try check(AppKeys(defaults:settings).key(AppAction.all[0]) == "Cmd+P","自定义快捷键本机持久化")
        keyMap.reset()
        try check(keyMap.key(AppAction.all[0]) == "Space","恢复默认快捷键")
        let customTiles = TileSettings(order:["__local__","__local__","deleted"],shapes:[:])
        try check(customTiles.resolved([.favorites,.recent,.local],seed:42) == [.local,.favorites,.recent],"手动排序跳过旧键和重复项，新歌单追加")
        try check(TileSettings.next(11,"大",columns:2) == 21 && TileSettings.next(21,"变形",columns:2) == 12 && TileSettings.next(21,"缩",columns:4) == 11,"DIY 缩放和同面积变形")
        let portrait = Mosaic.frames(2,width:370,seed:0,shapes:[41,32])
        try check(portrait[0].width == 370 && portrait[1].width == 370 && !portrait[0].intersects(portrait[1]),"四栏自定义形状切回窄屏无越界")
        var travel = DockTravel()
        try check(travel.drag(.init(width:0,height:-36)) == nil && travel.drag(.init(width:0,height:-37)) == true,
                  "上滑超过 36 点折叠")
        try check(travel.drag(.init(width:0,height:-12)) == nil && travel.drag(.init(width:0,height:1)) == false,
                  "同一次拖动反向重新累计并展开")
        travel = DockTravel()
        try check(travel.drag(.init(width:150,height:68)) == nil,"横向滑卡不折叠")
        try check(travel.wheel(.init(width:0,height:-38),precise:true,at:1) == true &&
                  travel.wheel(.init(width:0,height:58),precise:true,at:1.1,momentum:true) == nil &&
                  travel.wheel(.init(width:0,height:40),precise:true,at:1.3,begin:true) == false,"触控板可折叠和展开，惯性不改变底栏")
        try check(travel.wheel(.init(width:0,height:-3),precise:false,at:2) == true &&
                  travel.wheel(.init(width:0,height:3),precise:false,at:2.1) == false,"滚轮双向切栏")
        try check(travel.wheel(.init(width:0,height:24),precise:true,at:3) == nil &&
                  travel.wheel(.init(width:0,height:9),precise:true,at:3.4) == nil,"停顿后不累计上次位移")
        let sourceA = tmp.appendingPathComponent("demo.js")
        let sourceB = tmp.appendingPathComponent("other.txt")
        let sourceC = tmp.appendingPathComponent("invalid.txt")
        let firstScript = "/*\n * @name 本地验证\n * @version 1.0\n */\n"
        try Data(("\u{FEFF}"+firstScript).utf8).write(to:sourceA)
        try Data(firstScript.utf8).write(to:sourceB)
        try Data("测试".utf8).write(to:sourceC)
        let report = try await clean.music.importScripts([sourceA,sourceB,sourceC])
        try check(report.hasPrefix("已导入 1 个音源，跳过 1 个重复，1 个失败") &&
                  clean.music.active?.name == "本地验证" && clean.music.active?.version == "1.0","JS 和 TXT 导入，去 BOM、重复和无效项")
        let warning = try clean.music.paste("无效脚本")
        try check(warning != nil && clean.music.scripts.count == 1,"错误脚本不覆盖历史")
        _ = try clean.music.paste("/* @name 手动导入 */")
        try check(clean.music.active?.name == "手动导入" && clean.music.scripts.count == 2,"粘贴后激活并保留已导入项目")
        try clean.music.activate(clean.music.scripts[0])
        let restoredSources = MusicService(clean.disk)
        try check(restoredSources.active?.name == "本地验证" && restoredSources.scripts.filter(\.enabled).count == 2,"重新打开保留选中音源和并发候选")
        let sites = Platform.allCases.filter { $0.officialPage != nil }
        try check(Platform.allCases.map(\.id) == ["lm","hw","tx","wy","kg","kw"] && sites.map(\.id) == ["tx","wy","kg","kw"] && sites.allSatisfy { $0.officialPage?.scheme == "https" },"曲库与公开版网页入口")
        try check(Set(sites.compactMap(\.webPartition)).count == 4 && Platform.lm.webPartition == nil && Platform.hw.webPartition == nil,"公开版四个独立站点分区")
        let accounts = PlatformAccounts { _ in fatalError("离线平台不得创建站点分区") }
        accounts.confirm(.hw,true)
        await accounts.signOut(.hw)
        try check(!accounts.confirmed.contains(.hw) && Platform.hw.unavailableReason == "未安装华为音乐接入模块","缺少模块时禁止登录与会话写入")
        let windows = DockMetrics(size:.init(width:980,height:700),secondary:false,detail:false,compact:false,layout:.windows)
        try check(windows.navX == 26 && windows.navWidth == 272 && windows.barX == 314 && windows.barWidth == 640 && windows.bottom == 30,"Windows 980 窗口两栏与截图的四边对齐")
        let compactWindow = DockMetrics(size:.init(width:390,height:720),secondary:false,detail:false,compact:true,layout:.windows)
        try check(compactWindow.navWidth == 54 && compactWindow.barX == 90 && compactWindow.barWidth == 276 && compactWindow.bottom == 23,"Windows 折叠球与播放栏")
        let half = DockTransition(0.5)
        try check(half.between(342,54) == 198 && half.slotCenter(0,expanded:342,ball:54) == 36.375 && DockTransition(1).slotCenter(3,expanded:342,ball:54) == 27,"导航四个图标向同一个折叠球连续收拢")
        let press = PlaybackPress(size:.init(width:342,height:44),translation:.zero)
        let moved = PlaybackPress(size:.init(width:342,height:44),translation:.init(width:120,height:0))
        let idle = PlaybackPress(size:.init(width:342,height:44),translation:nil)
        try check(press.scale == .init(width:1.03,height:1.03) && moved.offset.width > 0 && moved.scale.width > 1.03 && idle.scale.width == 1,"播放栏整体按压、拖动和松开")
        let desktop = DockMetrics(size:.init(width:960,height:720),secondary:false,detail:false,compact:false,layout:.harmony)
        try check(desktop.navX == 16 && desktop.navWidth == 264 && desktop.barX == 424 && desktop.barWidth == 520 && desktop.height == 56 && desktop.cover == 42,"鸿蒙宽窗导航在左，播放条在右")
        let phone = DockMetrics(size:.init(width:390,height:844),secondary:false,detail:false,compact:false,layout:.harmony)
        try check(phone.barX == 24 && phone.navX == 24 && phone.barWidth == 342 && phone.navY == 48 && phone.height == 110 && phone.cover == 32,"竖屏双栏位置和尺寸")
        let folded = DockMetrics(size:.init(width:390,height:844),secondary:false,detail:false,compact:true,layout:.harmony)
        try check(folded.navWidth == 56 && folded.barX == 90 && folded.barWidth == 276 && folded.height == 56,"上滑折叠后导航球与播放条")
        func hit(_ start:CGFloat,_ dx:CGFloat,_ dy:CGFloat) -> NavigationTouch {
            var touch = NavigationTouch()
            touch.update(start:start,delta:.init(width:dx,height:dy),velocity:0,width:desktop.navWidth)
            return touch
        }
        try check([0,68,132,196,264].map { hit(CGFloat($0),0,0).destination } == [.home,.roam,.library,.settings,.settings],"内框按四等分和左右各 4 点内缩命中")
        try check(hit(67,10,0).destination == .home && hit(36,12,10).destination == nil,"导航短按与纵向拖动不误切页")
        try check(hit(36,96,0).position == 1.5 && hit(36,96,0).destination == .library && hit(36,450,0).destination == .settings && hit(260,-420,0).destination == .home,"水球跟随触点位移、四舍五入落位和边界钳制")
        var cancelled = hit(36,0,32)
        cancelled.update(start:36,delta:.init(width:130,height:34),velocity:0,width:264)
        try check(cancelled.destination == nil && cancelled.cancelled,"纵向取消后本次手势不可再触发切页")
        try check(NavigationTouch.slot(264) == 64 && NavigationTouch.slot(342) == 83.5,"桌面与窄屏内框宽度")
        var returning = hit(36,460,0)
        returning.update(start:36,delta:.init(width:396,height:0),velocity:-1920,width:264)
        try check(returning.destination == .library && returning.position == 2,"水球拖出最右边界后反向一格立即返回曲库")
        try check(abs(returning.speed+1) < 0.001 && abs(returning.offset) <= 4,"按导航三格行程归一化速度，面板位移上限 4 点")
        let pad = DockMetrics(size:.init(width:1024,height:1366),secondary:false,detail:false,compact:false,layout:.harmony)
        let landscape = DockMetrics(size:.init(width:1366,height:1024),secondary:false,detail:false,compact:false,layout:.harmony)
        try check(!pad.split && pad.barWidth == 700 && landscape.split && landscape.barWidth == 620,"平板横竖屏分栏阈值")
        let detail = DockMetrics(size:desktop.size,secondary:false,detail:true,compact:false,layout:.harmony)
        try check(detail.centered && detail.barX == 100 && detail.barWidth == 760 && detail.height == 90,"播放详情居中隐藏导航")
        let tiles:[CollectionPage] = [.favorites,.recent,.local,.downloads,.queue]
        try check(Mosaic.order(tiles,seed:207) == Mosaic.order(tiles,seed:207) && Set(Mosaic.order(tiles,seed:207)) == Set(tiles),"曲库拼贴种子与卡片完整性")
        for w in [350.0,619,620,960] {
            for count in [3,4,5,8,25,100] {
                for seed in 1...10 {
                    let cells = Mosaic.frames(count,width:w,seed:seed)
                    guard cells.count == count && cells.enumerated().allSatisfy({ n,rect in
                        rect.minX >= 0 && rect.maxX <= w+0.001 && rect.width > 0 && rect.height > 0 &&
                            !cells.prefix(n).contains(where: { $0.intersects(rect) })
                    }) else { throw Failure.failed("曲库拼贴越界或重叠") }
                }
            }
        }
        try check(true,"曲库拼贴两栏和四栏 240 组尺寸不重叠")
        clean.sleep.schedule(10,player:clean)
        clean.sleep.schedule(-1,player:clean)
        let timerSong = clean.selected?.id
        clean.step(1,natural:true)
        try check(clean.sleep.minutes == 0 && clean.selected?.id == timerSong && !clean.playing && clean.elapsed == 0,"本首播完只暂停一次，不自动切歌")
        clean.sleep.schedule(30,player:clean)
        clean.sleep.expire(clean)
        try check(clean.sleep.minutes == 0 && !clean.playing,"定时关闭按已选时长到期，暂停态不留下一次触发")
        let broken = Data("invalid".utf8)
        try broken.write(to: restored.disk.state)
        let invalid = Player(root: dir)
        let unchanged = try Data(contentsOf: invalid.disk.state)
        try check(!invalid.save() && unchanged == broken && (try? Data(contentsOf: invalid.disk.state)) == broken,"损坏存档禁止覆盖")
    }
}
