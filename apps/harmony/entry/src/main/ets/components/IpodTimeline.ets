import { PlaybackClockModel } from './DockLayer';
import { ACCENT, MUTED, formatTime } from './Theme';

@Component
export struct IpodTimeline {
  @ObjectLink clock: PlaybackClockModel;
  @Prop locked: boolean = false;
  @Prop track: string = '';
  @Prop preview: number = -1;
  @Prop light: boolean = false;
  @State private dragging: boolean = false;
  @State private dragValue: number = 0;
  private dragKey: string = '';
  onSeek: (time: number) => void = () => {};

  private displayTime(): number {
    const ms = this.dragging && !this.locked && this.track === this.dragKey ? this.dragValue :
      (this.preview >= 0 ? this.preview : this.clock.positionMs);
    return Math.max(0, Math.min(ms, this.clock.duration));
  }

  build() {
    Column() {
      Slider({ value: this.displayTime(), min: 0, max: Math.max(1, this.clock.duration), step: 1, style: SliderStyle.OutSet })
        .width('100%').height(28).trackThickness(5).blockSize({ width: 12, height: 12 })
        .trackColor(this.light ? '#1A0F172A' : '#20FFFFFF').selectedColor(ACCENT).blockColor(ACCENT)
        .enabled(!this.locked && this.clock.duration > 0).id('ipod-progress').accessibilityText('播放进度')
        .onChange((value: number, mode: SliderChangeMode) => {
          if (this.locked || this.clock.duration <= 0) { this.dragging = false; return; }
          if (mode === SliderChangeMode.Begin) { this.dragKey = this.track; this.dragging = true; }
          this.dragValue = value;
          if (mode === SliderChangeMode.Click || mode === SliderChangeMode.End) {
            if (mode === SliderChangeMode.Click || (this.dragging && this.dragKey === this.track)) this.onSeek(value);
            this.dragging = false;
          }
        })
        .onTouch((event: TouchEvent) => { if (event.type === TouchType.Cancel) this.dragging = false; })
      Row() {
        Text(formatTime(this.displayTime())).fontSize(11).fontColor(MUTED).id('ipod-elapsed')
        Blank()
        Text(formatTime(this.clock.duration)).fontSize(11).fontColor(MUTED).id('ipod-duration')
      }.width('100%')
    }.width('100%')
  }
}
