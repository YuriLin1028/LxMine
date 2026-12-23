import SwiftUI

private struct RelatedMusicKey:EnvironmentKey {
    static let defaultValue:(Song,String)->Void = { _,_ in }
}
extension EnvironmentValues {
    var relatedMusic:(Song,String)->Void {
        get { self[RelatedMusicKey.self] }
        set { self[RelatedMusicKey.self] = newValue }
    }
}

struct TrackQuality:View {
    @Environment(Player.self) private var player
    @Environment(\.colorScheme) private var scheme
    let song:Song
    private var current:ScriptSource? {
        if let source = player.mediaSourceID {
            return player.music.scripts.first { $0.enabled && $0.id == source }
        }
        return player.music.active
    }
    var body:some View {
        let pid = song.source ?? ""
        let cached = player.music.downloads.contains(song.id) && player.mediaSourceID == nil
        let label = song.remote == nil ? "本地音频":cached ? "已下载":current?.name ?? "未添加音源"
        HStack(spacing:10) {
            Artwork("ic_music",20).padding(.trailing,4)
            VStack(alignment:.leading,spacing:3) {
                Text("音质").font(.system(size:15,weight:.medium))
                Text(label + (player.formatLabel.isEmpty ? "":" · "+player.formatLabel))
                    .font(.system(size:11)).foregroundStyle(scheme.muted).lineLimit(2)
            }.frame(maxWidth:.infinity,alignment:.leading)
            if let source = current, song.remote != nil,!cached {
                Ball(icon:"refresh",title:"刷新音质") {
                    Task {
                        do { try await player.music.refreshCapabilities(source) }
                        catch { player.message = "无法读取该音源声明的音质，请检查音源和网络。" }
                    }
                }
                if let levels = source.capabilities?[pid],!levels.isEmpty {
                    Menu {
                        Picker("音质",selection:Binding(get:{source.quality(pid)},set:{ value in
                            do { try player.music.preference(source.id,platform:pid,quality:value) }
                            catch { player.message = "无法保存音质，请刷新当前音源。" }
                        })) {
                            ForEach(levels,id:\.self) { Text(ScriptSource.labels[$0] ?? $0).tag($0) }
                        }
                    } label: {
                        Text(ScriptSource.labels[source.quality(pid)] ?? source.quality(pid))
                            .font(.system(size:12)).padding(.horizontal,14).frame(height:36)
                    }.menuIndicator(.hidden).compactMenu().fixedSize().surface(Capsule(),interactive:true)
                }
            }
        }.padding(.horizontal,14).padding(.vertical,10)
    }
}
