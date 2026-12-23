// Interaction port from LxMine NavPill.kt, LiquidBottomTabs.kt and
// DampedDragAnimation.kt (Kyant0/AndroidLiquidGlass 1.0.6, Apache-2.0).
// Refraction and frost use SwiftUI materials exclusively.
import SwiftUI

enum NavigationSpring {
    // Compose uses a damping ratio. SwiftUI's interpolating spring expects
    // the damping coefficient for a unit mass.
    static func spring(_ ratio:Double,_ k:Double) -> Animation {
        .interpolatingSpring(mass:1,stiffness:k,damping:2*ratio*sqrt(k))
    }
    static let position = spring(1,1000)
    static let velocity = spring(0.5,300)
    static let panel = spring(1,300)
    static let x = spring(0.6,250)
    static let y = spring(0.7,250)
}

// Android LiquidBottomTabs uses a fractional tab index. A touch starts on
// the touched slot, and only a completed horizontal gesture commits it.
struct NavigationTouch:Equatable {
    private(set) var position:CGFloat?
    private(set) var horizontal = false
    private(set) var cancelled = false
    private(set) var speed:CGFloat = 0
    private(set) var offset:CGFloat = 0
    private var last:CGFloat = 0
    static func slot(_ width:CGFloat) -> CGFloat { max(1,(width-8)/CGFloat(MainTab.allCases.count)) }
    static func limit(_ value:CGFloat) -> CGFloat { min(CGFloat(MainTab.allCases.count-1),max(0,value)) }
    mutating func update(start:CGFloat,delta:CGSize,velocity:CGFloat,width:CGFloat) {
        guard !cancelled else { return }
        let slot = Self.slot(width)
        let initial = Self.limit(floor((start-4)/slot))
        if !horizontal && max(abs(delta.width),abs(delta.height)) > 10 {
            guard abs(delta.width) > abs(delta.height)*1.2 else {
                cancelled = true
                position = nil
                offset = 0
                speed = 0
                return
            }
            horizontal = true
        }
        if horizontal {
            position = Self.limit((position ?? initial)+(delta.width-last)/slot)
            last = delta.width
        } else { position = initial }
        if horizontal {
            let fraction = min(1,abs(delta.width)/width)
            offset = (delta.width < 0 ? -4:4)*(1-pow(1-fraction,3))
            speed = velocity/(10*slot*CGFloat(MainTab.allCases.count-1))
        }
    }
    var destination:MainTab? { position.map { MainTab.allCases[Int($0.rounded())] } }
}

// Use the same velocity-dependent stretch as LiquidBottomTabs.
private struct NavigationTransform:ViewModifier {
    let pressed:Bool
    let velocity:CGFloat
    func body(content:Content) -> some View {
        let scale:CGFloat = pressed ? 1.45:1
        content.scaleEffect(x:scale,y:1)
            .animation(NavigationSpring.x,value:pressed)
            .scaleEffect(x:1,y:scale)
            .animation(NavigationSpring.y,value:pressed)
            .scaleEffect(x:1/(1-min(0.2,max(-0.2,velocity*0.75))),
                         y:1-min(0.2,max(-0.2,velocity*0.25)))
            .animation(NavigationSpring.velocity,value:velocity)
    }
}

private struct NavigationFrost:View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduced
    let width:CGFloat
    var body:some View {
        Capsule().fill(.thinMaterial).environment(\.colorScheme,.light)
            .opacity(reduced ? 1:scheme == .dark ? 0.26:0.55)
            .overlay { Capsule().fill(Color.white.opacity(0.1)) }
            .frame(width:width,height:48)
    }
}

private struct NavigationLens:View {
    let width:CGFloat
    var body:some View {
        // The Android thumb has a 10 dp lens band. Keep the unblurred
        // glyphs under its center and blend in native refraction at the rim.
        Capsule().fill(.black.opacity(0.03))
            .frame(width:width,height:48)
            .overlay {
                Color.clear.dockGlass(lens:true).glassGroup()
                    .mask {
                        ZStack {
                            Capsule().strokeBorder(lineWidth:6).blur(radius:2).opacity(0.66)
                            Capsule().strokeBorder(lineWidth:1.5)
                        }
                    }
            }
            .shadow(color:.black.opacity(0.3),radius:8,y:3)
    }
}

struct LiquidNavigation:View,Animatable {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let tab:MainTab
    let width:CGFloat
    let switchTo:(MainTab)->Void
    var fold:CGFloat = 0
    var ball:CGFloat = 56
    var expand:()->Void = {}
    var animatableData:CGFloat {
        get { fold }
        set { fold = newValue }
    }
    @GestureState(resetTransaction:Transaction(animation:NavigationSpring.position))
    private var touch = NavigationTouch()

    @State private var inertia:CGFloat = 0
    @State private var settling = false
    @State private var releaseTask:Task<Void,Never>?
    private var selection:some Gesture {
        DragGesture(minimumDistance:0,coordinateSpace:.local)
            .updating($touch) { value,state,transaction in
                guard fold < 0.01 else { return }
                transaction.animation = state.position == nil ? nil:NavigationSpring.position
                state.update(start:value.startLocation.x,delta:value.translation,velocity:value.velocity.width,width:width)
            }
            .onEnded { value in
                if fold >= 0.01 {
                    if fold >= 0.98 && max(abs(value.translation.width),abs(value.translation.height)) < 10 { expand() }
                    return
                }
                var end = touch
                end.update(start:value.startLocation.x,delta:value.translation,velocity:0,width:width)
                if let next = end.destination,let position = end.position {
                    releaseTask?.cancel()
                    // Wait for the damped slide to land within 2.5% of its range.
                    // For a critically damped target, error(t) = d(1+wt)exp(-wt).
                    let d = abs(position-position.rounded())
                    var ms = 16
                    while d*(1+Double(ms)*0.0316227766)*exp(-Double(ms)*0.0316227766) > 0.075 { ms += 1 }
                    settling = !reduceMotion
                    releaseTask = Task { @MainActor in
                        try? await Task.sleep(for:.milliseconds(ms))
                        if !Task.isCancelled { settling = false }
                    }
                    if next != tab { switchTo(next) }
                }
            }
    }
    private func label(_ t:MainTab,active:Bool,progress:DockTransition) -> some View {
        #if os(macOS)
        let side:CGFloat = 21
        let font:CGFloat = 9
        #else
        let side:CGFloat = 20
        let font:CGFloat = 8
        #endif
        return ZStack {
            Artwork(t.symbol,side).foregroundStyle(active ? scheme.accent:scheme.playbackInk)
                .scaleEffect(active ? progress.between(1,ball == 54 ? 1:24/side):1)
                .offset(y:progress.between(-6,0))
            Text(t.rawValue).font(.system(size:font)).foregroundStyle(active ? scheme.accent:scheme.muted)
                .offset(y:progress.between(11,0)).opacity(progress.otherOpacity)
        }.frame(width:44,height:46)
    }
    var body:some View {
        let tabs = MainTab.allCases
        let slot = NavigationTouch.slot(width)
        let progress = DockTransition(fold)
        let pressed = fold < 0.01 && (touch.position != nil || (settling && !touch.cancelled))
        let position = pressed ? touch.position ?? CGFloat(tabs.firstIndex(of:tab) ?? 0) : CGFloat(tabs.firstIndex(of:tab) ?? 0)
        let active = pressed ? touch.destination ?? tab:tab
        let transform = NavigationTransform(pressed:pressed,velocity:pressed && !reduceMotion ? inertia:0)
        let liveWidth = progress.between(width,ball)
        let liveHeight = progress.between(56,ball)
        let lensWidth = progress.between(slot,ball-8)
        let x = progress.between(4+slot*position,4)
        ZStack(alignment:.leading) {
            // A single outer pill survives folding. Keep its rim in the
            // backdrop so the lens can refract both horizontal edges.
            Color.clear.frame(width:liveWidth,height:liveHeight).dockGlass().glassGroup()
                .scaleEffect(pressed && !reduceMotion ? 1.03:1)
                .animation(NavigationSpring.position,value:pressed)
            NavigationFrost(width:lensWidth)
                .offset(x:x).opacity(pressed ? 0:progress.otherOpacity)
                .animation(NavigationSpring.position,value:tab)
                .animation(NavigationSpring.position,value:pressed)
            ForEach(tabs,id:\.self) { t in
                let i = tabs.firstIndex(of:t) ?? 0
                let distance = abs(position-CGFloat(i))
                let magnitude = pressed ? 1+0.2*max(0,1-distance):1
                label(t,active:t == active,progress:progress)
                    .scaleEffect(magnitude*(t == tab ? 1:progress.between(1,0.2)))
                    .animation(NavigationSpring.position,value:pressed)
                    .opacity(t == tab ? 1:progress.otherOpacity)
                    .offset(x:progress.slotCenter(i,expanded:width,ball:ball)-22)
                    .allowsHitTesting(false)
            }
            // Render the system lens last. No duplicate foreground labels.
            NavigationLens(width:lensWidth)
                .modifier(transform).offset(x:x)
                .opacity(pressed ? 1:0)
                .animation(NavigationSpring.position,value:pressed)
                .animation(NavigationSpring.position,value:tab)
                .allowsHitTesting(false)
        }.offset(x:touch.offset)
            .animation(NavigationSpring.panel,value:touch.offset == 0)
            .onChange(of:touch.position != nil) { _,down in
                if down { releaseTask?.cancel(); settling = false }
            }
            .onDisappear { releaseTask?.cancel(); settling = false }
            .frame(width:liveWidth,height:liveHeight).contentShape(Capsule()).gesture(selection)
            .task(id:touch.speed) {
                inertia = touch.speed
                if inertia != 0 {
                    try? await Task.sleep(for:.milliseconds(90))
                    if !Task.isCancelled { inertia = 0 }
                }
            }
            .accessibilityRepresentation {
                HStack {
                    if fold > 0.5 { Button("展开导航",action:expand) }
                    ForEach(fold > 0.5 ? []:tabs,id:\.self) { t in
                        Button(t.rawValue) { if t != tab { switchTo(t) } }
                            .accessibilityAddTraits(tab == t ? .isSelected:[])
                    }
                }
            }
    }
}
