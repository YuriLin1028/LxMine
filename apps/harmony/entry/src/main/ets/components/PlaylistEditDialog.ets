import { ON_ACCENT, TEXT, MUTED, ACCENT } from './Theme';
import { musicButtonPress } from './MaterialControls';
import { Song } from '../model/Song';
import { songKey } from '../services/MusicLibrary';
import { ArrayDataSource } from '../services/ArrayDataSource';

interface EditableSongEntry {
  uid: string;
  song: Song;
}

@Component
export struct PlaylistEditDialog {
  @Prop initialName: string = '';
  @Prop songs: Song[] = [];
  @Prop wide: boolean = false;
  @Prop allowBatchCollect: boolean = true;
  @Prop statusInset: number = 28;
  @Prop bottomInset: number = 16;
  @StorageProp('lxmineBoostImmersive') private boostImmersive: boolean = false;
  onCancel: () => void = () => {};
  onSave: (nextName: string, remainingSongs: Song[]) => void = () => {};
  onBatchDownload: (selectedSongs: Song[]) => void = () => {};
  onBatchCollect: (selectedSongs: Song[]) => void = () => {};
  @State private nameDraft: string = '';
  @State private workingCount: number = 0;
  @State private selectedUids: string[] = [];
  @State private draggingUid: string = '';
  @State private orderVersion: number = 0;
  private dataSource: ArrayDataSource<EditableSongEntry> = new ArrayDataSource<EditableSongEntry>([], (entry: EditableSongEntry) => entry.uid);

  aboutToAppear(): void {
    this.nameDraft = this.initialName;
    const entries: EditableSongEntry[] = [];
    for (let i = 0; i < this.songs.length; i += 1) {
      entries.push({ uid: `${songKey(this.songs[i])}#${i}`, song: this.songs[i] });
    }
    this.dataSource.reset(entries);
    this.workingCount = entries.length;
    this.selectedUids = [];
  }

  private isSelected(uid: string): boolean {
    return this.selectedUids.includes(uid);
  }

  private toggleEntry(uid: string): void {
    if (this.selectedUids.includes(uid)) {
      this.selectedUids = this.selectedUids.filter((item: string) => item !== uid);
    } else {
      this.selectedUids = this.selectedUids.concat([uid]);
    }
  }

  private toggleAll(): void {
    const all = this.dataSource.snapshot();
    if (all.length > 0 && this.selectedUids.length === all.length) {
      this.selectedUids = [];
    } else {
      this.selectedUids = all.map((entry: EditableSongEntry) => entry.uid);
    }
  }

  private removeSelected(): void {
    if (!this.selectedUids.length) return;
    const removeSet = new Set<string>(this.selectedUids);
    const remaining = this.dataSource.snapshot().filter((entry: EditableSongEntry) => !removeSet.has(entry.uid));
    this.dataSource.reset(remaining);
    this.workingCount = remaining.length;
    this.selectedUids = [];
    this.orderVersion += 1;
  }

  private removeOne(uid: string): void {
    const remaining = this.dataSource.snapshot().filter((entry: EditableSongEntry) => entry.uid !== uid);
    this.dataSource.reset(remaining);
    this.workingCount = remaining.length;
    this.selectedUids = this.selectedUids.filter((item: string) => item !== uid);
    this.orderVersion += 1;
  }

  private downloadSelected(): void {
    if (!this.selectedUids.length) return;
    const chosenSet = new Set<string>(this.selectedUids);
    const chosen = this.dataSource.snapshot().filter((entry: EditableSongEntry) => chosenSet.has(entry.uid)).map((entry: EditableSongEntry) => entry.song);
    if (chosen.length) this.onBatchDownload(chosen);
  }

  private collectSelected(): void {
    if (!this.selectedUids.length) return;
    const chosenSet = new Set<string>(this.selectedUids);
    const chosen = this.dataSource.snapshot().filter((entry: EditableSongEntry) => chosenSet.has(entry.uid)).map((entry: EditableSongEntry) => entry.song);
    if (chosen.length) this.onBatchCollect(chosen);
  }

  private displayIndexOf(uid: string, fallback: number): string {
    const _v = this.orderVersion;
    const snap = this.dataSource.snapshot();
    const idx = snap.findIndex((item: EditableSongEntry) => item.uid === uid);
    return `${(idx >= 0 ? idx : fallback) + 1}`.padStart(2, '0');
  }

  build() {
    Column({ space: 12 }) {
      Row() {
        Column({ space: 3 }) {
          Text('编辑歌单').fontSize(22).fontWeight(FontWeight.Bold).fontColor(TEXT)
          Text('修改名称、批量管理，或长按拖动调整歌曲顺序（边缘自动滚屏）').fontSize(12).fontColor(MUTED)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Button('关闭').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL).fontColor(MUTED)
          .onClick(() => this.onCancel())
      }.width('100%')

      TextInput({ text: this.nameDraft, placeholder: '歌单名称' })
        .height(44).fontSize(14).fontColor(TEXT).placeholderColor(MUTED)
        .backgroundColor($r('app.color.card_surface')).borderRadius(12)
        .onChange((value: string) => { this.nameDraft = value; })

      Row({ space: 10 }) {
        Checkbox({ name: 'all', group: 'playlist-edit' })
          .select(this.workingCount > 0 && this.selectedUids.length === this.workingCount)
          .selectedColor(ACCENT)
          .onClick(() => this.toggleAll())
        Text(`全选（已选 ${this.selectedUids.length} / ${this.workingCount} 首）`)
          .fontSize(12).fontColor(TEXT).layoutWeight(1)
          .onClick(() => this.toggleAll())
        if (this.selectedUids.length > 0) {
          if (this.allowBatchCollect) {
            Button('批量收藏').attributeModifier(musicButtonPress).height(32).padding({ left: 10, right: 10 })
              .fontSize(12).fontColor(ACCENT).backgroundColor('#1F2B7DFF').borderRadius(16)
              .onClick(() => this.collectSelected())
          }
          Button('移除所选').attributeModifier(musicButtonPress).height(32).padding({ left: 10, right: 10 })
            .fontSize(12).fontColor('#FF6B76').backgroundColor('#1FFF4D5A').borderRadius(16)
            .onClick(() => this.removeSelected())
          Button('下载所选').attributeModifier(musicButtonPress).height(32).padding({ left: 10, right: 10 })
            .fontSize(12).fontColor(TEXT).backgroundColor($r('app.color.card_surface')).borderRadius(16)
            .onClick(() => this.downloadSelected())
        }
      }.width('100%').padding({ top: 4, bottom: 4 })

      List({ space: 2 }) {
        LazyForEach(this.dataSource, (entry: EditableSongEntry, index: number) => {
          ListItem() {
            Row({ space: 8 }) {
              Checkbox({ name: entry.uid })
                .select(this.isSelected(entry.uid))
                .selectedColor(ACCENT)
                .hitTestBehavior(HitTestMode.None)
              Text(this.displayIndexOf(entry.uid, index)).fontSize(11).fontColor(MUTED).width(26)
              Column({ space: 2 }) {
                Text(entry.song.name).fontSize(13).fontColor(TEXT).maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
                Text(entry.song.singer).fontSize(10).fontColor(MUTED).maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              Button({ type: ButtonType.Circle }) {
                Image($r('app.media.ic_trash')).width(16).height(16).fillColor(MUTED)
              }.width(30).height(30).backgroundColor(Color.Transparent)
                .onClick(() => this.removeOne(entry.uid))
              Text('≡').fontSize(17).fontColor(this.draggingUid === entry.uid ? ACCENT : MUTED)
                .width(24).textAlign(TextAlign.Center)
            }.width('100%').padding({ top: 7, bottom: 7, left: 6, right: 4 })
              .borderRadius(12)
              .backgroundColor(this.draggingUid === entry.uid ? $r('app.color.card_surface') : Color.Transparent)
              .onClick(() => this.toggleEntry(entry.uid))
          }
        }, (entry: EditableSongEntry) => entry.uid)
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
        Button('保存').attributeModifier(musicButtonPress).height(40).padding({ left: 20, right: 20 }).fontSize(13).fontColor(ON_ACCENT)
          .backgroundColor(ACCENT).borderRadius(20)
          .onClick(() => this.onSave(this.nameDraft.trim() || this.initialName, this.dataSource.snapshot().map((entry: EditableSongEntry) => entry.song)))
      }.width('100%')
    }.width('100%').height('100%').padding({ left: 22, right: 22, top: 20, bottom: 24 })
  }
}
