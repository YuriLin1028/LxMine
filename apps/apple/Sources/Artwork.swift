import SwiftUI

extension ColorScheme {
    var accent:Color {
        self == .dark ? Color(rgb:0x64D2FF):Color(rgb:0x38BDF8)
    }
    var muted:Color {
        self == .dark ? Color(rgb:0x9D9FA3):Color(rgb:0x565C65)
    }
}
extension Color {
    init(rgb:UInt32) {
        self.init(red:Double(rgb >> 16)/255,green:Double(rgb >> 8 & 255)/255,blue:Double(rgb & 255)/255)
    }
}

// Identical SVG paths in the macOS CLI bundle and the iOS vector asset catalog.
struct Artwork: View {
    let name:String
    let size:CGFloat
    init(_ name:String, _ size:CGFloat = 20) { self.name = name; self.size = size }
    private static let originals:Set<String> = ["ic_heart_fill","ic_sparkle","ic_style_wand"]
    #if os(macOS)
    private static let files:[String:NSImage] = {
        let folder = Assets.root.appendingPathComponent("icons")
        var output = [String:NSImage]()
        for path in (try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)) ?? [] {
            let key = path.deletingPathExtension().lastPathComponent
            if let image = NSImage(contentsOf:path) {
                image.isTemplate = !originals.contains(key)
                output[key] = image
            }
        }
        return output
    }()
    static var loaded:Set<String> { Set(files.keys) }
    #endif
    var body: some View {
        #if os(macOS)
        let image = Image(nsImage:Self.files[name] ?? NSImage())
        #else
        let image = Image(name)
        #endif
        image.renderingMode(Self.originals.contains(name) ? .original:.template).resizable().scaledToFit()
            .frame(width:size,height:size).accessibilityHidden(true)
    }
}
