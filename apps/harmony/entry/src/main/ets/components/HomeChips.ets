import { uiMaterial, curves } from '@kit.ArkUI';
import { TEXT, ACCENT, ON_ACCENT } from './Theme';
import { MATERIAL_PRESS_SCALE, EXQUISITE_PRESS_SCALE, musicMaterial, MaterialSurface, HdsExquisiteCapsule } from './MaterialControls';

// 华为音乐样式的首页快捷置顶胶囊：位于第一排头图下方，随滚动 1:1 跟随并在吸顶线一镜到底停靠；
// 严格按首页板块自上而下顺序排列：猜你喜欢 → 新歌速递 → 推荐歌单 → 排行榜 → 热门歌单 → 歌单分类；
// 宽屏等宽均分铺满整个窗口；瘦屏手机单枚不足 104vp 时保持完整名称并切换为无左右遮罩、无上下裁切的横向滑动；
// 板块显隐统一在设置中控制。
export interface HomeChipItem { label: string; shortLabel: string; anchor: string; icon: Resource; iconOn: Resource; }

export const HOME_CHIP_ITEMS: HomeChipItem[] = [
  { label: '猜你喜欢', shortLabel: '喜欢', anchor: 'forYou', icon: $r('app.media.ic_heart'), iconOn: $r('app.media.ic_heart') },
  { label: '新歌速递', shortLabel: '新歌', anchor: 'newSongs', icon: $r('app.media.chip_music'), iconOn: $r('app.media.chip_music_on') },
  { label: '推荐歌单', shortLabel: '歌单', anchor: 'playlists', icon: $r('app.media.chip_library'), iconOn: $r('app.media.chip_library_on') },
  { label: '排行榜', shortLabel: '榜单', anchor: 'charts', icon: $r('app.media.chip_queue'), iconOn: $r('app.media.chip_queue_on') },
  { label: '热门歌单', shortLabel: '热门', anchor: 'hot', icon: $r('app.media.chip_play'), iconOn: $r('app.media.chip_play_on') },
  { label: '歌单分类', shortLabel: '分类', anchor: 'category', icon: $r('app.media.chip_more'), iconOn: $r('app.media.chip_more_on') },
];

export const HOME_CHIPS_VERTICAL_PAD: number = 16;
const HOME_CHIP_MIN_WIDTH: number = 104;
const HOME_CHIP_GAP: number = 10;

@Observed
export class HomeChipsOffsetModel {
  scrollOffset: number = 0;
}

@Component
export struct StickyHomeChipsHost {
  @ObjectLink offsetModel: HomeChipsOffsetModel;
  @Prop active: string = 'banner';
  @Prop hiddenSectionsJson: string = '[]';
  @Prop wide: boolean = false;
  @Prop stickyHostY: number = 58;
  @Prop slotRestHostY: number = 406;
  @Prop revealOpacity: number = 1;
  onChip: (anchor: string) => void = () => {};

  build() {
    HomeChips({
      active: this.active,
      hiddenSectionsJson: this.hiddenSectionsJson,
      wide: this.wide,
      onChip: (anchor: string) => this.onChip(anchor)
    })
      .width('100%')
      .position({ x: 0, y: 0 })
      .translate({ y: Math.max(this.stickyHostY, this.slotRestHostY - this.offsetModel.scrollOffset) })
      .animation(null)
      .opacity(this.revealOpacity)
      .hitTestBehavior(HitTestMode.None)
  }
}

@Component
export struct HomeChips {
  @Prop active: string = 'banner';
  @Prop @Watch('onHiddenChanged') hiddenSectionsJson: string = '[]';
  @Prop wide: boolean = false;
  @StorageProp('lxmineBoostImmersive') private boostImmersive: boolean = false;
  @State private barWidth: number = 0;
  @State private pressed: string = '';
  private cachedVisibleChips: HomeChipItem[] = HOME_CHIP_ITEMS;
  onChip: (anchor: string) => void = () => {};

  aboutToAppear(): void {
    this.onHiddenChanged();
  }

  private onHiddenChanged(): void {
    let hidden: string[] = [];
    try {
      const parsed = JSON.parse(this.hiddenSectionsJson || '[]') as Object;
      if (Array.isArray(parsed)) hidden = parsed.filter((v: Object) => typeof v === 'string').map((v: Object) => v as string);
    } catch (_) {}
    if (!hidden.length) {
      this.cachedVisibleChips = HOME_CHIP_ITEMS;
      return;
    }
    const set = new Set<string>(hidden);
    this.cachedVisibleChips = HOME_CHIP_ITEMS.filter((c: HomeChipItem) => !set.has(c.anchor));
  }

  private visibleChips(): HomeChipItem[] {
    return this.cachedVisibleChips;
  }

  private sidePad(): number {
    return this.wide ? 32 : 20;
  }

  private innerWidth(): number {
    return Math.max(0, this.barWidth - this.sidePad() * 2);
  }

  private fitsFullWidth(count: number): boolean {
    if (count <= 0 || this.barWidth <= 0) return false;
    const minTotal = count * HOME_CHIP_MIN_WIDTH + Math.max(0, count - 1) * HOME_CHIP_GAP;
    return this.innerWidth() >= minTotal;
  }

  private stretchedChipWidth(count: number): number {
    if (count <= 0 || this.innerWidth() <= 60) return HOME_CHIP_MIN_WIDTH;
    return Math.floor((this.innerWidth() - Math.max(0, count - 1) * HOME_CHIP_GAP) / count);
  }

  private scrollChipWidth(chip: HomeChipItem): number {
    return Math.max(98, chip.label.length * 14 + 48);
  }

  @Builder private chipItem(chip: HomeChipItem, pillW: number, stretched: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      if (this.boostImmersive && chip.anchor !== this.active && pillW > 24) {
        HdsExquisiteCapsule({ pillWidth: pillW, pillHeight: 40 })
      }
      Button({ type: ButtonType.Capsule }) {
        Row({ space: 5 }) {
          Image(chip.anchor === this.active ? chip.iconOn : chip.icon)
            .width(16).height(16)
            .fillColor(chip.anchor === this.active ? ON_ACCENT : TEXT)
          Text(chip.label)
            .fontSize(14)
            .fontWeight(chip.anchor === this.active ? FontWeight.Medium : FontWeight.Normal)
            .maxLines(1)
            .fontColor(chip.anchor === this.active ? ON_ACCENT : TEXT)
        }.justifyContent(FlexAlign.Center)
      }
        .width(stretched ? '100%' : pillW).height(40).padding({ left: 12, right: 12 }).stateEffect(false)
        .fontColor(chip.anchor === this.active ? ON_ACCENT : TEXT)
        .backgroundColor(chip.anchor === this.active ? ACCENT : Color.Transparent)
        .systemMaterial((chip.anchor === this.active || this.boostImmersive) ? uiMaterial.Material.empty : musicMaterial())
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down) this.pressed = chip.anchor;
          if (event.type === TouchType.Up || event.type === TouchType.Cancel) this.pressed = '';
        })
        .onClick(() => this.onChip(chip.anchor))
    }
      .width(stretched ? undefined : pillW)
      .layoutWeight(stretched ? 1 : 0)
      .height(40).clip(false)
      .scale({
        x: this.pressed === chip.anchor ? (this.boostImmersive ? EXQUISITE_PRESS_SCALE : MATERIAL_PRESS_SCALE) : 1,
        y: this.pressed === chip.anchor ? (this.boostImmersive ? EXQUISITE_PRESS_SCALE : MATERIAL_PRESS_SCALE) : 1
      })
      .animation(this.boostImmersive ? { curve: curves.springMotion(0.30, 0.72) } : { duration: 150, curve: Curve.EaseOut })
  }

  build() {
    Column() {
      if (this.visibleChips().length > 0) {
        MaterialSurface({ surfaceHeight: 40 }) {
          if (this.fitsFullWidth(this.visibleChips().length)) {
            Row({ space: HOME_CHIP_GAP }) {
              ForEach(this.visibleChips(), (chip: HomeChipItem) => {
                this.chipItem(chip, this.stretchedChipWidth(this.visibleChips().length), true)
              }, (chip: HomeChipItem) => chip.anchor)
            }
              .width('100%')
              .height(40 + HOME_CHIPS_VERTICAL_PAD * 2)
              .padding({
                left: this.sidePad(),
                right: this.sidePad(),
                top: HOME_CHIPS_VERTICAL_PAD,
                bottom: HOME_CHIPS_VERTICAL_PAD
              })
              .alignItems(VerticalAlign.Center)
              .clip(false)
          } else {
            Scroll() {
              Row({ space: HOME_CHIP_GAP }) {
                ForEach(this.visibleChips(), (chip: HomeChipItem) => {
                  this.chipItem(chip, this.scrollChipWidth(chip), false)
                }, (chip: HomeChipItem) => chip.anchor)
              }
                .padding({
                  left: this.sidePad(),
                  right: this.sidePad(),
                  top: HOME_CHIPS_VERTICAL_PAD,
                  bottom: HOME_CHIPS_VERTICAL_PAD
                })
                .clip(false)
            }
              .width('100%')
              .height(40 + HOME_CHIPS_VERTICAL_PAD * 2)
              .align(Alignment.Start)
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .fadingEdge(false)
              .edgeEffect(EdgeEffect.Spring)
              .clip(false)
          }
        }
      }
    }.width('100%').clip(false).hitTestBehavior(HitTestMode.None)
      .onAreaChange((_oldArea: Area, area: Area) => {
        const w = Math.floor(Number(area.width));
        if (w > 0 && w !== this.barWidth) this.barWidth = w;
      })
  }
}
