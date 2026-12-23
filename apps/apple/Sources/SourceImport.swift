import SwiftUI

struct SourceImport {
    static let maxBytes = 8 * 1024 * 1024
    var additions = [ScriptSource]()
    var skipped = 0
    var errors = [String]()
    private var seen = Set<String>()
    init(existing:[ScriptSource]) {
        seen = Set(existing.map { Self.clean($0.script) })
    }
    private static func clean(_ s:String) -> String { s.first == "\u{FEFF}" ? String(s.dropFirst()):s }
    mutating func read(_ url:URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let file = url.lastPathComponent
        do {
            let size = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize
            guard let size,size <= Self.maxBytes else { errors.append("\(file)：音源文件超过 8 MB"); return }
            let reader = try FileHandle(forReadingFrom:url)
            defer { try? reader.close() }
            let data = try reader.read(upToCount:Self.maxBytes+1) ?? Data()
            guard size == data.count else { errors.append("\(file)：文件未能完整读取"); return }
            guard let text = String(data:data,encoding:.utf8) else { errors.append("\(file)：请选择 UTF-8 文件"); return }
            add(file,text)
        } catch { errors.append("\(file)：无法读取文件") }
    }
    mutating func add(_ file:String,_ raw:String) {
        let text = Self.clean(raw)
        guard text.utf8.count <= Self.maxBytes else { errors.append("\(file)：音源文件超过 8 MB"); return }
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { errors.append("\(file)：文件内容为空"); return }
        guard text.hasPrefix("/*"), let end = text.range(of:"*/"),end.lowerBound > text.index(text.startIndex,offsetBy:2)
        else { errors.append("\(file)：缺少 LX 音源头部信息注释"); return }
        guard seen.insert(text).inserted else { skipped += 1; return }
        let head = text[..<end.lowerBound]
        func field(_ key:String) -> String? {
            for line in head.split(whereSeparator:\.isNewline) {
                let entry = line.trimmingCharacters(in:CharacterSet.whitespaces.union(CharacterSet(charactersIn:"*/")))
                let parts = entry.split(maxSplits:1,whereSeparator:\.isWhitespace)
                if parts.count == 2,parts[0] == "@"+key {
                    return String(parts[1]).trimmingCharacters(in:.whitespaces)
                }
            }
            return nil
        }
        additions.append(ScriptSource(id:hashID(Data(text.utf8)),name:field("name") ?? "自定义音源",script:text,
                                      version:field("version"),author:field("author"),description:field("description"),homepage:field("homepage")))
    }
    var report:String {
        (["已导入 \(additions.count) 个音源，跳过 \(skipped) 个重复，\(errors.count) 个失败"]+errors).joined(separator:"\n")
    }
}

extension MusicService {
    var active:ScriptSource? { scripts.first { $0.enabled && $0.selected == true } ?? scripts.first(where:\.enabled) }
    func activate(_ item:ScriptSource) throws {
        var next = scripts
        for i in next.indices {
            next[i].selected = next[i].id == item.id
            if next[i].selected == true { next[i].enabled = true }
        }
        try change(next)
    }
    func importScripts(_ urls:[URL]) async throws -> String {
        let current = scripts
        let incoming = await Task.detached(priority:.userInitiated) {
            var batch = SourceImport(existing:current)
            for url in urls.prefix(500) { batch.read(url) }
            if urls.count > 500 { batch.errors.append("一次最多选择 500 个文件") }
            return batch
        }.value
        var batch = incoming
        let known = Set(scripts.map(\.id))
        batch.additions.removeAll { known.contains($0.id) }
        batch.skipped += incoming.additions.count-batch.additions.count
        if !batch.additions.isEmpty { try change(scripts+batch.additions) }
        return batch.report
    }
    func paste(_ text:String) throws -> String? {
        var batch = SourceImport(existing:scripts)
        batch.add("粘贴脚本",text)
        guard !batch.additions.isEmpty else { return batch.errors.first ?? "该音源已添加" }
        var next = scripts
        for i in next.indices { next[i].selected = false }
        next += batch.additions
        next[next.count-1].selected = true
        try change(next)
        return nil
    }
}

@MainActor func chooseSources(_ files:FileSelection,_ player:Player,accepted:@escaping ()->Void = {}) {
    files.pick(.sources) { urls in
        accepted()
        Task {
            do { player.message = try await player.music.importScripts(urls) }
            catch { player.message = "无法保存音源，请检查存储空间。" }
        }
    }
}

struct SourcesView:View {
    @Environment(Player.self) private var player
    @Environment(FileSelection.self) private var files
    @Environment(\.openMusicPanel) private var present
    @Environment(\.colorScheme) private var scheme
    private func activate(_ item:ScriptSource) {
        do { try player.music.activate(item) }
        catch { player.message = "无法保存音源，请检查存储空间。" }
    }
    @ViewBuilder private func menu(_ item:ScriptSource) -> some View {
        Button("启用此音源") { activate(item) }
        Button("移除音源",role:.destructive) {
            do { try player.music.change(player.music.scripts.filter { $0.id != item.id }) }
            catch { player.message = "无法移除音源，请检查存储空间。" }
        }
    }
    private func action(_ title:String,_ call:@escaping ()->Void) -> some View {
        Button(action:call) {
            Text(title).font(.system(size:16)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth:.infinity,minHeight:44).contentShape(Capsule())
        }.buttonStyle(.plain).surface(Capsule(),interactive:true)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:12) {
                action("批量导入音源") { chooseSources(files,player) }.accessibilityIdentifier("source-import-file")
                action("粘贴脚本") { present(.source) }.accessibilityIdentifier("source-import-text")
            }.glassGroup().padding(.horizontal,12).padding(.vertical,16)
            VStack(spacing:0) {
                ForEach(player.music.scripts) { item in
                    let chosen = player.music.active?.id == item.id
                    HStack(spacing:12) {
                        Button { activate(item) } label: {
                            HStack(spacing:12) {
                                Circle().strokeBorder(chosen ? scheme.accent:scheme.muted,lineWidth:chosen ? 6:1.5)
                                    .frame(width:20,height:20)
                                VStack(alignment:.leading,spacing:5) {
                                    Text(item.name).font(.system(size:16))
                                    Text(chosen ? "当前使用":item.version ?? "自定义音源").font(.system(size:12)).foregroundStyle(scheme.muted)
                                }.lineLimit(1)
                                Spacer()
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Menu { menu(item) } label: { Artwork("ic_more",22) }
                            .menuIndicator(.hidden).compactMenu().fixedSize().accessibilityLabel("音源操作")
                    }.padding(16).contextMenu { menu(item) }
                }
            }.background(.primary.opacity(0.05),in:.rect(cornerRadius:20))
            Text("播放使用你启用的音源，公共搜索无需登录。").font(.system(size:12))
                .foregroundStyle(scheme.muted).padding(.top,10).padding(.leading,4)
        }
    }
}

struct PasteSource:View {
    @Environment(Player.self) private var player
    @Environment(FileSelection.self) private var files
    @State private var draft = ""
    @State private var error:String?
    let close:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:18) {
            HStack(spacing:12) {
                Text("添加音源").font(.system(size:20,weight:.bold))
                Spacer()
                Button("取消",action:close).foregroundStyle(.secondary)
                Button("添加") {
                    do { error = try player.music.paste(draft); if error == nil { close() } }
                    catch { self.error = "无法保存音源，请检查存储空间。" }
                }.disabled(draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }.buttonStyle(.borderless)
            if let error { Text(error).font(.system(size:13)).foregroundStyle(.red) }
            Text("粘贴 LX 音源脚本，或一次选择多个 .js / .txt 文件。").foregroundStyle(.secondary).font(.system(size:14))
            TextEditor(text:$draft).font(.system(size:15)).scrollContentBackground(.hidden)
                .padding(10).frame(minHeight:60,idealHeight:180,maxHeight:180)
                .background(.primary.opacity(0.05),in:.rect(cornerRadius:12))
                .overlay(alignment:.topLeading) {
                    if draft.isEmpty { Text("在这里粘贴…").foregroundStyle(.secondary).padding(14).allowsHitTesting(false) }
                }
            Button("批量导入音源") { chooseSources(files,player,accepted:close) }.roundSourceAction()
        }.padding(4)
    }
}

extension View {
    @ViewBuilder func roundSourceAction() -> some View {
        if #available(macOS 26,iOS 26,*) { buttonStyle(.glass) }
        else { buttonStyle(.bordered) }
    }
}
