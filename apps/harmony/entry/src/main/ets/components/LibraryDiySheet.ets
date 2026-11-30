import { TEXT, MUTED, ACCENT, ON_ACCENT } from './Theme';
import { musicButtonPress } from './MaterialControls';
import { ArrayDataSource } from '../services/ArrayDataSource';
import { LibraryTile, libraryShapeLabel } from './LibraryView';

// 曲库布局 DIY 独立页：原生 LazyForEach.onMove 拖拽自动滚动排序 + 置顶 + 增大/缩小/变形 + 列表/拼贴模式切换。
@Component
export struct LibraryDiySheet {
  @Prop initialTiles: LibraryTile[] = [];
  @Prop viewMode: string = 'mosaic';
  @Prop shapesJson: string = '{}';
  @Prop maxCols: number = 2;
  onOrderChange: (keys: string[]) => void = () => {};
  onAdjustShape: (tileKey: string, action: string, fallbackCode: string, maxCols: number) => void = () => {};
  onToggleViewMode: () => void = () => {};
  onShuffle: () => void = () => {};
  onReset: () => void = () => {};
  onDone: () => void = () => {};

  private dataSource: ArrayDataSource<LibraryTile> = new ArrayDataSource<LibraryTile>([], (t: LibraryTile) => t.tileKey);
  @State private draggingKey: string = '';
  @State private orderVersion: number = 0;

  aboutToAppear(): void {
    this.dataSource.reset(this.initialTiles.slice());
  }

  private shapeOf(tileKey: string): string {
    try {
      const parsed = JSON.parse(this.shapesJson || '{}') as Record<string, string>;
      if (parsed && typeof parsed[tileKey] === 'string' && parsed[tileKey]) return parsed[tileKey];
    } catch (_) {}
    return '1x1';
  }

  private pinTop(tileKey: string): void {
    const snap = this.dataSource.snapshot();
    const idx = snap.findIndex((t: LibraryTile) => t.tileKey === tileKey);
    if (idx <= 0) return;
    const next = snap.slice();
    const moved = next.splice(idx, 1)[0];
    next.unshift(moved);
    this.dataSource.reset(next);
    this.orderVersion += 1;
    this.onOrderChange(next.map((t: LibraryTile) => t.tileKey));
  }

  private displayIndexOf(tileKey: string, fallback: number): string {
    const _v = this.orderVersion;
    const snap = this.dataSource.snapshot();
    const idx = snap.findIndex((t: LibraryTile) => t.tileKey === tileKey);
    return `${(idx >= 0 ? idx : fallback) + 1}`.padStart(2, '0');
  }

  private isFirst(tileKey: string): boolean {
    const _v = this.orderVersion;
    const snap = this.dataSource.snapshot();
    return snap.length > 0 && snap[0].tileKey === tileKey;
  }

  build() {
    Column({ space: 12 }) {
      Row() {
        Column({ space: 3 }) {
          Text('曲库布局 DIY').fontSize(20).fontWeight(FontWeight.Bold).fontColor(TEXT)
          Text('长按歌单上下拖动排序（边缘自动滚屏），可自由增大、缩小或变形').fontSize(11).fontColor(MUTED)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Button('完成').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL)
          .fontSize(14).fontWeight(FontWeight.Medium).fontColor(ACCENT)
          .onClick(() => this.onDone())
      }.width('100%')

      Row({ space: 8 }) {
        Button(this.viewMode === 'list' ? '列表模式 · 点此切拼贴' : '拼贴模式 · 点此切列表')
          .attributeModifier(musicButtonPress).height(32).padding({ left: 12, right: 12 })
          .fontSize(12).fontWeight(FontWeight.Medium).fontColor(ACCENT).backgroundColor('#2064D2FF').borderRadius(16)
          .onClick(() => this.onToggleViewMode())
        Button('随机洗牌')
          .attributeModifier(musicButtonPress).height(32).padding({ left: 12, right: 12 })
          .fontSize(12).fontColor(TEXT).backgroundColor($r('app.color.card_surface')).borderRadius(16)
          .onClick(() => { this.onShuffle(); this.onDone(); })
        Button('恢复默认')
          .attributeModifier(musicButtonPress).height(32).padding({ left: 12, right: 12 })
          .fontSize(12).fontColor(MUTED).backgroundColor($r('app.color.card_surface')).borderRadius(16)
          .onClick(() => { this.onReset(); this.onDone(); })
      }.width('100%')

      List({ space: 6 }) {
        LazyForEach(this.dataSource, (tile: LibraryTile, index: number) => {
          ListItem() {
            Row({ space: 8 }) {
              Text('≡').fontSize(18).fontColor(this.draggingKey === tile.tileKey ? ACCENT : MUTED).width(24).textAlign(TextAlign.Center)
              Text(this.displayIndexOf(tile.tileKey, index)).fontSize(11).fontColor(MUTED).width(22)
              Column({ space: 2 }) {
                Text(tile.name).fontSize(14).fontWeight(FontWeight.Medium).fontColor(TEXT)
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
                Text(this.viewMode === 'mosaic' ? `${tile.count} · ${libraryShapeLabel(this.shapeOf(tile.tileKey))}` : tile.count)
                  .fontSize(11).fontColor(MUTED).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              if (!this.isFirst(tile.tileKey)) {
                Button('置顶').attributeModifier(musicButtonPress).height(26).padding({ left: 8, right: 8 })
                  .fontSize(11).fontColor(TEXT).backgroundColor('#18FFFFFF').borderRadius(13)
                  .onClick(() => this.pinTop(tile.tileKey))
              }
              if (this.viewMode === 'mosaic') {
                Button('缩').attributeModifier(musicButtonPress).height(26).padding({ left: 8, right: 8 })
                  .fontSize(11).fontColor(TEXT).backgroundColor('#18FFFFFF').borderRadius(13)
                  .onClick(() => this.onAdjustShape(tile.tileKey, 'shrink', this.shapeOf(tile.tileKey), this.maxCols))
                Button('大').attributeModifier(musicButtonPress).height(26).padding({ left: 8, right: 8 })
                  .fontSize(11).fontColor(TEXT).backgroundColor('#18FFFFFF').borderRadius(13)
                  .onClick(() => this.onAdjustShape(tile.tileKey, 'enlarge', this.shapeOf(tile.tileKey), this.maxCols))
                Button('变形').attributeModifier(musicButtonPress).height(26).padding({ left: 9, right: 9 })
                  .fontSize(11).fontWeight(FontWeight.Medium).fontColor(ON_ACCENT).backgroundColor(ACCENT).borderRadius(13)
                  .onClick(() => this.onAdjustShape(tile.tileKey, 'morph', this.shapeOf(tile.tileKey), this.maxCols))
              }
            }.width('100%').padding({ left: 10, right: 10, top: 9, bottom: 9 })
              .borderRadius(14)
              .backgroundColor(this.draggingKey === tile.tileKey ? '#2664D2FF' : $r('app.color.card_surface'))
          }
        }, (tile: LibraryTile) => tile.tileKey)
          .onMove((from: number, to: number) => {
            this.dataSource.moveSilent(from, to);
            this.orderVersion += 1;
            this.onOrderChange(this.dataSource.snapshot().map((t: LibraryTile) => t.tileKey));
          }, {
            onDragStart: (index: number) => {
              const item = this.dataSource.getData(index);
              this.draggingKey = item ? item.tileKey : '';
            },
            onDrop: () => {
              this.draggingKey = '';
              this.orderVersion += 1;
            },
          })
      }.width('100%').layoutWeight(1).cachedCount(8).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring).fadingEdge(false)
    }.width('100%').height('100%').padding({ left: 20, right: 20, top: 18, bottom: 24 })
  }
}
