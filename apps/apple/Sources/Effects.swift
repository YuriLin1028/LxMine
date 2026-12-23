import AVFoundation
import SwiftUI

struct AudioPreset:Identifiable {
    let id:String
    let label:String
    let short:String
    let detail:String
    let bands:[Float]
    let surround:Bool
    let room:String
    static let all:[AudioPreset] = [
        .init(id:"off",label:"原声（关闭）",short:"原声",detail:"原始音频直出，无染色",bands:[0, 0, 0, 0, 0],surround:false,room:"none"),
        .init(id:"pop",label:"流行 Pop",short:"流行",detail:"均衡微提人声与通透高音",bands:[2, 1, 3, 2, 1],surround:false,room:"none"),
        .init(id:"bass",label:"重低音 Bass",short:"重低音",detail:"低频下潜强劲，鼓点冲击力拉满",bands:[7, 5, 0, 1, 2],surround:false,room:"none"),
        .init(id:"vocal",label:"清澈人声 Vocal",short:"人声",detail:"突出人声质感，削减低频浑浊",bands:[-2, 1, 5, 4, 1],surround:false,room:"none"),
        .init(id:"rock",label:"摇滚 Rock",short:"摇滚",detail:"电吉他张力与澎湃鼓组动态",bands:[5, 2, -1, 3, 5],surround:false,room:"small"),
        .init(id:"edm",label:"电子舞曲 EDM",short:"电音",detail:"超低频脉冲与闪耀高频能量",bands:[6, 4, 0, 3, 6],surround:true,room:"none"),
        .init(id:"hiphop",label:"说唱 Hip-Hop",short:"说唱",detail:"808 肥厚低音与清晰人声咬字",bands:[6, 4, 2, 1, 3],surround:false,room:"none"),
        .init(id:"acoustic",label:"民谣原声",short:"民谣",detail:"温暖木吉他与自然空气感",bands:[2, 2, 3, 2, 3],surround:false,room:"small"),
        .init(id:"classical",label:"古典交响",short:"古典",detail:"宽广动态与音乐厅弦乐光泽",bands:[3, 1, 0, 2, 4],surround:true,room:"hall"),
        .init(id:"jazz",label:"爵士蓝调",short:"爵士",detail:"丝滑中频与温暖萨克斯质感",bands:[3, 2, 2, 3, 2],surround:true,room:"small"),
        .init(id:"ancient",label:"古风轻音",short:"古风",detail:"清越笛萧与温润丝竹泛音",bands:[0, 2, 4, 4, 3],surround:true,room:"hall"),
        .init(id:"acg",label:"ACG 动漫",short:"ACG",detail:"甜亮女声与轻快节奏层次",bands:[3, 1, 3, 5, 4],surround:false,room:"none"),
        .init(id:"live",label:"Live 现场",short:"现场",detail:"环绕声场与演唱会空间混响",bands:[4, 2, 1, 3, 4],surround:true,room:"hall"),
        .init(id:"vinyl",label:"黑胶温暖",short:"黑胶",detail:"模拟暖声底，柔和顺滑高频",bands:[3, 3, 1, -2, -3],surround:false,room:"small"),
        .init(id:"night",label:"深夜柔音",short:"深夜",detail:"柔化尖锐频段，久听不累",bands:[1, 2, 2, -1, -3],surround:false,room:"none"),
        .init(id:"custom",label:"自定义均衡器",short:"自定义",detail:"自由调节 5 段均衡与空间环绕",bands:[0, 0, 0, 0, 0],surround:false,room:"none"),
    ]
}

struct Equalizer:Codable,Equatable {
    var preset = "off"
    var custom = [Float](repeating:0,count:5)
    var surround = false
    var room = "none"
    var enabled:Bool { preset != "off" || surround || room != "none" }
    var item:AudioPreset { AudioPreset.all.first { $0.id == preset } ?? AudioPreset.all[0] }
    var bands:[Float] { preset == "custom" ? custom:item.bands }
    static let frequencies:[Float] = [60,230,910,3600,14000]
    static let labels = ["60Hz","230Hz","910Hz","3.6kHz","14kHz"]
    static let rooms = [("none","无混响"),("small","室内混响"),("hall","音乐厅")]
    var summary:String {
        guard enabled else { return "原声（关闭）" }
        var tags = [item.short]
        if surround { tags.append("3D 环绕") }
        if room != "none" { tags.append(room == "hall" ? "音乐厅":"室内混响") }
        return tags.joined(separator:" · ")
    }
    mutating func choose(_ value:AudioPreset) {
        preset = value.id
        surround = value.surround
        room = value.room
    }
    mutating func adjust(_ i:Int,_ gain:Float) {
        guard gain.isFinite,bands.indices.contains(i) else { return }
        custom = bands
        custom[i] = min(12,max(-12,gain.rounded()))
        preset = "custom"
    }
    static func read(_ url:URL) -> Self {
        guard let data = try? Data(contentsOf:url),let value = try? JSONDecoder().decode(Self.self,from:data),
              value.custom.count == 5,value.custom.allSatisfy({ (-12...12).contains($0) }),
              AudioPreset.all.contains(where:{$0.id == value.preset}),rooms.contains(where:{$0.0 == value.room}) else { return .init() }
        return value
    }
}

// Unprocessed playback stays on AVAudioPlayer. A separate graph is built only
// for DSP, with a generation check for completions invalidated by a seek or skip.
@MainActor final class EffectsRoute {
    let engine = AVAudioEngine()
    let node = AVAudioPlayerNode()
    let eq = AVAudioUnitEQ(numberOfBands:5)
    let room = AVAudioUnitReverb()
    let spatial = AVAudioEnvironmentNode()
    let bridge = AVAudioMixerNode()
    let convert = AVAudioMixerNode()
    let file:AVAudioFile
    let rate:Double
    private var generation = 0
    private var base:Double = 0
    private var lastRoom = ""
    var completed:(()->Void)?
    var duration:Double { Double(file.length)/rate }
    var position:Double {
        guard node.isPlaying,let time = node.lastRenderTime,let clock = node.playerTime(forNodeTime:time),clock.sampleRate > 0 else { return base }
        return max(0,min(duration,base+Double(clock.sampleTime)/clock.sampleRate))
    }
    init(url:URL,config:Equalizer) throws {
        file = try AVAudioFile(forReading:url)
        let format = file.processingFormat
        rate = format.sampleRate
        guard (1...2).contains(format.channelCount),file.length > 0, file.length <= Int64(UInt32.max),
              rate > 0 else { throw CocoaError(.fileReadUnknown) }
        for unit:AVAudioNode in [node,convert,eq,room,bridge,spatial] { engine.attach(unit) }
        let stereo = AVAudioFormat(standardFormatWithSampleRate:48000,channels:2)!
        engine.connect(node,to:convert,format:format)
        engine.connect(convert,to:eq,format:stereo)
        engine.connect(eq,to:room,format:stereo)
        engine.connect(room,to:bridge,format:stereo)
        engine.connect(bridge,to:spatial,format:stereo)
        engine.connect(spatial,to:engine.mainMixerNode,format:stereo)
        apply(config)
    }
    func apply(_ value:Equalizer) {
        for (index,band) in eq.bands.enumerated() {
            let target = Equalizer.frequencies[index]
            band.filterType = .parametric
            band.frequency = min(target,Float(rate*0.46))
            band.bandwidth = 1.7
            band.gain = value.bands[index]
            band.bypass = Double(target) >= rate/2
        }
        eq.globalGain = -max(0,value.bands.max() ?? 0)
        bridge.renderingAlgorithm = .auto
        bridge.sourceMode = value.surround ? .ambienceBed:.bypass
        room.bypass = value.room == "none"
        if !room.bypass && lastRoom != value.room {
            room.loadFactoryPreset(value.room == "hall" ? .mediumHall:.smallRoom)
            room.wetDryMix = value.room == "hall" ? 22:12
        }
        lastRoom = value.room
    }
    func play(from time:Double,volume:Float) throws {
        generation += 1
        let ticket = generation
        node.stop()
        node.volume = volume
        let frame = min(file.length-1,AVAudioFramePosition(max(0,time)*rate))
        base = Double(frame)/rate
        if !engine.isRunning { try engine.start() }
        node.scheduleSegment(file,startingFrame:frame,frameCount:AVAudioFrameCount(file.length-frame),at:nil,
                             completionCallbackType:.dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                guard let self,self.generation == ticket else { return }
                self.completed?()
            }
        }
        node.play()
    }
    func stop() {
        generation += 1
        node.stop()
        engine.stop()
        completed = nil
    }
}

struct EffectsView:View {
    @Environment(Player.self) private var player
    @Environment(\.colorScheme) private var scheme
    private func chip(_ label:String,_ selected:Bool,_ action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Text(label).font(.system(size:12,weight:selected ? .medium:.regular))
                .foregroundStyle(selected ? (scheme == .dark ? Color(rgb:0x081018):.white):scheme.playbackInk)
                .padding(.horizontal,10).padding(.vertical,7)
                .background(selected ? scheme.accent:.primary.opacity(0.08),in:Capsule())
        }.buttonStyle(.plain)
    }
    private var controls:some View {
        VStack(alignment:.leading,spacing:12) {
            Toggle(isOn:Binding(get:{ player.effects.surround },set:{ new in player.editEffects { $0.surround = new } })) {
                VStack(alignment:.leading,spacing:2) {
                    Text("3D 空间环绕").font(.system(size:14,weight:.medium))
                    Text("拓宽声场宽度，增强包裹感").font(.system(size:11)).foregroundStyle(scheme.muted)
                }
            }.toggleStyle(.switch)
            HStack(spacing:8) {
                Text("空间混响").font(.system(size:14)).frame(maxWidth:.infinity,alignment:.leading)
                ForEach(Equalizer.rooms,id:\.0) { room,label in
                    chip(label,room == player.effects.room) { player.editEffects { $0.room = room } }
                }
            }.lineLimit(1).minimumScaleFactor(0.75)
        }.padding(14).background(.primary.opacity(0.05),in:.rect(cornerRadius:16))
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                WrapLayout(gap:8) {
                    ForEach(AudioPreset.all) { item in
                        chip(item.label,player.effects.preset == item.id) { player.editEffects { $0.choose(item) } }
                    }
                }
                Text(player.effects.item.detail).font(.system(size:12)).foregroundStyle(scheme.muted)
                controls
                HStack {
                    Text("5 段均衡器（-12dB ~ +12dB）").foregroundStyle(scheme.muted)
                    Spacer()
                    if player.effects.preset == "custom" { Text("已自定义").foregroundStyle(scheme.accent) }
                }.font(.system(size:12))
                ForEach(0..<5,id:\.self) { i in
                    HStack(spacing:8) {
                        Text(Equalizer.labels[i]).frame(width:42,alignment:.leading)
                        Slider(value:Binding(get:{ player.effects.bands[i] },set:{ gain in
                            player.editEffects { $0.adjust(i,gain) }
                        }),in:-12...12,step:1).accessibilityLabel(Equalizer.labels[i])
                        Text(String(format:"%+.0f",player.effects.bands[i])).frame(width:36,alignment:.trailing)
                    }.font(.system(size:11))
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.scrollIndicators(.never)
    }
}
