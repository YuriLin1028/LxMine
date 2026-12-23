import SwiftUI
import AVFoundation

@main @MainActor struct LxMineApp: App {
    @State private var player = Player()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        #if os(macOS)
        Window("LxMine", id: "player") {
            RootView().environment(player).onAppear { SystemPlayback.shared.attach(player) }.frame(minWidth: 430, minHeight: 350)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    player.tick()
                    player.save()
                }
                .onDisappear { player.pause() }
        }.defaultSize(width: 960, height: 660)
        .commands {
            CommandGroup(after: .appSettings) {
                Toggle("启动时继续播放", isOn: Binding(get: { player.library.resume }, set: { player.setResume($0) }))
            }
            CommandMenu("播放") {
                Button(player.playing ? "暂停" : "播放") { player.toggle() }
                    .disabled(player.selected == nil || player.dialLocked)
                Button("上一首") { player.step(-1) }.disabled(player.dialLocked)
                Button("下一首") { player.step(1) }.disabled(player.dialLocked)
            }
        }
        #else
        WindowGroup {
            RootView().environment(player).onAppear { SystemPlayback.shared.attach(player) }
                .onChange(of: phase) { _, next in if next != .active { player.tick(); player.save() } }
                .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { note in
                    if (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue {
                        player.pause()
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { note in
                    if (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                        player.pause()
                    }
                }
        }
        #endif
    }
}
