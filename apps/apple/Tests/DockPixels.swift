import AppKit

// WebCheck captures a 2x composited window. Measure the four edge midpoints
// of each capsule separately, keeping the macOS title bar out of the coordinates.
// Reference rectangles are from Windows resize measurements and style.css, independent of DockMetrics.
let base = URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? ".")
var failed = false

func inspect(_ name:String,_ width:Int,_ height:Int,_ expected:[(Int,Int,Int,Int)]) throws {
    let file = base.appendingPathComponent(name+".png")
    guard let bitmap = NSBitmapImageRep(data:try Data(contentsOf:file)),
          bitmap.pixelsWide == width*2, bitmap.pixelsHigh >= height*2 else {
        print("FAIL",name,"请使用 WebCheck 生成的原始 2 倍窗口截图")
        failed = true
        return
    }
    func brightness(_ x:Int,_ y:Int) -> Int {
        guard let c = bitmap.colorAt(x:x,y:y)?.usingColorSpace(.sRGB) else { failed = true; return 0 }
        return Int((c.redComponent*0.299+c.greenComponent*0.587+c.blueComponent*0.114)*255)
    }
    let topInset = bitmap.pixelsHigh-height*2
    for (x,y,w,h) in expected {
        let left = x*2, top = topInset+y*2, midX = left+w, midY = top+h
        let edges = [left,left+2*w,top,top+2*h]
        var offsets:[Int] = []
        for (i,edge) in edges.enumerated() {
            // Sample from outside to inside. A median suppresses individual
            // pixels affected by edge curvature and thin specular highlights.
            let step = i.isMultiple(of:2) ? 1:-1
            let series = (-7...4).map { distance in
                let v = edge + step*distance - (step < 0 ? 1:0)
                return (-6...6).map { k in
                    i < 2 ? brightness(v,midY+k):brightness(midX+k,v)
                }.sorted()[6]
            }
            // A glyph outside the glass is not a stable backdrop. Require three
            // consecutive background samples directly before the two edge samples.
            let transition = (3..<series.count-1).first { j in
                let background = series[j-1]
                return abs(series[j-2]-background) < 2 && abs(series[j-3]-background) < 2 &&
                    abs(series[j]-background) >= 2 && abs(series[j+1]-background) >= 2
            }
            if let transition { offsets.append((transition-7)*step) }
        }
        let exact = offsets == [0,0,0,0]
        print(exact ? "PASS":"FAIL",name,"矩形（点）",x,y,w,h,"左、右、上、下中点偏移（像素）",offsets)
        if !exact { failed = true }
    }
}
// The track title can sit across the top midpoint of the left capsule.
// Use the same MainDock on a solid field as an independent 960 pt control.
try inspect("dock-neutral-960",960,720,[(26,634,272,56),(314,634,620,56)])
try inspect("home-960",960,720,[(314,634,620,56)])
try inspect("home-980",980,700,[(26,614,272,56),(314,614,640,56)])
try inspect("home-800",800,1100,[(24,974,752,44),(24,1022,752,56)])
try inspect("home-390",390,720,[(24,594,342,44),(24,642,342,56)])
try inspect("dock-collapsed",390,100,[(24,23,54,54),(90,23,276,54)])
try inspect("scroll-ball-open",390,720,[(24,594,342,44),(24,642,342,56)])
// Check each press independently on the real settings screen at 2x.
// Rounding the two moving edges can give a one-pixel difference.
func span(_ name:String,_ y:Int) throws -> Int {
    let url = base.appendingPathComponent(name+".png")
    let data = try Data(contentsOf:url)
    guard let bmp = NSBitmapImageRep(data:data), bmp.pixelsWide == 780 else { return 0 }
    let row = (0..<bmp.pixelsWide).filter { x in
        guard let c = bmp.colorAt(x:x,y:bmp.pixelsHigh-2*y)?.usingColorSpace(.sRGB) else { return false }
        return c.redComponent*255 > 74
    }
    guard let left = row.first,let right = row.last else { return 0 }
    return right-left+1
}
for name in ["scroll-ball-open","scroll-player-press","scroll-player-release","scroll-press"] {
    let player = try span(name,104)
    let nav = try span(name,50)
    let ok = abs(player-(name == "scroll-player-press" ? 705:684)) <= 1 &&
             abs(nav-(name == "scroll-press" ? 705:684)) <= 1
    print(ok ? "PASS":"FAIL",name,"播放、导航外框宽度（像素）",player,nav)
    if !ok { failed = true }
}

func pinnedRows(_ name:String) throws -> [Int] {
    let url = base.appendingPathComponent(name+".png")
    guard let bmp = NSBitmapImageRep(data:try Data(contentsOf:url)),bmp.pixelsWide == 1080 else { return [] }
    // The active capsule is opaque. Sample the left padding, away from the logo.
    return (0..<40).filter { y in
        let line = bmp.pixelsHigh-480*2+2*(124+y)
        guard let c = bmp.colorAt(x:68,y:line)?.usingColorSpace(.sRGB) else { return false }
        return c.blueComponent > 0.93 && c.greenComponent > 0.75 && c.redComponent < 0.6
    }
}
if FileManager.default.fileExists(atPath:base.appendingPathComponent("page-library-scroll.png").path) {
    let before = try pinnedRows("page-library-top")
    let after = try pinnedRows("page-library-scroll")
    let ok = before.count > 24 && before == after
    print(ok ? "PASS":"FAIL","曲库筛选胶囊停靠位置",before.count,after.count)
    if !ok { failed = true }
}
if failed { exit(1) }
