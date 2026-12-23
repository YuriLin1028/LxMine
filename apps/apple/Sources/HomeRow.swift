import SwiftUI

// The window, not the display, controls desktop home layout.
struct HomeGeometry {
    let size:CGSize
    var desktop:Bool {
        #if os(macOS)
        size.width >= 760 && size.width/max(size.height,1) >= 0.87
        #else
        false
        #endif
    }
    var edge:CGFloat { desktop ? (size.width <= 1120 ? 26:40):20 }
    var top:CGFloat {
        #if os(macOS)
        // Windows header + main padding, excluding the 32pt system title bar.
        desktop ? 88:130
        #else
        150
        #endif
    }
    var bannerGap:CGFloat {
        #if os(macOS)
        44
        #else
        24
        #endif
    }
    var chipEdge:CGFloat {
        #if os(macOS)
        size.width <= 1120 ? 26:40
        #else
        size.width >= 700 ? 32:20
        #endif
    }
    var bannerSpacing:CGFloat {
        #if os(macOS)
        14
        #else
        12
        #endif
    }
    var bannerHeight:CGFloat {
        #if os(macOS)
        248
        #else
        238
        #endif
    }
    var bannerWidth:CGFloat {
        #if os(macOS)
        min(460,max(240,(size.width-2*edge)*0.46))
        #else
        size.width*0.46
        #endif
    }
    var cardGap:CGFloat {
        #if os(macOS)
        16
        #else
        12
        #endif
    }
}

#if os(macOS)
// A marker inside this row resolves the horizontal clip view only. It never
// intercepts mouse events or redirects the outer page's vertical wheel.
struct RowMarker:NSViewRepresentable {
    final class Anchor:NSView {
        override func hitTest(_ point:NSPoint) -> NSView? { nil }
    }
    final class Handle {
        weak var marker:Anchor?
        @MainActor func move(_ direction:CGFloat) {
            guard let scroll = marker?.enclosingScrollView,let document = scroll.documentView else { return }
            let clip = scroll.contentView
            var bounds = clip.bounds
            guard document.frame.width > bounds.width else { return }
            bounds.origin.x += direction * max(360,bounds.width*0.6)
            let target = clip.constrainBoundsRect(bounds).origin
            NSAnimationContext.runAnimationGroup { context in
                context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0:0.36
                context.timingFunction = CAMediaTimingFunction(name:.easeInEaseOut)
                clip.animator().setBoundsOrigin(target)
            }
        }
    }
    let handle:Handle
    func makeNSView(context:Context) -> Anchor { Anchor() }
    func updateNSView(_ view:Anchor,context:Context) { handle.marker = view }
}
#endif

struct HomeRow<Content:View>:View {
    let edge:CGFloat
    @ViewBuilder var content:()->Content
    #if os(macOS)
    @Environment(\.colorScheme) private var scheme
    @State private var row = RowMarker.Handle()
    private func arrow(_ right:Bool) -> some View {
        let label = right ? "向右滑动":"向左滑动"
        return Button {
            row.move(right ? 1:-1)
        } label: {
            // Windows ic_forward mirrors the exact ic_back path.
            Artwork("ic_back",16).scaleEffect(x:right ? -1:1,y:1)
                .foregroundStyle(scheme.playbackInk).frame(width:40,height:40).contentShape(Circle())
        }.roundButton(40).accessibilityLabel(label).help(label)
    }
    #endif
    var body:some View {
        ScrollView(.horizontal) {
            content().padding(.horizontal,edge)
                #if os(macOS)
                .background(RowMarker(handle:row).allowsHitTesting(false))
                #endif
        }.scrollIndicators(.never)
        #if os(macOS)
        .overlay(alignment:.leading) { arrow(false).padding(.leading,edge+12) }
        .overlay(alignment:.trailing) { arrow(true).padding(.trailing,edge+12) }
        #endif
    }
}
