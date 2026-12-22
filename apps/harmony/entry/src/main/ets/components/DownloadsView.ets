import { musicButtonPress, musicMenuMaterial } from './MaterialControls';
import { MusicDownload } from '../services/MusicDownloads';
import { Song } from '../model/Song';
import { TEXT, MUTED, ACCENT, sourceBadge } from './Theme';

@CustomDialog
struct DownloadDeleteDialog {
  controller?: CustomDialogController;
  title: string = '删除下载任务';
  message: string = '';
  onConfirm: (deleteSourceFile: boolean) => void = () => {};
  onCancel: () => void = () => {};
  @State private deleteSourceFile: boolean = false;

  build() {
    Column({ space: 16 }) {
      Text(this.title)
        .fontSize(20).fontWeight(FontWeight.Bold).fontColor(TEXT).width('100%')
      Text(this.message)
        .fontSize(14).fontColor(MUTED).lineHeight(20).width('100%')
      Row({ space: 12 }) {
        Stack({ alignContent: Alignment.Center }) {
          if (this.deleteSourceFile) {
            Text('✓').fontSize(13).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
          }
        }
        .width(22).height(22).borderRadius(6)
        .backgroundColor(this.deleteSourceFile ? '#FF5C6C' : Color.Transparent)
        .border({ width: 1.5, color: this.deleteSourceFile ? '#FF5C6C' : MUTED })
        Column({ space: 2 }) {
          Text('同时删除本地音频源文件').fontSize(14).fontWeight(FontWeight.Medium).fontColor(TEXT).width('100%')
          Text('勾选后一并清理应用内与下载目录中的音频文件；不勾选仅移除记录')
            .fontSize(12).fontColor(MUTED).width('100%')
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding(12)
      .borderRadius(14)
      .backgroundColor($r('app.color.card_surface'))
      .onClick(() => { this.deleteSourceFile = !this.deleteSourceFile; })

      Row({ space: 10 }) {
        Button('取消')
          .attributeModifier(musicButtonPress)
          .layoutWeight(1).height(40).fontSize(14)
          .backgroundColor($r('app.color.card_surface')).fontColor(TEXT).borderRadius(20)
          .onClick(() => {
            this.onCancel();
            this.controller?.close();
          })
        Button(this.deleteSourceFile ? '删除记录与源文件' : '仅移除记录')
          .attributeModifier(musicButtonPress)
          .layoutWeight(1).height(40).fontSize(14)
          .backgroundColor('#E0FF5C6C').fontColor('#FFFFFF').borderRadius(20)
          .onClick(() => {
            const removeFiles = this.deleteSourceFile;
            this.controller?.close();
            this.onConfirm(removeFiles);
          })
      }.width('100%')
    }
    .width('100%')
    .padding(22)
    .borderRadius(24)
  }
}

@Component
export struct DownloadsView {
  @Prop @Watch('syncSelection') items: MusicDownload[] = [];
  @Prop contentTop: number = 82;
  @Prop syncLyricsEnabled: boolean = false;
  onToggleSyncLyrics: (value: boolean) => void = () => {};
  @State private filterTab: string = 'all'; // 'all' | 'active' | 'complete'
  @State private batchMode: boolean = false;
  @State private selectedIds: string[] = [];
  private pendingDeleteIds: string[] = [];
  private deleteSourceFile: boolean = false;
  private deleteDialogController: CustomDialogController | null = null;
  onPlay: (song: Song) => void = () => {};
  onCancel: (id: string) => void = () => {};
  onPause: (id: string) => void = () => {};
  onResume: (id: string) => void = () => {};
  onPrioritize: (id: string) => void = () => {};
  onPauseAll: () => void = () => {};
  onResumeAll: () => void = () => {};
  onRetryFailed: () => void = () => {};
  onExport: (item: MusicDownload) => void = () => {};
  onBatchExport: (items: MusicDownload[]) => void = () => {};
  onDelete: (ids: string[], deleteSourceFile: boolean) => void = () => {};
  scroller: Scroller = new Scroller();
  onScroll: (offset: number) => void = () => {};

  private static readonly GRADS: string[][] = [
    ['#1E3A8A', '#38BDF8'], ['#0F6F5C', '#3FA796'], ['#312E81', '#818CF8'],
    ['#164E63', '#22D3EE'], ['#4C1D95', '#A78BFA'], ['#0C4A6E', '#60A5FA'],
  ];

  private gradFor(name: string): string[] {
    let hash = 0;
    for (let i = 0; i < name.length; i += 1) hash = (hash * 31 + name.charCodeAt(i)) >>> 0;
    return DownloadsView.GRADS[hash % DownloadsView.GRADS.length];
  }

  private formatSpeed(bps: number): string {
    if (!bps || bps <= 0) return '';
    if (bps >= 1048576) return `${(bps / 1048576).toFixed(1)} MB/s`;
    return `${Math.max(1, Math.round(bps / 1024))} KB/s`;
  }

  private formatSize(bytes: number): string {
    if (!bytes || bytes <= 0) return '0.0 MB';
    return `${(bytes / 1048576).toFixed(1)} MB`;
  }

  private isInProgressState(state: string): boolean {
    return state !== 'complete';
  }

  private downloadingCount(): number {
    return this.items.filter((i: MusicDownload) => i.state === 'downloading').length;
  }

  private queuedCount(): number {
    return this.items.filter((i: MusicDownload) => i.state === 'queued').length;
  }

  private pausedCount(): number {
    return this.items.filter((i: MusicDownload) => i.state === 'paused' || i.state === 'interrupted').length;
  }

  private failedCount(): number {
    return this.items.filter((i: MusicDownload) => i.state === 'failed' || i.state === 'cancelled').length;
  }

  private completedCount(): number {
    return this.items.filter((i: MusicDownload) => i.state === 'complete').length;
  }

  private totalSpeed(): number {
    let sum = 0;
    for (const item of this.items) {
      if (item.state === 'downloading') sum += (item.speedBytesPerSec ?? 0);
    }
    return sum;
  }

  private visibleItems(): MusicDownload[] {
    if (this.filterTab === 'active') return this.items.filter((item: MusicDownload) => this.isInProgressState(item.state));
    if (this.filterTab === 'complete') return this.items.filter((item: MusicDownload) => item.state === 'complete');
    return this.items;
  }

  private statusText(item: MusicDownload): string {
    if (item.state === 'complete') {
      return item.exportError || (item.exported
        ? (item.exportDirPath ? `已保存到下载目录 · ${item.quality}` : `已保存到系统所选位置 · ${item.quality}`)
        : `已下载 · ${item.quality} · 可另存到系统`);
    }
    if (item.state === 'downloading') {
      const pct = item.total > 0 ? Math.min(100, Math.round((item.received / item.total) * 100)) : 0;
      const spd = this.formatSpeed(item.speedBytesPerSec ?? 0);
      const sizePart = item.total > 0 ? `${this.formatSize(item.received)} / ${this.formatSize(item.total)} (${pct}%)` : this.formatSize(item.received);
      return spd ? `下载中 · ${sizePart} · ${spd}` : `下载中 · ${sizePart}`;
    }
    if (item.state === 'queued') {
      return `排队等待中 · ${item.quality}`;
    }
    if (item.state === 'paused' || item.state === 'interrupted') {
      const pct = item.total > 0 ? ` (${Math.min(100, Math.round((item.received / item.total) * 100))}%)` : '';
      return item.received > 0
        ? `已暂停 · ${this.formatSize(item.received)}${item.total > 0 ? ' / ' + this.formatSize(item.total) : ''}${pct}`
        : (item.error || '已暂停 · 点击继续');
    }
    return item.error || (item.state === 'cancelled' ? '已取消' : '下载失败');
  }

  private syncSelection(): void {
    if (!this.items.length) {
      this.batchMode = false;
      this.selectedIds = [];
      return;
    }
    const valid = new Set<string>(this.items.map((item: MusicDownload) => item.id));
    const filtered = this.selectedIds.filter((id: string) => valid.has(id));
    if (filtered.length !== this.selectedIds.length) {
      this.selectedIds = filtered;
    }
  }

  private isSelected(id: string): boolean {
    return this.selectedIds.includes(id);
  }

  private toggleSelect(id: string): void {
    if (this.selectedIds.includes(id)) {
      this.selectedIds = this.selectedIds.filter((entry: string) => entry !== id);
    } else {
      this.selectedIds = this.selectedIds.concat([id]);
    }
  }

  private toggleSelectAll(): void {
    const scope = this.visibleItems();
    if (this.selectedIds.length === scope.length && scope.length > 0) {
      this.selectedIds = [];
    } else {
      this.selectedIds = scope.map((item: MusicDownload) => item.id);
    }
  }

  private selectedCompletedItems(): MusicDownload[] {
    const chosen = new Set<string>(this.selectedIds);
    return this.items.filter((item: MusicDownload) => chosen.has(item.id) && item.state === 'complete');
  }

  private openDeleteDialog(ids: string[], title: string, message: string): void {
    this.pendingDeleteIds = ids.slice();
    this.deleteSourceFile = false;
    this.deleteDialogController = new CustomDialogController({
      builder: DownloadDeleteDialog({
        title,
        message,
        onCancel: () => {
          this.pendingDeleteIds = [];
        },
        onConfirm: (removeFiles: boolean) => {
          this.deleteSourceFile = removeFiles;
          this.confirmDelete();
        }
      }),
      autoCancel: true,
      alignment: DialogAlignment.Center,
      systemMaterial: musicMenuMaterial(),
      cancel: () => {
        this.pendingDeleteIds = [];
      }
    });
    this.deleteDialogController.open();
  }

  private askDeleteSingle(item: MusicDownload): void {
    this.openDeleteDialog(
      [item.id],
      '删除下载任务',
      `确认删除「${item.song.name}」吗？`
    );
  }

  private askDeleteBatch(): void {
    if (!this.selectedIds.length) return;
    this.openDeleteDialog(
      this.selectedIds,
      '批量删除下载',
      `确认删除已选的 ${this.selectedIds.length} 项下载任务吗？`
    );
  }

  private confirmDelete(): void {
    const ids = this.pendingDeleteIds.slice();
    const removeFiles = this.deleteSourceFile;
    this.pendingDeleteIds = [];
    if (!ids.length) return;
    this.selectedIds = this.selectedIds.filter((id: string) => !ids.includes(id));
    if (!this.selectedIds.length && ids.length >= this.items.length) {
      this.batchMode = false;
    }
    this.onDelete(ids, removeFiles);
  }

  aboutToDisappear(): void {
    try { this.deleteDialogController?.close(); } catch (_) {}
    this.deleteDialogController = null;
  }

  @Builder private filterChip(id: string, label: string) {
    Button(label)
      .attributeModifier(musicButtonPress)
      .height(30)
      .fontSize(12)
      .fontWeight(this.filterTab === id ? FontWeight.Medium : FontWeight.Normal)
      .padding({ left: 12, right: 12 })
      .backgroundColor(this.filterTab === id ? '#2838BDF8' : $r('app.color.card_surface'))
      .fontColor(this.filterTab === id ? ACCENT : MUTED)
      .borderRadius(15)
      .onClick(() => { this.filterTab = id; })
  }

  build() {
    List({ scroller: this.scroller, space: 12 }) {
      if (!this.items.length) {
        ListItem() {
          Text('下载的音乐会保存在这里').fontSize(17).fontColor(MUTED).padding(24)
        }
      } else {
        // 顶部实时下载状态总览 + 全局精准控制
        if (this.downloadingCount() > 0 || this.queuedCount() > 0 || this.pausedCount() > 0 || this.failedCount() > 0) {
          ListItem() {
            Column({ space: 10 }) {
              Row({ space: 8 }) {
                Column({ space: 3 }) {
                  Text(
                    this.downloadingCount() > 0
                      ? `正在下载 ${this.downloadingCount()} 首${this.queuedCount() > 0 ? ` · 排队 ${this.queuedCount()} 首` : ''}`
                      : (this.queuedCount() > 0 ? `排队等待 ${this.queuedCount()} 首`
                        : (this.pausedCount() > 0 ? `已暂停 ${this.pausedCount()} 首` : `有 ${this.failedCount()} 首下载未完成`))
                  )
                    .fontSize(14).fontWeight(FontWeight.Medium).fontColor(TEXT).maxLines(1)
                  Text(
                    this.totalSpeed() > 0
                      ? `实时总速度 ${this.formatSpeed(this.totalSpeed())} · 智能限流 2 线程防卡顿`
                      : '应用内支持单曲暂停、断点续传、插队优先与失败重试'
                  )
                    .fontSize(12).fontColor(MUTED).maxLines(1)
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              }.width('100%')

              Row({ space: 8 }) {
                if (this.downloadingCount() > 0 || this.queuedCount() > 0) {
                  Button('全部暂停')
                    .attributeModifier(musicButtonPress)
                    .height(30).fontSize(12).padding({ left: 12, right: 12 })
                    .backgroundColor($r('app.color.card_surface')).fontColor(TEXT).borderRadius(15)
                    .onClick(() => this.onPauseAll())
                }
                if (this.pausedCount() > 0) {
                  Button('全部继续')
                    .attributeModifier(musicButtonPress)
                    .height(30).fontSize(12).padding({ left: 12, right: 12 })
                    .backgroundColor('#2438BDF8').fontColor(ACCENT).borderRadius(15)
                    .onClick(() => this.onResumeAll())
                }
                if (this.failedCount() > 0) {
                  Button('重试失败')
                    .attributeModifier(musicButtonPress)
                    .height(30).fontSize(12).padding({ left: 12, right: 12 })
                    .backgroundColor('#2438BDF8').fontColor(ACCENT).borderRadius(15)
                    .onClick(() => this.onRetryFailed())
                }
              }.width('100%')
            }
            .width('100%')
            .padding(14)
            .borderRadius(18)
            .backgroundColor($r('app.color.card_surface'))
          }
        }

        // 筛选标签 + 批量管理栏
        ListItem() {
          Row({ space: 8 }) {
            if (this.batchMode) {
              Button(this.selectedIds.length === this.visibleItems().length && this.visibleItems().length > 0 ? '取消全选' : '全选')
                .attributeModifier(musicButtonPress)
                .height(32).fontSize(13).padding({ left: 12, right: 12 })
                .backgroundColor($r('app.color.card_surface')).fontColor(TEXT).borderRadius(16)
                .onClick(() => this.toggleSelectAll())
              Text(`已选 ${this.selectedIds.length} 项`).fontSize(13).fontColor(MUTED).maxLines(1)
              Blank()
              Button('另存为')
                .attributeModifier(musicButtonPress)
                .height(32).fontSize(13).padding({ left: 12, right: 12 })
                .enabled(this.selectedCompletedItems().length > 0)
                .opacity(this.selectedCompletedItems().length > 0 ? 1 : 0.42)
                .backgroundColor('#2438BDF8').fontColor(ACCENT).borderRadius(16)
                .onClick(() => {
                  const targets = this.selectedCompletedItems();
                  if (targets.length > 0) this.onBatchExport(targets);
                })
              Button('删除')
                .attributeModifier(musicButtonPress)
                .height(32).fontSize(13).padding({ left: 12, right: 12 })
                .enabled(this.selectedIds.length > 0)
                .opacity(this.selectedIds.length > 0 ? 1 : 0.42)
                .backgroundColor('#24FF6B76').fontColor('#FF6B76').borderRadius(16)
                .onClick(() => this.askDeleteBatch())
              Button('完成')
                .attributeModifier(musicButtonPress)
                .height(32).fontSize(13).padding({ left: 12, right: 12 })
                .backgroundColor($r('app.color.card_surface')).fontColor(TEXT).borderRadius(16)
                .onClick(() => { this.batchMode = false; this.selectedIds = []; })
            } else {
              this.filterChip('all', `全部 ${this.items.length}`)
              this.filterChip('active', `进行中 ${this.items.length - this.completedCount()}`)
              this.filterChip('complete', `已完成 ${this.completedCount()}`)
              Blank()
              Button(this.syncLyricsEnabled ? '同步歌词开' : '同步歌词关')
                .attributeModifier(musicButtonPress)
                .height(30).fontSize(12).padding({ left: 10, right: 10 })
                .backgroundColor(this.syncLyricsEnabled ? '#2838BDF8' : $r('app.color.card_surface'))
                .fontColor(this.syncLyricsEnabled ? ACCENT : MUTED).borderRadius(15)
                .onClick(() => this.onToggleSyncLyrics(!this.syncLyricsEnabled))
              Button('批量管理')
                .attributeModifier(musicButtonPress)
                .height(30).fontSize(12).padding({ left: 12, right: 12 })
                .backgroundColor($r('app.color.card_surface')).fontColor(ACCENT).borderRadius(15)
                .onClick(() => { this.batchMode = true; this.selectedIds = []; })
            }
          }.width('100%')
        }

        if (!this.visibleItems().length) {
          ListItem() {
            Text(this.filterTab === 'active' ? '当前没有进行中的下载任务' : '还没有已完成的下载歌曲')
              .fontSize(14).fontColor(MUTED).padding(20)
          }
        }

        ForEach(this.visibleItems(), (item: MusicDownload) => {
          ListItem() {
            Column({ space: 10 }) {
              Row({ space: 12 }) {
                if (this.batchMode) {
                  Stack({ alignContent: Alignment.Center }) {
                    if (this.isSelected(item.id)) {
                      Text('✓').fontSize(13).fontWeight(FontWeight.Bold).fontColor('#09111E')
                    }
                  }
                  .width(22).height(22).borderRadius(11)
                  .backgroundColor(this.isSelected(item.id) ? ACCENT : Color.Transparent)
                  .border({ width: 1.5, color: this.isSelected(item.id) ? ACCENT : MUTED })
                }
                Stack({ alignContent: Alignment.TopEnd }) {
                  Stack() {
                    Column() {
                      Image($r('app.media.ic_music')).width(20).height(20).fillColor('#E8FFFFFF')
                    }.width('100%').height('100%').justifyContent(FlexAlign.Center)
                     .linearGradient({ angle: 135, colors: [[this.gradFor(item.song.name)[0], 0], [this.gradFor(item.song.name)[1], 1]] })
                    if (item.song.coverUrl) {
                      Image(item.song.coverUrl).width('100%').height('100%').objectFit(ImageFit.Cover)
                    }
                  }.width(46).height(46).borderRadius(10).clip(true).backgroundColor('#17191C')
                  if (sourceBadge(item.song.source) !== null) {
                    Image(sourceBadge(item.song.source)!).width(15).height(15).margin(2).borderRadius(8).clip(true)
                  }
                }
                Column({ space: 4 }) {
                  Text(item.song.name).fontSize(15).fontWeight(FontWeight.Medium).fontColor(TEXT).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
                  Text(this.statusText(item))
                    .fontSize(12).fontColor(item.state === 'failed' ? '#FF7A85' : MUTED).maxLines(2).width('100%')
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)

                if (!this.batchMode) {
                  Row({ space: 2 }) {
                    if (item.state === 'downloading') {
                      Button('暂停').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL).backgroundColor(Color.Transparent).fontColor(ACCENT).fontSize(13).onClick(() => this.onPause(item.id))
                      Button('取消').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL).backgroundColor(Color.Transparent).fontColor(MUTED).fontSize(13).onClick(() => this.onCancel(item.id))
                    } else if (item.state === 'queued') {
                      Button('优先').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL).backgroundColor(Color.Transparent).fontColor(ACCENT).fontSize(13).onClick(() => this.onPrioritize(item.id))
                      Button('暂停').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL).backgroundColor(Color.Transparent).fontColor(MUTED).fontSize(13).onClick(() => this.onPause(item.id))
                    } else if (item.state === 'paused' || item.state === 'interrupted') {
                      Button('继续').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL).backgroundColor(Color.Transparent).fontColor(ACCENT).fontSize(13).onClick(() => this.onResume(item.id))
                      Button('删除').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL).backgroundColor(Color.Transparent).fontColor('#FF6B76').fontSize(13).onClick(() => this.askDeleteSingle(item))
                    } else if (item.state === 'failed' || item.state === 'cancelled') {
                      Button('重试').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL).backgroundColor(Color.Transparent).fontColor(ACCENT).fontSize(13).onClick(() => this.onResume(item.id))
                      Button('删除').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL).backgroundColor(Color.Transparent).fontColor('#FF6B76').fontSize(13).onClick(() => this.askDeleteSingle(item))
                    } else if (item.state === 'complete') {
                      Button('另存为').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL).backgroundColor(Color.Transparent).fontColor(ACCENT).fontSize(13).onClick(() => this.onExport(item))
                      Button('删除').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL).backgroundColor(Color.Transparent).fontColor('#FF6B76').fontSize(13).onClick(() => this.askDeleteSingle(item))
                    }
                  }
                }
              }.width('100%')

              if (item.state === 'downloading' || ((item.state === 'paused' || item.state === 'interrupted') && item.total > 0 && item.received > 0)) {
                Progress({
                  value: item.received,
                  total: Math.max(1, item.total),
                  type: ProgressType.Linear
                })
                  .width('100%')
                  .color(item.state === 'downloading' ? ACCENT : MUTED)
              }
            }
            .width('100%').padding(15).borderRadius(18)
            .backgroundColor($r('app.color.card_surface'))
            .border({ width: this.batchMode && this.isSelected(item.id) ? 1.5 : 0, color: ACCENT })
            .onClick(() => {
              if (this.batchMode) this.toggleSelect(item.id);
              else if (item.state === 'complete') this.onPlay(item.song);
            })
          }
        }, (item: MusicDownload) => `${item.id}:${item.state}:${item.received}:${item.total}:${item.speedBytesPerSec ?? 0}:${item.exported ? 1 : 0}:${item.song.coverUrl || ''}:${this.batchMode ? 1 : 0}:${this.isSelected(item.id) ? 1 : 0}`)
      }
    }
    .width('100%')
    .height('100%')
    .cachedCount(6)
    .contentStartOffset(this.contentTop + 12)
    .contentEndOffset(180)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    .fadingEdge(false)
    .onDidScroll((_offset: number, state: ScrollState) => {
      if (state !== ScrollState.Idle) this.onScroll(this.scroller.currentOffset().yOffset);
    })
  }
}
