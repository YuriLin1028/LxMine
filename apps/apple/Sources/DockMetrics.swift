import SwiftUI

// Windows style.css (#nav, #dock, phone-layout) and Harmony DockLayer.ets
// have different transitions and insets. Keep both independently measurable.
struct DockMetrics {
    enum Layout {
        case windows, harmony
        static var current:Self {
            #if os(macOS)
            .windows
            #else
            .harmony
            #endif
        }
    }
    let size:CGSize
    let secondary:Bool
    let detail:Bool
    let compact:Bool
    var layout:Layout = .current
    var desktop:Bool { layout == .windows }
    var split:Bool {
        desktop ? size.width >= 760 && size.width/max(1,size.height) >= 0.87 :
            size.width > size.height && size.width >= 820
    }
    var centered:Bool { secondary || detail }
    var collapsed:Bool { compact && !split && !centered }
    var dock:CGFloat { desktop ? max(1,size.width-48):max(260,min(size.width-48,700)) }
    var edge:CGFloat { desktop ? (size.width <= 1120 ? 26:40):16 }
    var expanded:CGFloat {
        guard split else { return dock }
        guard desktop else { return 264 }
        return size.width <= 980 ? 272:size.width <= 1120 ? 304:344
    }
    var ball:CGFloat { desktop ? 54:56 }
    var navWidth:CGFloat { collapsed ? ball:expanded }
    var barWidth:CGFloat {
        if desktop {
            if centered { return split ? min(820,size.width-80):size.width-32 }
            if split { return size.width <= 980 ? size.width-340:size.width <= 1120 ? min(620,size.width-380):480 }
        }
        if secondary || (detail && split) { return min(760,size.width-32) }
        if split { return max(520,min(620,size.width*0.54)) }
        return collapsed ? dock-66:dock
    }
    var barHeight:CGFloat { split || secondary || (desktop && detail) ? 56:detail || collapsed ? 54:44 }
    var cover:CGFloat { desktop ? (barHeight == 44 ? 32:44):split || secondary ? 42:barHeight == 44 ? 32:38 }
    var barX:CGFloat {
        if centered { return (size.width-barWidth)/2 }
        if split { return size.width-edge-barWidth }
        return (size.width-dock)/2 + (collapsed ? 66:0)
    }
    var navX:CGFloat { split ? edge:(size.width-dock)/2 }
    var navY:CGFloat { split || collapsed ? 0:48 }
    var height:CGFloat {
        if desktop { return detail ? 94:centered || split ? 56:collapsed ? 54:104 }
        return detail ? (split || secondary ? 90:92):centered || split || collapsed ? 56:110
    }
    var bottom:CGFloat { desktop ? split ? 30:collapsed ? 23:22:8 }
    var side:CGFloat {
        if desktop { return split ? 38:detail ? (barWidth <= 440 ? 29:38):28 }
        return barWidth < 305 ? 24:barWidth < 460 ? 26:30
    }
    var play:CGFloat {
        if desktop { return split ? 40:detail ? (barWidth <= 440 ? 34:40):32 }
        return barWidth < 305 ? 28:barWidth < 460 ? 32:36
    }
    var gap:CGFloat { desktop ? (split ? 2:1):barWidth < 305 ? 0:barWidth < 460 ? 1:3 }
    var narrowHeader:Bool { desktop && !split }
}

struct DockTransition:Equatable {
    let percent:CGFloat
    init(_ progress:CGFloat) { percent = min(1,max(0,progress)) }
    func between(_ first:CGFloat,_ second:CGFloat) -> CGFloat {
        first+(second-first)*percent
    }
    var otherOpacity:Double { Double(max(0,1-2*percent)) }
    func slotCenter(_ index:Int,expanded:CGFloat,ball:CGFloat) -> CGFloat {
        between(4+(CGFloat(index)+0.5)*NavigationTouch.slot(expanded),ball/2)
    }
}

// GlassSurface's press and drag transform applies once to the entire capsule.
struct PlaybackPress {
    var scale = CGSize(width:1,height:1)
    var offset = CGSize.zero
    init(size:CGSize,translation:CGSize?) {
        guard let d = translation else { return }
        let w = max(1,size.width),h = max(1,size.height)
        let limit = min(w,h),length = max(w,h)
        let angle = atan2(d.height,d.width)
        func stretch(_ delta:CGFloat,_ factor:CGFloat,_ ratio:CGFloat) -> CGFloat {
            1.03+0.03*abs(factor*min(0.25,max(-0.25,delta/length)))*min(1,ratio)
        }
        scale = CGSize(width:stretch(d.width,cos(angle),w/h),height:stretch(d.height,sin(angle),h/w))
        offset = CGSize(width:limit*tanh(0.05*d.width/limit),height:limit*tanh(0.05*d.height/limit))
    }
}
