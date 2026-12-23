import SwiftUI

// LibraryView.ets uses the same shape sequence and first-fit placement.
enum Mosaic {
    private static let four = [[22,21,11,11],[21,12,12,21],[11,11,22,21],[12,11,11,22],[21,21,11,11]]
    private static let five = [[22,22,21,11,11],[21,12,11,11,22],[12,21,11,22,11],[22,11,12,21,11]]
    private static let general = [
        [22,11,12,21,11,21,12,11,22,12,21,11],
        [21,12,22,11,11,12,21,11,12,21,11,22],
        [12,21,11,22,21,11,11,22,12,11,21,11],
        [11,22,11,12,21,21,11,12,21,11,22,11],
        [22,21,11,11,12,12,21,22,11,11,21,12]
    ]
    static func order(_ pages:[CollectionPage], seed:Int) -> [CollectionPage] {
        var state = UInt32(truncatingIfNeeded:seed)
        if state == 0 { state = 0x9E3779B9 }
        var output = pages
        for i in stride(from:pages.count-1,through:1,by:-1) {
            state ^= state << 13
            state ^= state >> 17
            state ^= state << 5
            let j = Int(Double(state)*Double(i+1)/4294967296)
            output.swapAt(i,j)
        }
        return output
    }
    static func template(_ i:Int,count:Int,seed:Int) -> Int {
        let patterns = count == 4 ? four:count == 5 ? five:general
        let seq = patterns[Int(seed.magnitude % UInt(patterns.count))]
        return seq[(i + Int((seed >> 3).magnitude % UInt(seq.count))) % seq.count]
    }
    static func frames(_ count:Int,width:CGFloat,seed:Int,shapes:[Int] = []) -> [CGRect] {
        let w = max(240,width)
        let cols = w >= 620 ? 4:2
        let cell = (w-CGFloat(cols-1)*12)/CGFloat(cols), row = cell*0.78
        var rows:[Int] = []
        var first = 0
        var output = [CGRect]()
        for i in 0..<count {
            let override = i < shapes.count ? shapes[i]:0
            let shape = TileSettings.codes.contains(override) ? override:template(i,count:count,seed:seed)
            let xspan = min(cols,shape/10), yspan = shape%10
            var y = first
            scan: while true {
                while rows.count < y+yspan { rows.append(0) }
                for x in 0...(cols-xspan) {
                    let bits = ((1 << xspan)-1) << x
                    if (y..<(y+yspan)).contains(where:{ rows[$0] & bits != 0 }) { continue }
                    for r in y..<(y+yspan) { rows[r] |= bits }
                    output.append(CGRect(x:CGFloat(x)*(cell+12),y:CGFloat(y)*(row+12),
                                         width:CGFloat(xspan)*(cell+12)-12,height:CGFloat(yspan)*(row+12)-12))
                    while first < rows.count && rows[first] == (1 << cols)-1 { first += 1 }
                    break scan
                }
                y += 1
            }
        }
        return output
    }
}

struct MosaicLayout:Layout {
    let seed:Int
    var shapes:[Int] = []
    func sizeThatFits(proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) -> CGSize {
        let width = proposal.width ?? 350
        let frames = Mosaic.frames(subviews.count,width:width,seed:seed,shapes:shapes)
        return CGSize(width:width,height:frames.map(\.maxY).max() ?? 0)
    }
    func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) {
        for (view,frame) in zip(subviews,Mosaic.frames(subviews.count,width:bounds.width,seed:seed,shapes:shapes)) {
            view.place(at:CGPoint(x:bounds.minX+frame.minX,y:bounds.minY+frame.minY),anchor:.topLeading,
                       proposal:ProposedViewSize(frame.size))
        }
    }
}

struct WrapLayout:Layout {
    var gap:CGFloat = 10
    private func boxes(_ views:Subviews,width:CGFloat) -> [CGRect] {
        var x:CGFloat = 0, y:CGFloat = 0, line:CGFloat = 0
        return views.map { view in
            let size = view.sizeThatFits(.init(width:width,height:nil))
            if x > 0 && x+size.width > width { y += line+gap; x = 0; line = 0 }
            let rect = CGRect(x:x,y:y,width:min(size.width,width),height:size.height)
            x += size.width+gap
            line = max(line,size.height)
            return rect
        }
    }
    func sizeThatFits(proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) -> CGSize {
        let width = proposal.width ?? 350
        return CGSize(width:width,height:boxes(subviews,width:width).map(\.maxY).max() ?? 0)
    }
    func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) {
        for (view,frame) in zip(subviews,boxes(subviews,width:bounds.width)) {
            view.place(at:CGPoint(x:bounds.minX+frame.minX,y:bounds.minY+frame.minY),anchor:.topLeading,proposal:ProposedViewSize(frame.size))
        }
    }
}
