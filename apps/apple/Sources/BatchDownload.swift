import SwiftUI

struct BatchDownload:View {
    @Environment(Player.self) private var player
    let songs:[Song]
    let close:()->Void
    @State private var selected:Set<String> = []
    var body:some View {
        let available = songs.filter { $0.remote != nil && !player.music.downloads.contains($0.id) && !player.music.downloading.contains($0.id) }
        VStack {
            HStack {
                Button(selected.count == available.count ? "取消全选":"全选") {
                    selected = selected.count == available.count ? []:Set(available.map(\.id))
                }
                Spacer()
                Button("下载（\(selected.count)）") {
                    player.batchDownload(available.filter { selected.contains($0.id) })
                    close()
                }.disabled(selected.isEmpty)
            }
            ScrollView {
                LazyVStack {
                    ForEach(available) { song in
                        Toggle(isOn:Binding(get:{selected.contains(song.id)},set:{ value in
                            if value { selected.insert(song.id) } else { selected.remove(song.id) }
                        })) { Text(song.name + " · " + song.singer).lineLimit(1) }
                    }
                }
            }.scrollIndicators(.never)
        }
    }
}
extension Player {
    func batchDownload(_ songs:[Song]) {
        guard music.scripts.contains(where:\.enabled) else { message = "请先导入并启用你有权使用的音源。"; return }
        let batch = songs.filter { $0.remote != nil && !music.downloads.contains($0.id) && music.downloading.insert($0.id).inserted }
        retain(batch)
        save()
        Task {
            var failed = 0
            for song in batch {
                do {
                    try await music.retrieve(song,destination:disk.offline(song))
                    music.downloads.insert(song.id)
                } catch { failed += 1 }
                music.downloading.remove(song.id)
            }
            message = "已下载 \(batch.count - failed) 首，失败 \(failed) 首"
        }
    }
}
