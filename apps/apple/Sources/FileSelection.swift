import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

enum ImportKind: CaseIterable {
    case sources, lyrics, playlist, audio, directory, cover
    var multiple:Bool { self == .sources || self == .audio }
    var types:[UTType] {
        switch self {
        case .sources: [.javaScript,.plainText]
        case .lyrics,.playlist: [.data]
        case .audio: [.audio]
        case .directory: [.folder]
        case .cover: [.image]
        }
    }
    var title:String {
        switch self {
        case .sources: "批量导入音源"
        case .lyrics: "导入歌词"
        case .playlist: "选择歌单文件"
        case .audio: "导入本地音频"
        case .directory: "选择音乐文件夹"
        case .cover: "自定义封面"
        }
    }
}

// The presenter belongs to the window, outside the scrolling pages and transitions.
@Observable @MainActor final class FileSelection {
    var kind = ImportKind.sources
    var showing = false
    @ObservationIgnored private var receiver:(([URL])->Void)?
    @ObservationIgnored var failure:((String)->Void)?
    #if os(macOS)
    @ObservationIgnored weak var window:NSWindow?
    @ObservationIgnored private(set) var panel:NSOpenPanel?
    #endif
    func pick(_ request:ImportKind,receive:@escaping ([URL])->Void) {
        guard !showing,receiver == nil else { return }
        receiver = receive
        kind = request
        showing = true
        #if os(macOS)
        let dialog = NSOpenPanel()
        dialog.title = request.title
        dialog.canChooseDirectories = request == .directory
        dialog.canChooseFiles = request != .directory
        dialog.allowsMultipleSelection = request.multiple
        if request != .directory { dialog.allowedContentTypes = request.types }
        dialog.canCreateDirectories = false
        panel = dialog
        let complete: (NSApplication.ModalResponse) -> Void = { [weak self,weak dialog] response in
            guard let self, let dialog, self.panel === dialog else { return }
            self.panel = nil
            self.finish(.success(response == .OK ? dialog.urls:[]))
        }
        if let owner = window,owner.isVisible,owner.attachedSheet == nil {
            dialog.beginSheetModal(for:owner,completionHandler:complete)
        } else {
            dialog.begin(completionHandler:complete)
        }
        #endif
    }

    func finish(_ result:Result<[URL],Error>) {
        let callback = receiver
        receiver = nil
        showing = false
        switch result {
        case .success(let urls): if !urls.isEmpty { callback?(urls) }
        case .failure(let error):
            if (error as NSError).code != NSUserCancelledError {
                failure?("无法打开所选文件，请检查文件位置和读取权限。")
            }
        }
    }
}

#if os(macOS)
private struct PickerAnchor:NSViewRepresentable {
    let files:FileSelection
    final class Anchor:NSView {
        weak var files:FileSelection?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            files?.window = window
        }
    }
    func makeNSView(context:Context) -> Anchor {
        let view = Anchor()
        view.files = files
        return view
    }
    func updateNSView(_ view:Anchor,context:Context) { files.window = view.window }
}
#endif

struct PickerHost:ViewModifier {
    @Bindable var files:FileSelection
    func body(content:Content) -> some View {
        #if os(macOS)
        content.environment(files).background(PickerAnchor(files:files).allowsHitTesting(false))
        #else
        content.environment(files).fileImporter(isPresented:$files.showing,
            allowedContentTypes:files.kind.types,allowsMultipleSelection:files.kind.multiple,
            onCompletion:files.finish,onCancellation:{ files.finish(.success([])) })
        #endif
    }
}
