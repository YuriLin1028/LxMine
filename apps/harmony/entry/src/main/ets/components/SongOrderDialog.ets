import { ON_ACCENT, TEXT, MUTED, ACCENT } from './Theme';
import { musicButtonPress } from './MaterialControls';
import { Song } from '../model/Song';
import { songKey } from '../services/MusicLibrary';
import { ArrayDataSource } from '../services/ArrayDataSource';

interface OrderSongEntry {
  uid: string;
  song: Song;
}

// 手动排列：采用 ArkUI 原生 LazyForEach.onMove 拖放排序，支持长按浮起、邻居自动让位与列表边缘连续自动滚动（支持千首长歌单）。
@Component
export struct SongOrderDialog {
  @Prop songs: Song[] = [];
  @Prop title: string = '手动排列';
  @Prop wide: boolean = false;
  @Prop statusInset: number = 28;
  @Prop bottomInset: number = 16;
  @StorageProp('lxmineBoostImmersive') private boostImmersive: boolean = false;
  onCancel: () => void = () => {};
  onDone: (keys: string[]) => void = () => {};
  private dataSource: ArrayDataSource<OrderSongEntry> = new ArrayDataSource<OrderSongEntry>([], (entry: OrderSongEntry) => entry.uid);
  @State private draggingUid: string = '';
  @State private orderVersion: number = 0;

  aboutToAppear(): void {
    const entries: OrderSongEntry[] = [];
    for (let i = 0; i < this.songs.length; i += 1) {
      entries.push({ uid: `${songKey(this.songs[i])}#${i}`, song: this.songs[i] });
    }
    this.dataSource.reset(entries);
  }

  private displayIndexOf(uid: string, fallback: number): string {
    const _v = this.orderVersion;
    const snap = this.dataSource.snapshot();
    const idx = snap.findIndex((item: OrderSongEntry) => item.uid === uid);
    return `${(idx >= 0 ? idx : fallback) + 1}`.padStart(2, '0');
  }

  build() {
    Column({ space: 12 }) {
      Row() {
        Column({ space: 3 }) {
          Text(this.title).fontSize(22).fontWeight(FontWeight.Bold).fontColor(TEXT)
          Text('长按歌曲上下拖动，拖至边缘自动滚屏，松手即可落位').fontSize(12).fontColor(MUTED)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Button('关闭').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(MUTED)
          .onClick(() => this.onCancel())
      }.width('100%')
      List({ space: 2 }) {
        LazyForEach(this.dataSource, (entry: OrderSongEntry, index: number) => {
          ListItem() {
            Row({ space: 10 }) {
              Text(this.displayIndexOf(entry.uid, index)).fontSize(11).fontColor(MUTED).width(28)
              Column({ space: 2 }) {
                Text(entry.song.name).fontSize(13).fontColor(TEXT).maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
                Text(entry.song.singer).fontSize(10).fontColor(MUTED).maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              Text('≡').fontSize(18).fontColor(this.draggingUid === entry.uid ? ACCENT : MUTED)
                .width(28).textAlign(TextAlign.Center)
            }.width('100%').padding({ top: 8, bottom: 8, left: 8, right: 6 })
              .borderRadius(12)
              .backgroundColor(this.draggingUid === entry.uid ? $r('app.color.card_surface') : Color.Transparent)
          }
        }, (entry: OrderSongEntry) => entry.uid)
          .onMove((from: number, to: number) => {
            this.dataSource.moveSilent(from, to);
            this.orderVersion += 1;
          }, {
            onDragStart: (index: number) => {
              const item = this.dataSource.getData(index);
              this.draggingUid = item ? item.uid : '';
            },
            onDrop: () => {
              this.draggingUid = '';
              this.orderVersion += 1;
            },
          })
      }.width('100%').layoutWeight(1).cachedCount(8).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring).fadingEdge(false)
      Row({ space: 12 }) {
        Blank()
        Button('取消').attributeModifier(musicButtonPress).height(40).padding({ left: 18, right: 18 }).fontSize(13).fontColor(TEXT)
          .backgroundColor($r('app.color.card_surface')).borderRadius(20).onClick(() => this.onCancel())
        Button('完成').attributeModifier(musicButtonPress).height(40).padding({ left: 20, right: 20 }).fontSize(13).fontColor(ON_ACCENT)
          .backgroundColor(ACCENT).borderRadius(20)
          .onClick(() => this.onDone(this.dataSource.snapshot().map((entry: OrderSongEntry) => songKey(entry.song))))
      }.width('100%')
    }.width('100%').height('100%').padding({ left: 22, right: 22, top: 20, bottom: 24 })
  }
}
