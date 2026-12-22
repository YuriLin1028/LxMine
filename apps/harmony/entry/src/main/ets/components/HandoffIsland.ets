import { curves } from '@kit.ArkUI';
import { LanDevice, LanPlaybackSummary } from '../services/LanDiscovery';
import { ACCENT, ON_ACCENT, devicePlatformName } from './Theme';
import { musicButtonPress } from './MaterialControls';

interface NormalizedLensRect {
  left: number;
  top: number;
  width: number;
  height: number;
}

/**
 * 跨设备局域网接续灵动岛（HarmonyOS 全形态自适应，紧贴前摄 + 支持多设备自由切换）：
 * - 按物理前摄直径自适应计算静息胶囊尺寸（仅留 ~2vp 贴合黑边，居中挖孔约 lensW+78 × lensH+4，绝不虚胖）；
 * - 同时有多台局域网设备播放或暂停时，静息态右上呈现数量角标，展开态顶部自动呈现设备切换胶囊条，可任选目标设备接续；
 * - 动效与 PC 端 1:1 统一：涌出/展开 500ms cubic-bezier(0.34, 1.38, 0.64, 1.0)，折叠/关闭 380ms cubic-bezier(0.24, 1.0, 0.38, 1.0)；
 * - 移动端显示期间自动通知宿主隐藏状态栏（并锁住 statusInset），展开态岛外任意点击/滑动即刻缩回静息胶囊。
 */
@Component
export struct HandoffIsland {
  @Prop @Watch('onPeersChanged') peers: LanDevice[] = [];
  @Prop openForSelection: boolean = false;
  @Prop @Watch('onFoldSignal') foldSignal: string = '';
  @Prop viewportWidth: number = 390;
  @Prop statusInset: number = 28;
  @Prop landscape: boolean = false;
  @Prop isPc: boolean = false;
  @Prop cutoutLeft: number = 0;
  @Prop cutoutTop: number = 0;
  @Prop cutoutWidth: number = 0;
  @Prop cutoutHeight: number = 0;
  @Prop light: boolean = false;
  @Prop islandAlign: string = 'auto';
  @Prop islandWidthDelta: number = 0;
  @Prop islandHeightDelta: number = 0;
  @Prop islandOffsetX: number = 0;
  @Prop islandOffsetY: number = 0;
  @Prop tuningPreview: boolean = false;
  onAccept: (peer: LanDevice) => void = () => {};
  onDismiss: (peers: LanDevice[]) => void = () => {};
  onActiveChanged: (visible: boolean) => void = () => {};
  onExpandedChanged: (expanded: boolean) => void = () => {};

  // 0 = 融入前摄隐藏态, 1 = 静息灵动胶囊, 2 = 展开接续大卡, 3 = 已接续成功反馈态
  @State private stage: number = 0;
  @State private isFolding: boolean = false;
  @State private dragging: boolean = false;
  @State private activePeers: LanDevice[] = [];
  @State private selectedPeerId: string = '';
  @State private eqTick: number = 0;
  @State private livePosMs: number = 0;
  @State private dragOffsetY: number = 0;
  @State private pcHoverExpanded: boolean = false;
  private tickTimer: number = -1;
  private enterTimer: number = -1;
  private hideCleanupTimer: number = -1;
  private successTimer: number = -1;
  private pcLeaveTimer: number = -1;
  private claimingPeerId: string = '';
  private closing: boolean = false;
  private lastReportedActive: boolean = false;
  private lastReportedExpanded: boolean = false;

  aboutToAppear(): void {
    this.syncFromPeers(false);
    this.startTimers();
  }

  aboutToDisappear(): void {
    if (this.tickTimer >= 0) clearInterval(this.tickTimer);
    if (this.enterTimer >= 0) clearTimeout(this.enterTimer);
    if (this.hideCleanupTimer >= 0) clearTimeout(this.hideCleanupTimer);
    if (this.successTimer >= 0) clearTimeout(this.successTimer);
    if (this.pcLeaveTimer >= 0) clearTimeout(this.pcLeaveTimer);
    this.tickTimer = -1;
    this.enterTimer = -1;
    this.hideCleanupTimer = -1;
    this.successTimer = -1;
    this.pcLeaveTimer = -1;
    this.reportExpanded(false);
    this.reportActive(false);
  }

  private reportActive(active: boolean): void {
    if (this.lastReportedActive === active) return;
    this.lastReportedActive = active;
    this.onActiveChanged(active);
  }

  private reportExpanded(expanded: boolean): void {
    if (this.lastReportedExpanded === expanded) return;
    this.lastReportedExpanded = expanded;
    this.onExpandedChanged(expanded);
  }

  private onFoldSignal(): void {
    if (this.stage !== 2 || !this.foldSignal) return;
    const parts = this.foldSignal.split(':');
    if (parts.length >= 3) {
      const tx = Number(parts[1]);
      const ty = Number(parts[2]);
      if (Number.isFinite(tx) && Number.isFinite(ty) && tx >= 0 && ty >= 0) {
        const x = this.boxX();
        const y = this.boxY();
        const w = this.boxW();
        const h = this.boxH();
        // 触点落在展开态灵动岛区域内（含 6vp 容错）时绝不收拢，保证岛内切换设备/滑动设备条顺畅不折叠
        if (tx >= x - 6 && tx <= x + w + 6 && ty >= y - 6 && ty <= y + h + 6) {
          return;
        }
      }
    }
    this.foldToCompact();
  }

  private startTimers(): void {
    if (this.tickTimer >= 0) return;
    this.tickTimer = setInterval(() => {
      const pb = this.curPb();
      if (this.stage === 0 || !pb) return;
      if (pb.playing) {
        this.eqTick = (this.eqTick + 1) % 6;
      }
      if (this.stage === 2) {
        this.livePosMs = this.computeLivePosMs(pb);
      }
    }, 420);
  }

  private computeLivePosMs(pb: LanPlaybackSummary): number {
    if (!pb.playing) return Math.max(0, pb.positionMs);
    const recv = pb.receivedAt ?? pb.updatedAt;
    const raw = pb.positionMs + (pb.peerClockAgeMs ?? 0) + Math.max(0, Date.now() - recv);
    return pb.durationMs > 0 ? Math.min(pb.durationMs, raw) : Math.max(0, raw);
  }

  private onPeersChanged(): void {
    this.syncFromPeers(true);
  }

  private curPeer(): LanDevice | null {
    if (!this.activePeers.length) return null;
    if (this.selectedPeerId) {
      for (const p of this.activePeers) {
        if (p.id === this.selectedPeerId && p.playback) return p;
      }
    }
    return this.activePeers[0] ?? null;
  }

  private curPb(): LanPlaybackSummary | null {
    return this.curPeer()?.playback ?? null;
  }

  private curPlaying(): boolean {
    return this.curPb()?.playing === true;
  }

  private hasMultiplePeers(): boolean {
    return this.activePeers.length > 1;
  }

  private selectPeer(peer: LanDevice): void {
    if (!peer || !peer.playback) return;
    this.selectedPeerId = peer.id;
    this.livePosMs = this.computeLivePosMs(peer.playback);
  }

  private syncFromPeers(animated: boolean): void {
    if (this.stage === 3) {
      return;
    }
    const valid: LanDevice[] = [];
    for (const dev of (this.peers ?? [])) {
      if (dev && dev.playback && dev.playback.id && dev.playback.name) {
        valid.push(dev);
      }
    }
    if (valid.length > 0) {
      if (this.hideCleanupTimer >= 0) {
        clearTimeout(this.hideCleanupTimer);
        this.hideCleanupTimer = -1;
      }
      this.closing = false;
      const wasHidden = this.stage === 0 || this.activePeers.length === 0;
      this.activePeers = valid;
      if (!this.selectedPeerId || !valid.some((p: LanDevice) => p.id === this.selectedPeerId)) {
        this.selectedPeerId = valid[0].id;
      }
      const cur = this.curPeer();
      if (cur && cur.playback) {
        this.livePosMs = this.computeLivePosMs(cur.playback);
      }
      if (wasHidden) {
        this.dragOffsetY = 0;
        this.isFolding = false;
        this.reportActive(true);
        if (this.enterTimer >= 0) {
          clearTimeout(this.enterTimer);
          this.enterTimer = -1;
        }
        if (animated) {
          this.stage = 0;
          this.enterTimer = setTimeout(() => {
            this.enterTimer = -1;
            if (!this.activePeers.length || this.closing || this.stage !== 0) return;
            this.isFolding = false;
            this.stage = 1;
            if (this.openForSelection) this.expand();
          }, 28);
        } else {
          this.isFolding = false;
          this.stage = 1;
          if (this.openForSelection) this.expand();
        }
      }
    } else if (!this.closing && (this.stage !== 0 || this.activePeers.length > 0)) {
      this.collapseToHidden(false);
    }
  }

  private hasTopCutout(): boolean {
    if (this.isPc || this.landscape) return false;
    return this.cutoutWidth >= 10 &&
      this.cutoutHeight >= 10 &&
      this.cutoutTop >= 0 &&
      this.cutoutTop <= 44 &&
      this.cutoutWidth < this.viewportWidth * 0.55;
  }

  /**
   * 规范化物理前摄镜头矩形：
   * - 当 rawT >= 3（来自 display.getCutoutInfo 的真实硬件坐标）时 100% 保持原中心与边界不偏移；
   * - 仅当 rawT < 3（兜底 TYPE_CUTOUT 避让区含顶部黑边时）按宽高校准，且不再人为上移 -1.5vp。
   */
  private lensRect(): NormalizedLensRect {
    const rawL = this.cutoutLeft;
    const rawT = this.cutoutTop;
    const rawW = this.cutoutWidth;
    const rawH = this.cutoutHeight;
    if (rawT >= 3) {
      const lensW = Math.max(14, Math.min(148, rawW));
      const lensH = Math.max(14, Math.min(34, rawH));
      return {
        left: rawL + (rawW - lensW) / 2,
        top: rawT + (rawH - lensH) / 2,
        width: lensW,
        height: lensH
      };
    }
    const bottom = rawT + rawH;
    let lensH = rawH;
    let lensTop = rawT;
    if (rawW <= 38 && rawH > rawW * 1.12) {
      lensH = Math.max(18, Math.min(28, rawW));
      lensTop = Math.max(4, bottom - lensH);
    } else if (rawW > 38 && rawH > 30) {
      lensH = Math.max(20, Math.min(28, rawH * 0.72));
      lensTop = Math.max(4, bottom - lensH);
    } else {
      lensH = Math.max(16, Math.min(32, rawH));
      lensTop = Math.max(4, rawT);
    }
    const lensW = rawW <= 38 ? Math.max(16, Math.min(34, rawW)) : Math.min(148, rawW);
    const lensLeft = rawL + (rawW - lensW) / 2;
    return { left: lensLeft, top: lensTop, width: lensW, height: lensH };
  }

  private hardwareCutoutAlign(): string {
    if (!this.hasTopCutout()) return 'top-center';
    const lens = this.lensRect();
    const cx = lens.left + lens.width / 2;
    const mid = this.viewportWidth / 2;
    if (Math.abs(cx - mid) <= 28) return 'center';
    return cx < mid ? 'left' : 'right';
  }

  private cutoutAlign(): string {
    if (this.islandAlign === 'left' || this.islandAlign === 'center' || this.islandAlign === 'right') {
      return this.islandAlign;
    }
    return this.hardwareCutoutAlign();
  }

  private compactHeight(): number {
    const base = this.hasTopCutout()
      ? Math.max(31, Math.min(37, this.lensRect().height + 9))
      : 34;
    return Math.max(24, Math.min(58, base + this.islandHeightDelta));
  }

  private compactCoverSize(): number {
    return Math.max(14, Math.min(42, Math.round(this.compactHeight() * 0.68)));
  }

  private eqScale(): number {
    return Math.max(0.72, Math.min(1.85, this.compactHeight() / 32));
  }

  private eqBarWidth(): number {
    return Math.max(1.5, Math.round(2.1 * this.eqScale() * 2) / 2);
  }

  private eqBarGap(): number {
    return Math.max(1.5, Math.round(2 * this.eqScale() * 2) / 2);
  }

  private eqBoxHeight(): number {
    return Math.max(10, Math.round(13 * this.eqScale()));
  }

  private eqPausedHeight(): number {
    return Math.max(6, Math.round(9 * this.eqScale()));
  }

  private topAnchorY(): number {
    let baseY: number;
    if (this.hasTopCutout()) {
      const lens = this.lensRect();
      const cCenterY = lens.top + lens.height / 2;
      baseY = Math.max(2, cCenterY - this.compactHeight() / 2);
    } else if (this.isPc) {
      baseY = 8;
    } else {
      baseY = Math.max(8, Math.round(this.statusInset * 0.22) + 4);
    }
    return Math.max(0, Math.min(120, baseY + this.islandOffsetY));
  }

  private compactWidth(): number {
    const vw = Math.max(320, this.viewportWidth);
    const h = this.compactHeight();
    const s = this.eqScale();
    const multiExtra = this.hasMultiplePeers() ? Math.round(18 * Math.sqrt(s)) : 0;
    let minW: number;
    let baseW: number;
    if (this.hasTopCutout()) {
      const lens = this.lensRect();
      const align = this.cutoutAlign();
      if (align === 'center') {
        minW = Math.max(84, Math.ceil(h * 2 + lens.width + 8 + multiExtra));
        baseW = lens.width + 96 + multiExtra;
      } else {
        // 左侧/右侧挖孔：摄像头一端作纯黑端点不放内容，所有内容集中在另一侧，紧凑不虚胖
        const sideClear = Math.max(h, h / 2 + lens.width / 2 + 4);
        minW = Math.max(84, Math.ceil(sideClear + h + Math.ceil(16 * s) + 6 + multiExtra));
        baseW = lens.width + 76 + multiExtra;
      }
    } else {
      minW = Math.max(120, Math.ceil(h + Math.ceil(16 * s) + 74 + multiExtra));
      baseW = 212 + multiExtra;
    }
    const maxW = Math.max(minW, vw - 20);
    return Math.max(minW, Math.min(maxW, baseW + this.islandWidthDelta));
  }

  private expandedWidth(): number {
    const vw = Math.max(320, this.viewportWidth);
    return Math.min(vw - 24, 344);
  }

  private expandedTopPad(): number {
    if (!this.hasTopCutout()) return 14;
    const lens = this.lensRect();
    const lensBottomLocal = (lens.top + lens.height) - this.topAnchorY();
    return Math.max(14, lensBottomLocal + 9);
  }

  private expandedHeight(): number {
    return this.expandedTopPad() + (this.hasMultiplePeers() ? 168 : 134);
  }

  private successWidth(): number {
    const vw = Math.max(320, this.viewportWidth);
    if (this.hasTopCutout()) {
      const lens = this.lensRect();
      if (this.cutoutAlign() === 'center') {
        return Math.min(Math.max(152, vw - 60), lens.width + 132);
      }
      return Math.min(Math.max(118, vw - 32), lens.width + 102);
    }
    return 188;
  }

  private successHeight(): number {
    return this.compactHeight();
  }

  private boxW(): number {
    if (this.stage === 0) {
      if (this.hasTopCutout()) {
        const lens = this.lensRect();
        return Math.max(this.compactHeight(), lens.width + 9);
      }
      return 56;
    }
    if (this.stage === 2) return this.expandedWidth();
    if (this.stage === 3) return this.successWidth();
    return this.compactWidth();
  }

  private boxH(): number {
    if (this.stage === 0) return this.compactHeight();
    if (this.stage === 2) return this.expandedHeight();
    if (this.stage === 3) return this.successHeight();
    return this.compactHeight();
  }

  private boxX(): number {
    const vw = Math.max(320, this.viewportWidth);
    const w = this.boxW();
    const align = this.cutoutAlign();
    let baseX: number;
    if (!this.hasTopCutout()) {
      if (this.stage === 2) {
        baseX = (vw - w) / 2;
      } else if (align === 'left') {
        baseX = 14;
      } else if (align === 'right') {
        baseX = vw - w - 14;
      } else {
        baseX = (vw - w) / 2;
      }
    } else {
      const lens = this.lensRect();
      const hwAlign = this.hardwareCutoutAlign();
      const cx = lens.left + lens.width / 2;
      const halfCap = this.compactHeight() / 2;
      if (align === 'center') {
        const anchorCx = hwAlign === 'center' ? cx : (vw / 2);
        baseX = Math.max(10, Math.min(vw - w - 10, anchorCx - w / 2));
      } else if (align === 'left') {
        const concentricLeft = hwAlign === 'left' ? Math.max(2, cx - halfCap) : 12;
        if (this.stage === 2) {
          baseX = Math.max(6, Math.min(vw - w - 6, Math.min(concentricLeft, (vw - w) / 2)));
        } else {
          baseX = Math.max(2, Math.min(vw - w - 6, concentricLeft));
        }
      } else {
        const concentricRight = hwAlign === 'right' ? Math.min(vw - 2, cx + halfCap) : (vw - 12);
        const rawX = concentricRight - w;
        if (this.stage === 2) {
          baseX = Math.max(6, Math.min(vw - w - 6, Math.max(rawX, (vw - w) / 2)));
        } else {
          baseX = Math.max(6, Math.min(vw - w - 2, rawX));
        }
      }
    }
    if (this.stage === 2) {
      return Math.max(6, Math.min(Math.max(6, vw - w - 6), baseX));
    }
    return Math.max(0, Math.min(Math.max(0, vw - w), baseX + this.islandOffsetX));
  }

  private boxY(): number {
    const expandLift = this.stage === 2 && !this.hasTopCutout() ? 4 : 0;
    return this.topAnchorY() + expandLift + Math.min(10, Math.max(-24, this.dragOffsetY));
  }

  private boxRadius(): number {
    if (this.stage === 2) return 26;
    return this.boxH() / 2;
  }

  private expand(): void {
    const pb = this.curPb();
    if (!pb || this.stage === 3 || this.closing) return;
    this.livePosMs = this.computeLivePosMs(pb);
    this.dragOffsetY = 0;
    this.isFolding = false;
    this.stage = 2;
    this.reportExpanded(true);
  }

  private foldToCompact(): void {
    if (this.stage !== 2) return;
    this.pcHoverExpanded = false;
    this.dragOffsetY = 0;
    this.isFolding = true;
    this.stage = 1;
    this.reportExpanded(false);
  }

  private collapseToHidden(notifyDismiss: boolean): void {
    if (this.closing && this.stage === 0) return;
    const targets = this.activePeers.slice();
    this.closing = true;
    this.pcHoverExpanded = false;
    this.reportExpanded(false);
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.pcLeaveTimer >= 0) {
      clearTimeout(this.pcLeaveTimer);
      this.pcLeaveTimer = -1;
    }
    this.dragOffsetY = 0;
    this.isFolding = true;
    this.stage = 0;
    if (notifyDismiss && targets.length > 0) {
      this.onDismiss(targets);
    }
    if (this.hideCleanupTimer >= 0) clearTimeout(this.hideCleanupTimer);
    this.hideCleanupTimer = setTimeout(() => {
      this.hideCleanupTimer = -1;
      if (this.stage === 0) {
        this.activePeers = [];
        this.selectedPeerId = '';
        this.closing = false;
        this.reportActive(false);
      }
    }, 420);
  }

  private handleAccept(): void {
    const target = this.curPeer();
    if (!target || !target.playback || this.claimingPeerId === target.id) return;
    this.claimingPeerId = target.id;
    this.closing = false;
    this.reportExpanded(false);
    this.dragOffsetY = 0;
    this.isFolding = false;
    this.stage = 3;
    this.onAccept(target);
    if (this.successTimer >= 0) clearTimeout(this.successTimer);
    this.successTimer = setTimeout(() => {
      this.successTimer = -1;
      this.claimingPeerId = '';
      this.collapseToHidden(false);
    }, 960);
  }

  private eqBarHeight(index: number): number {
    const pattern: number[] = [5, 11, 7, 12, 6, 10];
    return Math.max(3, Math.round(pattern[(this.eqTick + index * 2) % pattern.length] * this.eqScale()));
  }

  private formatTime(ms: number): string {
    const totalSec = Math.max(0, Math.floor(ms / 1000));
    const min = Math.floor(totalSec / 60);
    const sec = totalSec % 60;
    return `${min}:${sec < 10 ? '0' : ''}${sec}`;
  }

  private progressRatio(pb: LanPlaybackSummary): number {
    if (!pb.durationMs || pb.durationMs <= 0) return 0;
    return Math.max(0, Math.min(1, this.livePosMs / pb.durationMs));
  }

  private surfaceBgColor(): ResourceColor {
    if (this.hasTopCutout()) return '#000000';
    return this.light ? '#EAF6F8FC' : '#E410131A';
  }

  private primaryTextColor(): ResourceColor {
    if (this.hasTopCutout()) return '#FFFFFF';
    return this.light ? '#10141C' : '#FFFFFF';
  }

  private mutedTextColor(): ResourceColor {
    if (this.hasTopCutout()) return '#A8FFFFFF';
    return this.light ? '#8810141C' : '#99FFFFFF';
  }

  private subtleBtnBg(): ResourceColor {
    if (this.hasTopCutout()) return '#24FFFFFF';
    return this.light ? '#140F172A' : '#1EFFFFFF';
  }

  private islandBorderColor(): ResourceColor {
    if (this.hasTopCutout()) return '#26FFFFFF';
    return this.light ? '#220F172A' : '#26FFFFFF';
  }

  @Builder private eqBars() {
    if (this.curPlaying()) {
      Row({ space: this.eqBarGap() }) {
        Column().width(this.eqBarWidth()).height(this.eqBarHeight(0)).borderRadius(this.eqBarWidth() / 2).backgroundColor(ACCENT)
          .animation({ duration: 220, curve: Curve.EaseInOut })
        Column().width(this.eqBarWidth()).height(this.eqBarHeight(1)).borderRadius(this.eqBarWidth() / 2).backgroundColor(ACCENT)
          .animation({ duration: 220, curve: Curve.EaseInOut })
        Column().width(this.eqBarWidth()).height(this.eqBarHeight(2)).borderRadius(this.eqBarWidth() / 2).backgroundColor(ACCENT)
          .animation({ duration: 220, curve: Curve.EaseInOut })
      }.height(this.eqBoxHeight()).alignItems(VerticalAlign.Center)
    } else {
      Row({ space: this.eqBarGap() }) {
        Column().width(this.eqBarWidth()).height(this.eqPausedHeight()).borderRadius(this.eqBarWidth() / 2).backgroundColor('#F59E0B')
        Column().width(this.eqBarWidth()).height(this.eqPausedHeight()).borderRadius(this.eqBarWidth() / 2).backgroundColor('#F59E0B')
      }.height(this.eqBoxHeight()).alignItems(VerticalAlign.Center)
    }
  }

  @Builder private multiCountBadge() {
    if (this.hasMultiplePeers()) {
      Text(`${this.activePeers.length}`)
        .fontSize(Math.max(8.5, Math.min(12.5, Math.round(9.5 * Math.sqrt(this.eqScale()) * 2) / 2)))
        .fontWeight(FontWeight.Bold)
        .fontColor(ACCENT)
        .backgroundColor('#2864D2FF')
        .borderRadius(Math.max(6, Math.round(7 * Math.sqrt(this.eqScale()))))
        .padding({
          left: Math.max(4, Math.round(4.5 * Math.sqrt(this.eqScale()) * 2) / 2),
          right: Math.max(4, Math.round(4.5 * Math.sqrt(this.eqScale()) * 2) / 2),
          top: 1,
          bottom: 1
        })
        .maxLines(1)
    }
  }

  @Builder private miniCover(size: number, radius: number) {
    Stack({ alignContent: Alignment.Center }) {
      if (this.curPb()?.coverUrl) {
        Image(this.curPb()?.coverUrl ?? '')
          .width(size).height(size).borderRadius(radius)
          .objectFit(ImageFit.Cover)
      } else {
        Column() {
          Image($r('app.media.ic_src_lm')).width(size * 0.62).height(size * 0.62).borderRadius(radius * 0.5)
        }
          .width(size).height(size).borderRadius(radius)
          .backgroundColor('#2264D2FF')
          .justifyContent(FlexAlign.Center)
      }
    }
      .width(size).height(size).borderRadius(radius)
      .border({ width: 0.75, color: this.curPlaying() ? '#6664D2FF' : '#28FFFFFF' })
  }

  @Builder private compactContent() {
    if (this.hasTopCutout() && this.cutoutAlign() === 'center') {
      // 同心对称灵动胶囊：左半圆帽（H×H）居中承载封面，右半圆帽（H+multiExtra × H）镜像居中承载波形，
      // 封面圆心、前摄圆心、波形中心三点严格落在胶囊水平中轴线（y = compactH / 2）上。
      Row() {
        Stack({ alignContent: Alignment.Center }) {
          this.miniCover(this.compactCoverSize(), this.compactCoverSize() / 2)
        }
          .width(this.compactHeight())
          .height(this.compactHeight())

        Column().layoutWeight(1).height(1)

        Row({ space: 4 }) {
          this.eqBars()
          this.multiCountBadge()
        }
          .width(this.compactHeight() + (this.hasMultiplePeers() ? Math.round(18 * Math.sqrt(this.eqScale())) : 0))
          .height(this.compactHeight())
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
      }
        .width(this.compactWidth())
        .height(this.compactHeight())
        .alignItems(VerticalAlign.Center)
    } else if (this.hasTopCutout() && this.cutoutAlign() === 'left') {
      // 左孔：左端为摄像头纯黑端点不放任何内容，波形与圆形封面统一收敛在右侧，且封面同心贴合右半圆帽
      Row() {
        Column().width(Math.max(this.compactHeight(), this.compactHeight() / 2 + this.lensRect().width / 2 + 4)).height(1)
        Row({ space: 6 }) {
          this.multiCountBadge()
          this.eqBars()
        }
          .layoutWeight(1)
          .height(this.compactHeight())
          .justifyContent(FlexAlign.End)
          .alignItems(VerticalAlign.Center)
          .padding({ right: 2 })
        Stack({ alignContent: Alignment.Center }) {
          this.miniCover(this.compactCoverSize(), this.compactCoverSize() / 2)
        }
          .width(this.compactHeight())
          .height(this.compactHeight())
      }
        .width(this.compactWidth())
        .height(this.compactHeight())
        .alignItems(VerticalAlign.Center)
    } else if (this.hasTopCutout() && this.cutoutAlign() === 'right') {
      // 右孔：右端为摄像头纯黑端点不放任何内容，圆形封面同心贴合左半圆帽、波形紧邻其右侧
      Row() {
        Stack({ alignContent: Alignment.Center }) {
          this.miniCover(this.compactCoverSize(), this.compactCoverSize() / 2)
        }
          .width(this.compactHeight())
          .height(this.compactHeight())
        Row({ space: 6 }) {
          this.eqBars()
          this.multiCountBadge()
        }
          .layoutWeight(1)
          .height(this.compactHeight())
          .justifyContent(FlexAlign.Start)
          .alignItems(VerticalAlign.Center)
          .padding({ left: 2 })
        Column().width(Math.max(this.compactHeight(), this.compactHeight() / 2 + this.lensRect().width / 2 + 4)).height(1)
      }
        .width(this.compactWidth())
        .height(this.compactHeight())
        .alignItems(VerticalAlign.Center)
    } else {
      Row({ space: Math.max(6, Math.round(7 * Math.sqrt(this.eqScale()))) }) {
        this.miniCover(this.compactCoverSize(), this.compactCoverSize() / 2)
        Column({ space: 0.5 }) {
          Text(this.curPb()?.name ?? '')
            .fontSize(Math.max(10.5, Math.min(13.5, Math.round(11.5 * Math.sqrt(this.eqScale()) * 2) / 2)))
            .fontWeight(FontWeight.Medium).fontColor(this.primaryTextColor())
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(`${this.curPeer()?.name ?? '设备'} · ${this.curPlaying() ? '正在播放' : '已暂停'}`)
            .fontSize(Math.max(8.5, Math.min(11, Math.round(9.5 * Math.sqrt(this.eqScale()) * 2) / 2)))
            .fontColor(this.mutedTextColor())
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.Center).layoutWeight(1)
        this.eqBars()
        this.multiCountBadge()
      }
        .width(this.compactWidth())
        .height(this.compactHeight())
        .padding({
          left: Math.max(4, Math.round((this.compactHeight() - this.compactCoverSize()) / 2)),
          right: Math.max(9, Math.round(11 * Math.sqrt(this.eqScale())))
        })
        .alignItems(VerticalAlign.Center)
    }
  }

  @Builder private expandedContent() {
    Column({ space: 10 }) {
      Row({ space: 6 }) {
        Column().width(7).height(7).borderRadius(3.5)
          .backgroundColor(this.curPlaying() ? '#34D399' : '#F59E0B')
        Text(
          this.hasMultiplePeers()
            ? `多设备可接续 · ${this.activePeers.length} 台在线`
            : `来自 ${this.curPeer()?.name ?? '设备'} (${devicePlatformName(this.curPeer()?.platform ?? '')}) · ${this.curPlaying() ? '正在播放' : '已暂停'}`
        )
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.mutedTextColor())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text('✕')
          .fontSize(12)
          .fontColor(this.mutedTextColor())
          .padding({ left: 6, right: 2, top: 2, bottom: 2 })
          .onClick(() => this.collapseToHidden(true))
      }.width('100%').height(18).alignItems(VerticalAlign.Center)

      if (this.hasMultiplePeers()) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.activePeers, (dev: LanDevice) => {
              Row({ space: 5 }) {
                Column().width(6).height(6).borderRadius(3)
                  .backgroundColor(dev.playback?.playing ? '#34D399' : '#F59E0B')
                Text(dev.name || devicePlatformName(dev.platform))
                  .fontSize(11)
                  .fontWeight(this.curPeer()?.id === dev.id ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.curPeer()?.id === dev.id ? ACCENT : this.primaryTextColor())
                  .maxLines(1)
                  .constraintSize({ maxWidth: 112 })
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
                .height(24)
                .padding({ left: 9, right: 9 })
                .borderRadius(12)
                .backgroundColor(this.curPeer()?.id === dev.id ? '#2864D2FF' : this.subtleBtnBg())
                .border({
                  width: 0.75,
                  color: this.curPeer()?.id === dev.id ? '#8864D2FF' : '#00000000'
                })
                .alignItems(VerticalAlign.Center)
                .onClick(() => this.selectPeer(dev))
            }, (dev: LanDevice) => dev.id)
          }
        }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
          .height(24)
      }

      Row({ space: 12 }) {
        this.miniCover(46, 11)
        Column({ space: 4 }) {
          Text(this.curPb()?.name ?? '')
            .fontSize(14.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.primaryTextColor())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Row({ space: 6 }) {
            Text(this.curPb()?.singer || '未知歌手')
              .fontSize(11.5)
              .fontColor(this.mutedTextColor())
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            if ((this.curPb()?.durationMs ?? 0) > 0) {
              Text(`${this.formatTime(this.livePosMs)} / ${this.formatTime(this.curPb()?.durationMs ?? 0)}`)
                .fontSize(10.5)
                .fontColor(this.mutedTextColor())
                .maxLines(1)
            }
          }.width('100%')
          if ((this.curPb()?.durationMs ?? 0) > 0) {
            Stack({ alignContent: Alignment.Start }) {
              Row().width('100%').height(3).borderRadius(1.5).backgroundColor('#28FFFFFF')
              Row()
                .width(`${Math.round(this.progressRatio(this.curPb()!) * 100)}%`)
                .height(3).borderRadius(1.5).backgroundColor(ACCENT)
                .animation({ duration: 360, curve: Curve.Linear })
            }.width('100%').height(4)
          }
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      }.width('100%').height(48).alignItems(VerticalAlign.Center)

      Row({ space: 10 }) {
        Button('接续播放').attributeModifier(musicButtonPress)
          .fontSize(13).fontWeight(FontWeight.Medium).fontColor(ON_ACCENT)
          .backgroundColor(ACCENT).borderRadius(18).height(35).layoutWeight(1)
          .onClick(() => this.handleAccept())
        Button('关闭').attributeModifier(musicButtonPress)
          .fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.primaryTextColor())
          .backgroundColor(this.subtleBtnBg()).borderRadius(18).height(35).width(80)
          .onClick(() => this.collapseToHidden(true))
      }.width('100%').height(35)
    }
      .width(this.expandedWidth())
      .height(this.expandedHeight())
      .padding({
        left: 15,
        right: 15,
        top: this.expandedTopPad(),
        bottom: 12
      })
      .justifyContent(FlexAlign.Start)
  }

  @Builder private successContent() {
    if (this.hasTopCutout() && this.cutoutAlign() === 'center') {
      Row() {
        Row() {
          Text('✓').fontSize(13).fontWeight(FontWeight.Bold).fontColor('#34D399')
        }.padding({ left: 10 }).alignItems(VerticalAlign.Center).layoutWeight(1)

        Column().width(Math.max(26, this.lensRect().width + 10)).height(1)

        Row() {
          Text('已接续').fontSize(11).fontWeight(FontWeight.Medium).fontColor('#34D399').maxLines(1)
        }.padding({ right: 10 }).justifyContent(FlexAlign.End).alignItems(VerticalAlign.Center).layoutWeight(1)
      }
        .width(this.successWidth())
        .height(this.successHeight())
        .alignItems(VerticalAlign.Center)
    } else if (this.hasTopCutout() && this.cutoutAlign() === 'left') {
      Row({ space: 5 }) {
        Column().width(Math.max(this.compactHeight(), this.compactHeight() / 2 + this.lensRect().width / 2 + 4)).height(1)
        Row({ space: 5 }) {
          Text('✓').fontSize(12.5).fontWeight(FontWeight.Bold).fontColor('#34D399')
          Text('已接续').fontSize(11).fontWeight(FontWeight.Medium).fontColor('#34D399').maxLines(1)
        }.layoutWeight(1).justifyContent(FlexAlign.End).alignItems(VerticalAlign.Center).padding({ right: 12 })
      }
        .width(this.successWidth())
        .height(this.successHeight())
        .alignItems(VerticalAlign.Center)
    } else if (this.hasTopCutout() && this.cutoutAlign() === 'right') {
      Row({ space: 5 }) {
        Row({ space: 5 }) {
          Text('✓').fontSize(12.5).fontWeight(FontWeight.Bold).fontColor('#34D399')
          Text('已接续').fontSize(11).fontWeight(FontWeight.Medium).fontColor('#34D399').maxLines(1)
        }.layoutWeight(1).justifyContent(FlexAlign.Start).alignItems(VerticalAlign.Center).padding({ left: 12 })
        Column().width(Math.max(this.compactHeight(), this.compactHeight() / 2 + this.lensRect().width / 2 + 4)).height(1)
      }
        .width(this.successWidth())
        .height(this.successHeight())
        .alignItems(VerticalAlign.Center)
    } else {
      Row({ space: 6 }) {
        Text('✓').fontSize(13).fontWeight(FontWeight.Bold).fontColor('#34D399')
        Text('已接续至本机播放').fontSize(11.5).fontWeight(FontWeight.Medium).fontColor(this.primaryTextColor()).maxLines(1)
      }
        .width(this.successWidth())
        .height(this.successHeight())
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.activePeers.length > 0 && this.curPb() !== null) {
        Stack({ alignContent: Alignment.Top }) {
          Stack({ alignContent: Alignment.Center }) {
            this.compactContent()
          }
            .width(this.compactWidth())
            .height(this.compactHeight())
            .opacity(this.stage === 1 ? 1 : 0)
            .animation({
              duration: this.stage === 1 ? 160 : 95,
              delay: this.stage === 1 ? 55 : 0,
              curve: Curve.EaseOut
            })
            .hitTestBehavior(HitTestMode.None)

          Stack({ alignContent: Alignment.TopStart }) {
            this.expandedContent()
          }
            .width(this.expandedWidth())
            .height(this.expandedHeight())
            .opacity(this.stage === 2 ? 1 : 0)
            .animation({
              duration: this.stage === 2 ? 180 : 95,
              delay: this.stage === 2 ? 60 : 0,
              curve: Curve.EaseOut
            })
            .hitTestBehavior(this.stage === 2 ? HitTestMode.Default : HitTestMode.None)

          Stack({ alignContent: Alignment.Center }) {
            this.successContent()
          }
            .width(this.successWidth())
            .height(this.successHeight())
            .opacity(this.stage === 3 ? 1 : 0)
            .animation({
              duration: this.stage === 3 ? 160 : 95,
              delay: this.stage === 3 ? 50 : 0,
              curve: Curve.EaseOut
            })
            .hitTestBehavior(HitTestMode.None)

          // 描边作为独立叠层绘制，不占用外层 Stack 布局高度，确保缩小态内容严格贴合水平中轴线零偏移
          Column()
            .width('100%')
            .height('100%')
            .borderRadius(this.boxRadius())
            .border({ width: 0.75, color: this.islandBorderColor() })
            .hitTestBehavior(HitTestMode.None)
        }
          .width(this.boxW())
          .height(this.boxH())
          .position({ x: this.boxX(), y: this.boxY() })
          .borderRadius(this.boxRadius())
          .scale({
            x: this.stage === 0 ? 0.80 : 1,
            y: this.stage === 0 ? 0.88 : 1,
            centerX: '50%',
            centerY: '0%'
          })
          .shadow({
            radius: this.stage === 2 ? 28 : 12,
            color: this.light && !this.hasTopCutout() ? '#240F172A' : '#66000000',
            offsetX: 0,
            offsetY: this.stage === 2 ? 10 : 4
          })
          .animation({
            duration: this.dragging ? 0 : (this.tuningPreview && this.stage === 1 ? 75 : (this.isFolding ? 380 : 500)),
            curve: this.tuningPreview && this.stage === 1
              ? Curve.EaseOut
              : (this.isFolding
                ? curves.cubicBezierCurve(0.24, 1.0, 0.38, 1.0)
                : curves.cubicBezierCurve(0.34, 1.38, 0.64, 1.0))
          })
          .opacity(this.stage === 0 ? 0 : 1)
          .animation({
            duration: this.stage === 0 ? 200 : 160,
            delay: this.stage === 0 ? 160 : 0,
            curve: Curve.EaseOut
          })
          .backgroundColor(this.surfaceBgColor())
          .backgroundBlurStyle(this.hasTopCutout() ? BlurStyle.NONE : (this.light ? BlurStyle.Regular : BlurStyle.Thin))
          .clip(true)
          .hitTestBehavior(this.stage === 0 ? HitTestMode.None : HitTestMode.Default)
          .onClick(() => {
            if (this.stage === 1) this.expand();
          })
          .onHover((isHover: boolean) => {
            if (!this.isPc) return;
            if (isHover) {
              if (this.pcLeaveTimer >= 0) {
                clearTimeout(this.pcLeaveTimer);
                this.pcLeaveTimer = -1;
              }
              if (this.stage === 1) {
                this.pcHoverExpanded = true;
                this.expand();
              }
            } else if (this.pcHoverExpanded && this.stage === 2) {
              if (this.pcLeaveTimer >= 0) clearTimeout(this.pcLeaveTimer);
              this.pcLeaveTimer = setTimeout(() => {
                this.pcLeaveTimer = -1;
                if (this.pcHoverExpanded && this.stage === 2) this.foldToCompact();
              }, 320);
            }
          })
          .gesture(
            PanGesture({ direction: PanDirection.Vertical, distance: 6 })
              .onActionUpdate((ev: GestureEvent) => {
                if (this.stage === 1 || this.stage === 2) {
                  this.dragging = true;
                  this.dragOffsetY = ev.offsetY < 0 ? Math.max(-28, ev.offsetY * 0.55) : Math.min(12, ev.offsetY * 0.25);
                }
              })
              .onActionEnd((ev: GestureEvent) => {
                this.dragging = false;
                if (ev.offsetY < -26) {
                  this.collapseToHidden(true);
                } else if (ev.offsetY > 22 && this.stage === 1) {
                  this.expand();
                } else {
                  this.isFolding = true;
                  this.dragOffsetY = 0;
                }
              })
              .onActionCancel(() => {
                this.dragging = false;
                this.isFolding = true;
                this.dragOffsetY = 0;
              })
          )
      }
    }
      .width(this.viewportWidth)
      .height(this.expandedHeight() + this.topAnchorY() + 24)
      .clip(false)
      .hitTestBehavior(HitTestMode.None)
  }
}
