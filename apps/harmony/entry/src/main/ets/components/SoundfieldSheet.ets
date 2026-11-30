import { ACCENT, INK, MUTED, TEXT } from './Theme';
import { musicButtonPress, musicMaterial } from './MaterialControls';
import { SmoothSlider } from './SmoothSlider';
import { LanDevice } from '../services/LanDiscovery';
import { SOUNDFIELD_PRESETS, SoundfieldPresetSpec, clampNum } from '../services/SoundfieldMath';
import {
  SoundfieldNodePatch,
  SoundfieldNodeState,
  SoundfieldRoomPreset,
  SoundfieldSnapshot,
  emptySoundfieldSnapshot,
} from '../services/SoundfieldService';

interface RoleOption {
  id: string;
  label: string;
}

interface NudgeOption {
  delta: number;
  label: string;
}

const ROLE_OPTIONS: RoleOption[] = [
  { id: 'auto', label: '自动' },
  { id: 'full', label: '全频' },
  { id: 'left', label: '左 L' },
  { id: 'right', label: '右 R' },
  { id: 'center', label: '中置' },
  { id: 'sub', label: '低音' },
  { id: 'surround', label: '环绕' },
];

const DELAY_NUDGES: NudgeOption[] = [
  { delta: -5, label: '-5ms' },
  { delta: -1, label: '-1ms' },
  { delta: 0, label: '归零' },
  { delta: 1, label: '+1ms' },
  { delta: 5, label: '+5ms' },
];

const SELF_BLUE: string = '#38BDF8';

function sfPlatformLabel(p: string): string {
  if (p === 'win32' || p === 'windows') return 'Windows';
  if (p === 'android') return 'Android';
  if (p === 'harmony' || p === 'harmonyos') return 'HarmonyOS';
  if (p === 'darwin' || p === 'macos') return 'macOS';
  return p || '设备';
}

export function soundfieldIsActive(snap: SoundfieldSnapshot): boolean {
  return snap.active || snap.mode === 'slave' || (snap.mode === 'master' && snap.nodes.length > 1);
}

export function soundfieldSummaryText(snap: SoundfieldSnapshot): string {
  if (snap.syncState === 'checking' && snap.syncText.length > 0) {
    return snap.syncText;
  }
  if (soundfieldIsActive(snap)) {
    const cnt = Math.max(2, snap.nodes.length);
    const rtt = snap.avgRttMs > 0 ? ` · 同步 ${snap.avgRttMs}ms` : '';
    return `声场已同步 · ${cnt} 台设备${rtt}`;
  }
  return '多设备协同 · 拖拽摆位与智能自检';
}

@Component
export struct SoundfieldSheet {
  @Prop @Watch('onSnapChanged') state: SoundfieldSnapshot = emptySoundfieldSnapshot();
  @Prop devices: LanDevice[] = [];
  @Prop calibrating: boolean = false;
  @Prop calStatus: string = '';
  onInvite: (deviceId: string) => void = () => {};
  onRemove: (deviceId: string) => void = () => {};
  onLeave: () => void = () => {};
  onDissolve: () => void = () => {};
  onUpdateNode: (deviceId: string, patch: SoundfieldNodePatch) => void = () => {};
  onApplyPreset: (presetId: string) => void = () => {};
  onChime: (deviceId: string) => void = () => {};
  onRecheck: () => void = () => {};
  onSaveRoomPreset: (name: string) => void = () => {};
  onDeleteRoomPreset: (id: string) => void = () => {};
  onApplyRoomPreset: (id: string, name: string) => void = () => {};

  @State private selectedId: string = '';
  @State private ctxNodeId: string = '';
  @State private presetDraft: string = '';
  @State private stageW: number = 320;
  @State private stageH: number = 266;
  private draggingId: string = '';
  private dragStartX: number = 0;
  private dragStartY: number = 0;
  private lastDragSendAt: number = 0;
  private canvasSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private canvasCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.canvasSettings);

  aboutToAppear(): void {
    this.syncSelected();
  }

  private onSnapChanged(): void {
    this.syncSelected();
    this.drawStageRings();
  }

  private syncSelected(): void {
    const nodes = this.state.nodes;
    if (!nodes.some((n: SoundfieldNodeState) => n.id === this.selectedId)) {
      const selfNode = nodes.find((n: SoundfieldNodeState) => n.isSelf);
      this.selectedId = selfNode ? selfNode.id : (nodes.length > 0 ? nodes[0].id : this.state.selfId);
    }
  }

  private selectedNode(): SoundfieldNodeState | null {
    const found = this.state.nodes.find((n: SoundfieldNodeState) => n.id === this.selectedId);
    if (found) return found;
    const selfNode = this.state.nodes.find((n: SoundfieldNodeState) => n.isSelf);
    return selfNode ?? (this.state.nodes.length > 0 ? this.state.nodes[0] : null);
  }

  private nearbyDevices(): LanDevice[] {
    const joined = new Set<string>();
    for (const n of this.state.nodes) joined.add(n.id);
    return this.devices.filter((d: LanDevice) => d.id.length > 0 && !joined.has(d.id));
  }

  private stageRadius(): number {
    return Math.max(58, Math.min(this.stageW * 0.35, this.stageH * 0.35));
  }

  private bannerText(): string {
    if (this.calibrating && this.calStatus.length > 0) return this.calStatus;
    if (this.state.syncState === 'checking' && this.state.syncText.length > 0) return this.state.syncText;
    return this.calStatus;
  }

  private ctxNodeLabel(): string {
    const found = this.state.nodes.find((n: SoundfieldNodeState) => n.id === this.ctxNodeId);
    if (!found) return '';
    return found.isSelf ? `${found.name} (本机)` : found.name;
  }

  private isCtxNodeSelf(): boolean {
    const found = this.state.nodes.find((n: SoundfieldNodeState) => n.id === this.ctxNodeId);
    return found ? found.isSelf : false;
  }

  private drawStageRings(): void {
    const w = this.stageW;
    const h = this.stageH;
    if (w <= 10 || h <= 10) return;
    const c = this.canvasCtx;
    c.clearRect(0, 0, w, h);
    const cx = w * 0.5;
    const cy = h * 0.50;
    const r = this.stageRadius();

    const fracs: number[] = [0.36, 0.68, 1.0];
    for (const f of fracs) {
      c.beginPath();
      c.arc(cx, cy, r * f, 0, Math.PI * 2);
      c.strokeStyle = f === 1.0 ? 'rgba(56,189,248,0.28)' : 'rgba(148,163,184,0.22)';
      c.lineWidth = f === 1.0 ? 1.4 : 1.0;
      c.stroke();
    }

    for (const n of this.state.nodes) {
      const px = cx + n.x * r;
      const py = cy + n.y * r;
      const sel = n.id === this.selectedId;
      c.beginPath();
      c.moveTo(cx, cy);
      c.lineTo(px, py);
      c.strokeStyle = n.isSelf ? SELF_BLUE : (sel ? 'rgba(255,255,255,0.68)' : 'rgba(148,163,184,0.34)');
      c.lineWidth = (n.isSelf || sel) ? 2.2 : 1.2;
      c.stroke();
    }
  }

  build() {
    Column({ space: 14 }) {
      if (this.bannerText().length > 0) {
        Text(this.bannerText())
          .fontSize(12.5)
          .fontColor(ACCENT)
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .borderRadius(14)
          .backgroundColor('#2238BDF8')
      }

      // Preset bar
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(SOUNDFIELD_PRESETS, (preset: SoundfieldPresetSpec) => {
          Button(preset.label)
            .attributeModifier(musicButtonPress)
            .height(32)
            .padding({ left: 12, right: 12 })
            .margin({ right: 8, bottom: 8 })
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.state.preset === preset.id ? '#081018' : TEXT)
            .backgroundColor(this.state.preset === preset.id ? ACCENT : $r('app.color.card_surface'))
            .borderRadius(16)
            .onClick(() => this.onApplyPreset(preset.id))
        }, (preset: SoundfieldPresetSpec) => preset.id)
      }.width('100%')

      // Interactive 2D Room Stage: Blue = THIS device (isSelf), white halo = currently editing
      Column({ space: 6 }) {
        Stack({ alignContent: Alignment.TopStart }) {
          Canvas(this.canvasCtx)
            .width('100%')
            .height('100%')
            .onReady(() => this.drawStageRings())

          Text('前方声场')
            .fontSize(11).fontColor(MUTED)
            .position({ x: this.stageW * 0.5 - 24, y: 6 })
          Text('后置环绕')
            .fontSize(11).fontColor(MUTED)
            .position({ x: this.stageW * 0.5 - 24, y: this.stageH - 18 })
          Text('左')
            .fontSize(11).fontColor(MUTED)
            .position({ x: 8, y: this.stageH * 0.50 - 7 })
          Text('右')
            .fontSize(11).fontColor(MUTED)
            .position({ x: this.stageW - 22, y: this.stageH * 0.50 - 7 })

          // Listener badge at center
          Stack() {
            Text('听众').fontSize(10.5).fontWeight(FontWeight.Medium).fontColor(TEXT)
          }
          .width(34).height(34).borderRadius(17)
          .backgroundColor($r('app.color.card_surface'))
          .border({ width: 1.4, color: '#5594A3B8' })
          .position({ x: this.stageW * 0.5 - 17, y: this.stageH * 0.50 - 17 })

          // Draggable device orbs
          ForEach(this.state.nodes, (node: SoundfieldNodeState) => {
            Column({ space: 2 }) {
              Stack() {
                Stack() {
                  Text(node.badge)
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(node.isSelf ? '#06131F' : TEXT)
                }
                .width(node.id === this.selectedId ? 42 : 38)
                .height(node.id === this.selectedId ? 42 : 38)
                .borderRadius(21)
                .backgroundColor(node.isSelf ? SELF_BLUE : $r('app.color.card_surface'))
                .border({
                  width: node.isSelf ? 2 : 1.5,
                  color: node.isSelf ? '#E0F2FE' : (node.status === 'connected' ? '#6694A3B8' : '#FBBF24'),
                })
              }
              .width(50)
              .height(50)
              .borderRadius(25)
              .border({
                width: node.id === this.selectedId ? 1.8 : 0,
                color: node.isSelf ? SELF_BLUE : TEXT,
                style: BorderStyle.Dashed,
              })
              Text(node.isSelf ? `${node.name.slice(0, 7)}(本机)` : node.name.slice(0, 8))
                .fontSize(10.5)
                .fontWeight(node.isSelf ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(node.isSelf ? SELF_BLUE : TEXT)
                .maxLines(1)
            }
            .width(80)
            .alignItems(HorizontalAlign.Center)
            .position({
              x: this.stageW * 0.5 + node.x * this.stageRadius() - 40,
              y: this.stageH * 0.50 + node.y * this.stageRadius() - 25,
            })
            .onClick(() => {
              this.selectedId = node.id;
              this.ctxNodeId = '';
              this.drawStageRings();
            })
            .onMouse((ev: MouseEvent) => {
              if (ev.button === MouseButton.Right && ev.action === MouseAction.Release) {
                this.selectedId = node.id;
                this.ctxNodeId = node.id;
                this.drawStageRings();
              }
            })
            .gesture(
              GestureGroup(GestureMode.Parallel,
                PanGesture({ distance: 2 })
                  .onActionStart(() => {
                    this.selectedId = node.id;
                    this.ctxNodeId = '';
                    this.draggingId = node.id;
                    this.dragStartX = node.x;
                    this.dragStartY = node.y;
                  })
                  .onActionUpdate((ev: GestureEvent) => {
                    if (this.draggingId !== node.id) return;
                    const r = this.stageRadius();
                    let nx = this.dragStartX + ev.offsetX / r;
                    let ny = this.dragStartY + ev.offsetY / r;
                    const d = Math.hypot(nx, ny);
                    if (d > 1) { nx /= d; ny /= d; }
                    nx = Math.round(nx * 100) / 100;
                    ny = Math.round(ny * 100) / 100;
                    const now = Date.now();
                    if (now - this.lastDragSendAt >= 65) {
                      this.lastDragSendAt = now;
                      this.onUpdateNode(node.id, { x: nx, y: ny, dragging: true });
                    }
                  })
                  .onActionEnd((ev: GestureEvent) => {
                    if (this.draggingId !== node.id) return;
                    this.draggingId = '';
                    const r = this.stageRadius();
                    let nx = this.dragStartX + ev.offsetX / r;
                    let ny = this.dragStartY + ev.offsetY / r;
                    const d = Math.hypot(nx, ny);
                    if (d > 1) { nx /= d; ny /= d; }
                    this.onUpdateNode(node.id, {
                      x: Math.round(nx * 100) / 100,
                      y: Math.round(ny * 100) / 100,
                      dragging: false,
                    });
                  }),
                LongPressGesture({ repeat: false, duration: 420 })
                  .onAction(() => {
                    this.selectedId = node.id;
                    this.ctxNodeId = node.id;
                    this.drawStageRings();
                  })
              )
            )
          }, (node: SoundfieldNodeState) => `${node.id}:${node.x}:${node.y}:${node.badge}:${node.status}:${node.isSelf}:${node.id === this.selectedId}`)
        }
        .width('100%')
        .height(266)
        .onAreaChange((_old: Area, area: Area) => {
          const nw = Number(area.width);
          const nh = Number(area.height);
          if (nw > 20 && nh > 20) {
            this.stageW = nw;
            this.stageH = nh;
            this.drawStageRings();
          }
        })

        if (this.ctxNodeId.length > 0 && this.state.nodes.some((n: SoundfieldNodeState) => n.id === this.ctxNodeId)) {
          Row({ space: 8 }) {
            Text(this.ctxNodeLabel())
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(TEXT)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            Button('刷新同步')
              .attributeModifier(musicButtonPress)
              .height(30).padding({ left: 10, right: 10 })
              .fontSize(12).fontColor(TEXT).backgroundColor('#22FFFFFF').borderRadius(15)
              .onClick(() => {
                this.ctxNodeId = '';
                this.onRecheck();
              })
            if (!this.isCtxNodeSelf()) {
              Button('移出')
                .attributeModifier(musicButtonPress)
                .height(30).padding({ left: 10, right: 10 })
                .fontSize(12).fontColor('#FF6B6B').backgroundColor('#22FF6B6B').borderRadius(15)
                .onClick(() => {
                  const id = this.ctxNodeId;
                  this.ctxNodeId = '';
                  this.onRemove(id);
                })
            }
            if (soundfieldIsActive(this.state)) {
              Button('退出声场')
                .attributeModifier(musicButtonPress)
                .height(30).padding({ left: 10, right: 10 })
                .fontSize(12).fontColor('#FF6B6B').backgroundColor('#22FF6B6B').borderRadius(15)
                .onClick(() => {
                  this.ctxNodeId = '';
                  this.onLeave();
                })
            }
            Button('×')
              .attributeModifier(musicButtonPress)
              .width(28).height(28).fontSize(14).fontColor(MUTED).backgroundColor('#18FFFFFF').borderRadius(14)
              .onClick(() => { this.ctxNodeId = ''; })
          }
          .width('100%')
          .padding({ left: 12, right: 10, top: 8, bottom: 8 })
          .borderRadius(14)
          .backgroundColor('#2638BDF8')
        }

        Text('蓝色圆球为本机 · 拖动摆位，右键或长按设备可刷新同步或退出')
          .fontSize(11.5)
          .fontColor(MUTED)
          .padding({ bottom: 4 })
      }
      .width('100%')
      .padding(8)
      .borderRadius(20)
      .backgroundColor($r('app.color.card_surface'))

      // Nearby LAN devices tray
      Column({ space: 8 }) {
        Text('附近可用设备').fontSize(12.5).fontWeight(FontWeight.Medium).fontColor(MUTED).width('100%')
        if (this.nearbyDevices().length === 0) {
          Text('未发现更多同局域网在线设备，请确认手机/平板/电脑连接同一 Wi‑Fi 且已打开 LxMine。')
            .fontSize(12.5).fontColor(MUTED).width('100%')
        } else {
          ForEach(this.nearbyDevices(), (dev: LanDevice) => {
            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text(dev.name || 'LxMine 设备').fontSize(14).fontWeight(FontWeight.Medium).fontColor(TEXT).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(`${sfPlatformLabel(dev.platform)} · ${dev.address}`).fontSize(12).fontColor(MUTED).maxLines(1)
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              Button('+ 加入声场')
                .attributeModifier(musicButtonPress)
                .height(32).padding({ left: 13, right: 13 })
                .fontSize(12.5).fontWeight(FontWeight.Medium)
                .fontColor('#081018').backgroundColor(ACCENT).borderRadius(16)
                .onClick(() => {
                  this.onInvite(dev.id);
                  this.selectedId = dev.id;
                })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 10, bottom: 10 })
            .borderRadius(14)
            .backgroundColor($r('app.color.card_surface'))
          }, (dev: LanDevice) => `${dev.id}:${dev.address}`)
        }
      }.width('100%')

      // Selected node tuning card
      if (this.selectedNode() !== null) {
        this.tuningCard(this.selectedNode() as SoundfieldNodeState)
      }

      // Room presets
      Column({ space: 8 }) {
        Text('房间方案预设').fontSize(12.5).fontWeight(FontWeight.Medium).fontColor(MUTED).width('100%')
        Row({ space: 8 }) {
          TextInput({ text: this.presetDraft, placeholder: '命名当前摆位（如：书房 2.0）' })
            .layoutWeight(1).height(40).fontSize(13)
            .onChange((v: string) => { this.presetDraft = v.slice(0, 24); })
          Button('保存方案')
            .attributeModifier(musicButtonPress)
            .height(40).padding({ left: 14, right: 14 })
            .fontSize(13).fontWeight(FontWeight.Medium)
            .fontColor(ACCENT).backgroundColor('#2264D2FF').borderRadius(14)
            .onClick(() => {
              this.onSaveRoomPreset(this.presetDraft);
              this.presetDraft = '';
            })
        }.width('100%')

        if (this.state.presets.length === 0) {
          Text('调整好设备摆位与延时后，可保存为房间方案，下次一键恢复。')
            .fontSize(12).fontColor(MUTED).width('100%')
        } else {
          ForEach(this.state.presets, (p: SoundfieldRoomPreset) => {
            Row({ space: 8 }) {
              Column({ space: 2 }) {
                Text(p.name).fontSize(14).fontWeight(FontWeight.Medium).fontColor(TEXT).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(`${p.nodes.length} 台设备`).fontSize(12).fontColor(MUTED)
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              Button('一键恢复')
                .attributeModifier(musicButtonPress)
                .height(32).padding({ left: 12, right: 12 })
                .fontSize(12).fontWeight(FontWeight.Medium)
                .fontColor('#081018').backgroundColor(ACCENT).borderRadius(16)
                .onClick(() => this.onApplyRoomPreset(p.id, p.name))
              Button('删除')
                .attributeModifier(musicButtonPress)
                .height(32).padding({ left: 10, right: 10 })
                .fontSize(12).fontColor(MUTED)
                .backgroundColor($r('app.color.card_surface')).borderRadius(16)
                .onClick(() => this.onDeleteRoomPreset(p.id))
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 10, bottom: 10 })
            .borderRadius(14)
            .backgroundColor($r('app.color.card_surface'))
          }, (p: SoundfieldRoomPreset) => p.id)
        }
      }.width('100%')

      if (soundfieldIsActive(this.state)) {
        Row({ space: 10 }) {
          Button('退出声场')
            .attributeModifier(musicButtonPress)
            .layoutWeight(1).height(44)
            .fontSize(14.5).fontWeight(FontWeight.Medium)
            .fontColor(TEXT).backgroundColor($r('app.color.card_surface')).borderRadius(16)
            .onClick(() => this.onLeave())
          Button('解散声场')
            .attributeModifier(musicButtonPress)
            .layoutWeight(1).height(44)
            .fontSize(14.5).fontWeight(FontWeight.Medium)
            .fontColor('#FF6B6B').backgroundColor('#24FF6B6B').borderRadius(16)
            .onClick(() => this.onDissolve())
        }.width('100%')
      }
    }.width('100%')
  }

  @Builder private tuningCard(sel: SoundfieldNodeState) {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(`${sel.name} (${sel.badge})`).fontSize(15).fontWeight(FontWeight.Medium).fontColor(TEXT).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(
            `${sfPlatformLabel(sel.platform)} · ${sel.isSelf ? '本机' : (sel.status === 'connected' ? (sel.rttMs > 0 ? `已同步 · RTT ${sel.rttMs}ms` : '已同步') : (sel.status === 'inviting' ? '连接加入中…' : '自动重连中…'))}`
          ).fontSize(12).fontColor(MUTED)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Button('试音')
          .attributeModifier(musicButtonPress)
          .height(32).padding({ left: 12, right: 12 })
          .fontSize(12.5).fontWeight(FontWeight.Medium)
          .fontColor(ACCENT).backgroundColor('#2264D2FF').borderRadius(16)
          .onClick(() => this.onChime(sel.id))
        if (this.state.nodes.length > 1) {
          Button(sel.isSelf ? '退出' : '移出')
            .attributeModifier(musicButtonPress)
            .height(32).padding({ left: 12, right: 12 })
            .fontSize(12.5).fontWeight(FontWeight.Medium)
            .fontColor('#FF6B6B').backgroundColor('#26FF6B6B').borderRadius(16)
            .onClick(() => {
              if (sel.isSelf) {
                this.onLeave();
              } else {
                this.onRemove(sel.id);
                this.selectedId = this.state.selfId;
              }
            })
        }
      }.width('100%')

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(ROLE_OPTIONS, (opt: RoleOption) => {
          Button(opt.label)
            .attributeModifier(musicButtonPress)
            .height(30).padding({ left: 10, right: 10 })
            .margin({ right: 6, bottom: 6 })
            .fontSize(12).fontWeight(FontWeight.Medium)
            .fontColor(sel.role === opt.id ? '#081018' : TEXT)
            .backgroundColor(sel.role === opt.id ? ACCENT : '#16FFFFFF')
            .borderRadius(15)
            .onClick(() => this.onUpdateNode(sel.id, { role: opt.id }))
        }, (opt: RoleOption) => opt.id)
      }.width('100%')

      Column({ space: 4 }) {
        Row() {
          Text('独立音量').fontSize(12.5).fontColor(MUTED).layoutWeight(1)
          Text(`${Math.round(sel.gain * 100)}%`).fontSize(12.5).fontWeight(FontWeight.Medium).fontColor(ACCENT)
        }.width('100%')
        SmoothSlider({
          value: Math.round(sel.gain * 100),
          min: 0,
          max: 150,
          step: 1,
          selectedColor: ACCENT,
          trackColor: '#38FFFFFF',
          thumbColor: TEXT,
          label: '独立音量',
          onLiveChange: (v: number) => this.onUpdateNode(sel.id, { gain: clampNum(Math.round(v) / 100, 0, 1.5), dragging: true }),
          onCommit: (v: number) => this.onUpdateNode(sel.id, { gain: clampNum(Math.round(v) / 100, 0, 1.5), dragging: false }),
        }).width('100%')
      }.width('100%')

      Column({ space: 6 }) {
        Row() {
          Text('延时微调').fontSize(12.5).fontColor(MUTED).layoutWeight(1)
          Text(`${Math.round(sel.delayMs) >= 0 ? '+' : ''}${Math.round(sel.delayMs)}ms`)
            .fontSize(12.5).fontWeight(FontWeight.Medium).fontColor(ACCENT)
        }.width('100%')
        SmoothSlider({
          value: Math.round(sel.delayMs),
          min: -180,
          max: 180,
          step: 1,
          selectedColor: ACCENT,
          trackColor: '#38FFFFFF',
          thumbColor: TEXT,
          label: '延时微调',
          onLiveChange: (v: number) => this.onUpdateNode(sel.id, { delayMs: Math.round(v), dragging: true }),
          onCommit: (v: number) => this.onUpdateNode(sel.id, { delayMs: Math.round(v), dragging: false }),
        }).width('100%')
        Row({ space: 6 }) {
          ForEach(DELAY_NUDGES, (nd: NudgeOption) => {
            Button(nd.label)
              .attributeModifier(musicButtonPress)
              .height(28).padding({ left: 9, right: 9 })
              .fontSize(11.5).fontColor(TEXT)
              .backgroundColor('#18FFFFFF').borderRadius(8)
              .onClick(() => {
                const next = nd.delta === 0 ? 0 : clampNum(Math.round(sel.delayMs) + nd.delta, -180, 180);
                this.onUpdateNode(sel.id, { delayMs: next, dragging: false });
              })
          }, (nd: NudgeOption) => nd.label)
        }.width('100%')
        if (sel.autoHaasDelayMs > 0.1) {
          Text(`距离自动补偿 +${sel.autoHaasDelayMs}ms`).fontSize(11.5).fontColor(ACCENT).width('100%')
        }
      }.width('100%')
    }
    .width('100%')
    .padding(14)
    .borderRadius(18)
    .backgroundColor($r('app.color.card_surface'))
  }
}

@Component
export struct SoundfieldInviteDialog {
  @Prop state: SoundfieldSnapshot = emptySoundfieldSnapshot();
  onRespond: (accept: boolean) => void = () => {};

  build() {
    if (this.state.pendingInvite !== null) {
      Stack({ alignContent: Alignment.Center }) {
        Column().width('100%').height('100%').backgroundColor('#66000000')
          .onClick(() => this.onRespond(false))
        Column({ space: 14 }) {
          Text('收到自组声场 Beta 邀请').fontSize(19).fontWeight(FontWeight.Bold).fontColor(TEXT).width('100%')
          Text(`「${this.state.pendingInvite.masterName}」邀请本机加入空间声场，加入后可从播放页右上角随时同步调节。`)
            .fontSize(14).fontColor(TEXT).width('100%')
          if (this.state.pendingInvite.songName) {
            Text(`正在播放：${this.state.pendingInvite.songName}${this.state.pendingInvite.songArtist ? ' - ' + this.state.pendingInvite.songArtist : ''}`)
              .fontSize(13).fontColor(ACCENT).width('100%')
          }
          Row({ space: 12 }) {
            Blank()
            Button('拒绝')
              .attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL)
              .fontColor(MUTED).onClick(() => this.onRespond(false))
            Button('加入声场')
              .attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL)
              .fontColor(ACCENT).onClick(() => this.onRespond(true))
          }.width('100%')
        }
        .width('86%').constraintSize({ maxWidth: 420 }).padding(22).borderRadius(24)
        .backgroundColor($r('app.color.card_surface'))
        .systemMaterial(musicMaterial())
      }
      .width('100%').height('100%')
    }
  }
}
