import SwiftUI

// Same sign convention as the finger displacement in Index.ets. Scroll offsets,
// rebound and momentum must not change the dock state.
struct DockTravel {
    private var distance:CGFloat = 0
    private var last = CGSize.zero
    private var stamp:TimeInterval?
    mutating func drag(_ translation:CGSize) -> Bool? {
        let y = translation.height-last.height
        last = translation
        guard abs(translation.height) > abs(translation.width) else { distance = 0; return nil }
        return step(y)
    }
    mutating func wheel(_ delta:CGSize,precise:Bool,at time:TimeInterval,
                        begin:Bool = false,end:Bool = false,momentum:Bool = false) -> Bool? {
        if begin || time-(stamp ?? time) > 0.23 { distance = 0 }
        stamp = time
        if end || momentum || abs(delta.width) > abs(delta.height) {
            distance = 0
            return nil
        }
        let points = delta.height * (precise ? 1:16)
        guard abs(points) >= 2 else { return nil }
        return step(points,threshold:28)
    }
    private mutating func step(_ dy:CGFloat,threshold:CGFloat = 36) -> Bool? {
        guard abs(dy) >= 0.5 else { return nil }
        if (dy > 0) != (distance > 0) { distance = 0 }
        distance += dy
        guard abs(distance) > threshold else { return nil }
        distance = 0
        return dy < 0
    }
}

#if os(macOS)
struct WheelInput:NSViewRepresentable {
    var update:(Bool)->Void
    final class Receiver:NSView {
        var update:((Bool)->Void)?
        private var monitor:Any?
        private var input = DockTravel()
        override func hitTest(_ point:NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching:.scrollWheel) { [weak self] event in
                self?.receive(event)
                return event
            }
        }
        private func receive(_ event:NSEvent) {
            guard let owner = window, owner === event.window, owner.attachedSheet == nil,
                  !isHiddenOrHasHiddenAncestor, bounds.contains(convert(event.locationInWindow,from:nil)),
                  event.modifierFlags.intersection([.shift,.command,.control,.option]).isEmpty else { return }
            sample(.init(width:event.scrollingDeltaX,height:event.scrollingDeltaY),
                   precise:event.hasPreciseScrollingDeltas,at:event.timestamp,begin:event.phase.contains(.began),
                   end:event.phase.contains(.ended) || event.phase.contains(.cancelled),momentum:!event.momentumPhase.isEmpty)
        }
        func sample(_ delta:CGSize,precise:Bool,at time:TimeInterval,
                    begin:Bool = false,end:Bool = false,momentum:Bool = false) {
            if let next = input.wheel(delta,precise:precise,at:time,begin:begin,end:end,momentum:momentum) {
                update?(next)
            }
        }
        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            input = DockTravel()
        }
    }
    func makeNSView(context:Context) -> Receiver { Receiver() }
    func updateNSView(_ view:Receiver,context:Context) { view.update = update }
    static func dismantleNSView(_ view:Receiver,coordinator:()) { view.stop() }
}
#endif

struct DockInput:ViewModifier {
    @Binding var compact:Bool
    let enabled:Bool
    @GestureState private var touching = false
    @State private var travel = DockTravel()
    private func set(_ value:Bool) {
        guard enabled,value != compact else { return }
        compact = value
    }
    func body(content:Content) -> some View {
        content
            .simultaneousGesture(DragGesture(minimumDistance:8,coordinateSpace:.global)
                .updating($touching) { _,active,_ in active = true }
                .onChanged { value in
                    if enabled, let next = travel.drag(value.translation) { set(next) }
                }
                .onEnded { _ in travel = DockTravel() },including:enabled ? .all:.subviews)
            .onChange(of:touching) { _,active in if !active { travel = DockTravel() } }
            .onChange(of:enabled) { _,_ in travel = DockTravel() }
            #if os(macOS)
            .background { if enabled { WheelInput(update:set).allowsHitTesting(false) } }
            #endif
    }
}
