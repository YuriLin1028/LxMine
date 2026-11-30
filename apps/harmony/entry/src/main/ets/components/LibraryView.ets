import { Song } from '../model/Song';
import { MusicPlaylist } from '../services/MusicLibrary';
import { isHarmonyPc } from '../services/HarmonyPcWindowService';
import { TEXT, MUTED, ACCENT } from './Theme';

export interface LibraryShapeSpec {
  code: string;
  label: string;
  cs: number;
  rs: number;
  area: number;
}

export const ALL_LIBRARY_SHAPES: LibraryShapeSpec[] = [
  { code: '1x1', label: '小方格 (1×1)', cs: 1, rs: 1, area: 1 },
  { code: '2x1', label: '宽横条 (2×1)', cs: 2, rs: 1, area: 2 },
  { code: '1x2', label: '高竖卡 (1×2)', cs: 1, rs: 2, area: 2 },
  { code: '1x3', label: '修长竖卡 (1×3)', cs: 1, rs: 3, area: 3 },
  { code: '3x1', label: '超宽横幅 (3×1)', cs: 3, rs: 1, area: 3 },
  { code: '2x2', label: '大方格 (2×2)', cs: 2, rs: 2, area: 4 },
  { code: '4x1', label: '通栏横幅 (4×1)', cs: 4, rs: 1, area: 4 },
  { code: '2x3', label: '高大海报 (2×3)', cs: 2, rs: 3, area: 6 },
  { code: '3x2', label: '大横幅 (3×2)', cs: 3, rs: 2, area: 6 },
];

export function libraryShapesForCols(columns: number): LibraryShapeSpec[] {
  const c = Math.max(2, columns);
  return ALL_LIBRARY_SHAPES.filter((s: LibraryShapeSpec) => s.cs <= c);
}

export function libraryShapeLabel(code: string): string {
  const hit = ALL_LIBRARY_SHAPES.find((s: LibraryShapeSpec) => s.code === code);
  return hit ? hit.label : code;
}

export function computeNextLibraryShape(currentCode: string, action: string, maxCols: number): LibraryShapeSpec {
  const allowed = libraryShapesForCols(maxCols);
  let curIdx = allowed.findIndex((s: LibraryShapeSpec) => s.code === currentCode);
  if (curIdx < 0) curIdx = 0;
  const cur = allowed[curIdx];
  if (action === 'enlarge') {
    for (let i = curIdx + 1; i < allowed.length; i += 1) {
      if (allowed[i].area > cur.area) return allowed[i];
    }
    return allowed[Math.min(allowed.length - 1, curIdx + 1)];
  }
  if (action === 'shrink') {
    for (let i = curIdx - 1; i >= 0; i -= 1) {
      if (allowed[i].area < cur.area) return allowed[i];
    }
    return allowed[Math.max(0, curIdx - 1)];
  }
  if (action === 'morph') {
    return allowed[(curIdx + 1) % allowed.length];
  }
  const direct = allowed.find((s: LibraryShapeSpec) => s.code === action);
  return direct ?? cur;
}

export interface LibraryTile {
  tileKey: string;
  kind: string;
  id: string;
  name: string;
  count: string;
  detail: string;
  cover: string;
  iconKind: string;
}

interface MosaicSlot {
  tile: LibraryTile;
  x: number;
  y: number;
  w: number;
  h: number;
  shapeCode: string;
}

// 歌单库：时刻/相册式拼贴 + 自由 DIY 排序/增大/缩小/变形 + 常规列表模式。
@Component
export struct LibraryView {
  @Prop @Watch('rebuildMosaic') recentSongs: Song[] = [];
  @Prop @Watch('rebuildMosaic') playlists: MusicPlaylist[] = [];
  @Prop @Watch('rebuildMosaic') wide: boolean = false;
  @Prop @Watch('rebuildMosaic') availableWidth: number = 400;
  @Prop @Watch('rebuildMosaic') mosaicSeed: number = 0;
  @Prop @Watch('rebuildMosaic') viewMode: string = 'mosaic';
  @Prop @Watch('rebuildMosaic') customOrderJson: string = '[]';
  @Prop @Watch('rebuildMosaic') customShapesJson: string = '{}';
  @Prop @Watch('rebuildMosaic') localCount: number = 0;
  @Prop @Watch('rebuildMosaic') localCover: string = '';
  @Prop contentTop: number = 82;
  scroller: Scroller = new Scroller();
  onOpen: (playlist: MusicPlaylist) => void = () => {};
  onLocal: () => void = () => {};
  onImport: () => void = () => {};
  onCreate: () => void = () => {};
  onScroll: (offset: number) => void = () => {};
  onPinTop: (tileKey: string, allKeys: string[]) => void = () => {};
  onAdjustShape: (tileKey: string, action: string, fallbackCode: string, maxCols: number) => void = () => {};
  onOpenDiy: () => void = () => {};
  onToggleViewMode: () => void = () => {};
  @State private slots: MosaicSlot[] = [];
  @State private orderedTiles: LibraryTile[] = [];
  @State private mosaicHeight: number = 0;
  private gap: number = 12;

  aboutToAppear(): void { this.rebuildMosaic(); }
  private inset(): number { return this.wide ? 32 : 20; }
  private contentWidth(): number { return Math.max(240, this.availableWidth - this.inset() * 2); }
  private columns(): number { return this.contentWidth() >= 620 ? 4 : 2; }
  private cell(): number { return (this.contentWidth() - (this.columns() - 1) * this.gap) / this.columns(); }
  private baseRow(): number { return this.cell() * 0.78; }

  private firstCover(songs: Song[] | undefined): string {
    if (!songs) return '';
    for (const s of songs) {
      if (s && s.coverUrl && s.coverUrl.length > 0) return s.coverUrl;
    }
    return '';
  }

  private tiles(): LibraryTile[] {
    const out: LibraryTile[] = [];
    let favorite: MusicPlaylist | null = null;
    for (const playlist of this.playlists) {
      if (playlist.isFavorite) { favorite = playlist; break; }
    }
    if (favorite) {
      out.push({ tileKey: '__favorite__', kind: 'playlist', id: favorite.id, name: favorite.name,
        count: `${favorite.songs?.length ?? favorite.songIds?.length ?? 0} 首歌曲`,
        detail: '你收藏的歌曲', cover: (favorite.customCover || '').trim() || this.firstCover(favorite.songs), iconKind: 'heart' });
    }
    out.push({ tileKey: '__recent__', kind: 'recent', id: 'recent-local', name: '最近播放',
      count: `${this.recentSongs.length} 首歌曲`, detail: '按最近播放时间排列',
      cover: this.firstCover(this.recentSongs), iconKind: 'clock' });
    for (const playlist of this.playlists) {
      if (playlist.isFavorite) continue;
      const count = playlist.songs?.length ?? playlist.songIds?.length ?? 0;
      out.push({ tileKey: `pl:${playlist.id}`, kind: 'playlist', id: playlist.id, name: playlist.name,
        count: playlist.kind === 'lx' ? `${count} 首歌曲` : '本地文件歌单',
        detail: '歌单', cover: (playlist.customCover || '').trim() || this.firstCover(playlist.songs), iconKind: 'music' });
    }
    out.push({ tileKey: '__local__', kind: 'local', id: 'local-hm', name: '本地音乐',
      count: `${this.localCount} 首本地歌曲`, detail: '智能识别手机里的音频',
      cover: this.localCover, iconKind: 'music' });
    return out;
  }

  private parseOrder(): string[] {
    try {
      const parsed = JSON.parse(this.customOrderJson || '[]') as Object;
      if (Array.isArray(parsed)) return parsed.filter((v: Object) => typeof v === 'string').map((v: Object) => v as string);
    } catch (_) {}
    return [];
  }

  private parseShapes(): Record<string, string> {
    try {
      const parsed = JSON.parse(this.customShapesJson || '{}') as Record<string, string>;
      if (parsed && typeof parsed === 'object') return parsed;
    } catch (_) {}
    return {};
  }

  private resolvedOrder(tiles: LibraryTile[]): LibraryTile[] {
    const manual = this.parseOrder();
    if (!manual.length) return this.shuffledTiles(tiles);
    const byKey = new Map<string, LibraryTile>();
    for (const t of tiles) byKey.set(t.tileKey, t);
    const out: LibraryTile[] = [];
    const seen = new Set<string>();
    for (const k of manual) {
      const hit = byKey.get(k);
      if (hit && !seen.has(k)) { seen.add(k); out.push(hit); }
    }
    for (const t of tiles) {
      if (!seen.has(t.tileKey)) out.push(t);
    }
    return out;
  }

  private spanFor(index: number, columns: number, total: number, shapeSeed: number): number[] {
    // 多套 Bento 形状模板按 mosaicSeed 轮换，刷新时同时随机变化方块形状与卡片位置。
    const fourVariants: number[][][] = [
      [[2, 2], [2, 1], [1, 1], [1, 1]],
      [[2, 1], [1, 2], [1, 2], [2, 1]],
      [[1, 1], [1, 1], [2, 2], [2, 1]],
      [[1, 2], [1, 1], [1, 1], [2, 2]],
      [[2, 1], [2, 1], [1, 1], [1, 1]],
    ];
    const fiveVariants: number[][][] = [
      [[2, 2], [2, 2], [2, 1], [1, 1], [1, 1]],
      [[2, 1], [1, 2], [1, 1], [1, 1], [2, 2]],
      [[1, 2], [2, 1], [1, 1], [2, 2], [1, 1]],
      [[2, 2], [1, 1], [1, 2], [2, 1], [1, 1]],
    ];
    const generalVariants: number[][][] = [
      [[2, 2], [1, 1], [1, 2], [2, 1], [1, 1], [2, 1], [1, 2], [1, 1], [2, 2], [1, 2], [2, 1], [1, 1]],
      [[2, 1], [1, 2], [2, 2], [1, 1], [1, 1], [1, 2], [2, 1], [1, 1], [1, 2], [2, 1], [1, 1], [2, 2]],
      [[1, 2], [2, 1], [1, 1], [2, 2], [2, 1], [1, 1], [1, 1], [2, 2], [1, 2], [1, 1], [2, 1], [1, 1]],
      [[1, 1], [2, 2], [1, 1], [1, 2], [2, 1], [2, 1], [1, 1], [1, 2], [2, 1], [1, 1], [2, 2], [1, 1]],
      [[2, 2], [2, 1], [1, 1], [1, 1], [1, 2], [1, 2], [2, 1], [2, 2], [1, 1], [1, 1], [2, 1], [1, 2]],
    ];
    const variantIdx = Math.abs(shapeSeed) % (total === 4 ? fourVariants.length : total === 5 ? fiveVariants.length : generalVariants.length);
    const seq = total === 4 ? fourVariants[variantIdx] : total === 5 ? fiveVariants[variantIdx] : generalVariants[variantIdx];
    const pattern = seq[(index + (Math.abs(shapeSeed >> 3) % seq.length)) % seq.length];
    return [Math.min(pattern[0], columns), pattern[1]];
  }

  private emptyRow(columns: number): boolean[] {
    const row: boolean[] = [];
    for (let i = 0; i < columns; i += 1) row.push(false);
    return row;
  }

  // 用持久化的 mosaicSeed 洗牌一次：首次随机决定哪张卡进大/小格，之后每次启动复用同一顺序。
  private shuffledTiles(tiles: LibraryTile[]): LibraryTile[] {
    const out = tiles.slice();
    let state = (this.mosaicSeed >>> 0) || 0x9E3779B9;
    const rand = (): number => {
      state = (state ^ (state << 13)) >>> 0;
      state = (state ^ (state >>> 17)) >>> 0;
      state = (state ^ (state << 5)) >>> 0;
      return state / 4294967296;
    };
    for (let i = out.length - 1; i > 0; i -= 1) {
      const j = Math.floor(rand() * (i + 1));
      const tmp = out[i]; out[i] = out[j]; out[j] = tmp;
    }
    return out;
  }

  private rebuildMosaic(): void {
    const tiles = this.resolvedOrder(this.tiles());
    this.orderedTiles = tiles;
    const shapesMap = this.parseShapes();
    const columns = this.columns();
    const cell = this.cell();
    const rowHeight = this.baseRow();
    const occupied: boolean[][] = [];
    const slots: MosaicSlot[] = [];
    let maxRow = 0;
    for (let i = 0; i < tiles.length; i += 1) {
      const tile = tiles[i];
      const customCode = shapesMap[tile.tileKey];
      const customSpec = customCode ? ALL_LIBRARY_SHAPES.find((s: LibraryShapeSpec) => s.code === customCode) : undefined;
      const span = customSpec
        ? [Math.min(customSpec.cs, columns), customSpec.rs]
        : this.spanFor(i, columns, tiles.length, this.mosaicSeed);
      const cs = span[0];
      const rs = span[1];
      const shapeCode = `${cs}x${rs}`;
      let placed = false;
      for (let r = 0; !placed && r < 200; r += 1) {
        if (!occupied[r]) occupied[r] = this.emptyRow(columns);
        for (let c = 0; c <= columns - cs; c += 1) {
          let free = true;
          for (let rr = r; rr < r + rs && free; rr += 1) {
            if (!occupied[rr]) occupied[rr] = this.emptyRow(columns);
            for (let cc = c; cc < c + cs; cc += 1) {
              if (occupied[rr][cc]) { free = false; break; }
            }
          }
          if (!free) continue;
          for (let rr = r; rr < r + rs; rr += 1) {
            for (let cc = c; cc < c + cs; cc += 1) occupied[rr][cc] = true;
          }
          const w = cs * cell + (cs - 1) * this.gap;
          const h = rs * rowHeight + (rs - 1) * this.gap;
          slots.push({ tile, x: c * cell + c * this.gap, y: r * rowHeight + r * this.gap, w, h, shapeCode });
          if (r + rs > maxRow) maxRow = r + rs;
          placed = true;
          break;
        }
      }
    }
    this.slots = slots;
    this.mosaicHeight = maxRow > 0 ? maxRow * rowHeight + (maxRow - 1) * this.gap : 0;
  }

  private openTile(tile: LibraryTile): void {
    if (tile.kind === 'local') { this.onLocal(); return; }
    if (tile.kind === 'recent') {
      this.onOpen({ id: 'recent-local', name: '最近播放', kind: 'recent', songs: this.recentSongs, createdAt: 0, updatedAt: 0 });
      return;
    }
    const playlist = this.playlists.find((item: MusicPlaylist) => item.id === tile.id);
    if (playlist) this.onOpen(playlist);
  }

  private tileIcon(kind: string): Resource {
    if (kind === 'heart') return $r('app.media.ic_heart');
    if (kind === 'clock') return $r('app.media.symbol_clock');
    return $r('app.media.ic_music');
  }

  private gradFor(name: string): string[] {
    const grads: string[][] = [
      ['#1E3A8A', '#38BDF8'], ['#0F6F5C', '#3FA796'], ['#312E81', '#818CF8'],
      ['#164E63', '#22D3EE'], ['#4C1D95', '#A78BFA'], ['#0C4A6E', '#60A5FA']
    ];
    let hash = 0;
    for (let i = 0; i < name.length; i += 1) hash = (hash * 31 + name.charCodeAt(i)) >>> 0;
    return grads[hash % grads.length];
  }

  @Builder private tileContextMenu(slot: MosaicSlot) {
    Menu() {
      MenuItem({ content: '置顶到首位' }).onClick(() => {
        this.onPinTop(slot.tile.tileKey, this.orderedTiles.map((t: LibraryTile) => t.tileKey));
      })
      MenuItem({ content: '增大卡片' }).onClick(() => {
        this.onAdjustShape(slot.tile.tileKey, 'enlarge', slot.shapeCode, this.columns());
      })
      MenuItem({ content: '缩小卡片' }).onClick(() => {
        this.onAdjustShape(slot.tile.tileKey, 'shrink', slot.shapeCode, this.columns());
      })
      MenuItem({ content: '切换形态（变形）' }).onClick(() => {
        this.onAdjustShape(slot.tile.tileKey, 'morph', slot.shapeCode, this.columns());
      })
      MenuItem({ content: 'DIY 排序与变形…' }).onClick(() => this.onOpenDiy())
      MenuItem({ content: '切换为常规列表模式' }).onClick(() => this.onToggleViewMode())
    }
  }

  @Builder private listContextMenu(tile: LibraryTile) {
    Menu() {
      MenuItem({ content: '置顶到首位' }).onClick(() => {
        this.onPinTop(tile.tileKey, this.orderedTiles.map((t: LibraryTile) => t.tileKey));
      })
      MenuItem({ content: 'DIY 排序与变形…' }).onClick(() => this.onOpenDiy())
      MenuItem({ content: '切换为拼贴模式' }).onClick(() => this.onToggleViewMode())
    }
  }

  @Builder private listRowView(tile: LibraryTile) {
    Row({ space: 12 }) {
      Stack({ alignContent: Alignment.Center }) {
        if (tile.cover) {
          Image(tile.cover).sourceSize({ width: 160, height: 160 }).autoResize(true).width('100%').height('100%').objectFit(ImageFit.Cover)
        } else if (tile.iconKind === 'heart') {
          Column() { Image($r('app.media.ic_heart_fill')).width(24).height(24) }
            .width('100%').height('100%').justifyContent(FlexAlign.Center)
            .linearGradient({ angle: 135, colors: [['#5E1D28', 0], ['#B8334A', 1]] })
        } else {
          Column() { Image(this.tileIcon(tile.iconKind)).width(24).height(24).fillColor('#FFFFFF') }
            .width('100%').height('100%').justifyContent(FlexAlign.Center)
            .linearGradient({ angle: 135, colors: [[this.gradFor(tile.name)[0], 0], [this.gradFor(tile.name)[1], 1]] })
        }
      }.width(54).height(54).borderRadius(12).clip(true)
      Column({ space: 3 }) {
        Text(tile.name).fontSize(15).fontWeight(FontWeight.Medium).fontColor(TEXT)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
        Text(`${tile.count} · ${tile.detail}`).fontSize(12).fontColor(MUTED)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Text('›').fontSize(18).fontColor(MUTED)
    }.width('100%').padding({ left: 12, right: 14, top: 10, bottom: 10 })
      .backgroundColor($r('app.color.card_surface')).borderRadius(16)
      .border({ width: 0.75, color: '#14FFFFFF' })
      .hoverEffect(HoverEffect.Highlight)
      .bindContextMenu(this.listContextMenu(tile), isHarmonyPc() ? ResponseType.RightClick : ResponseType.LongPress)
      .onClick(() => this.openTile(tile))
  }

  @Builder private tileView(slot: MosaicSlot) {
    Stack({ alignContent: Alignment.TopStart }) {
      if (slot.tile.cover) {
        Image(slot.tile.cover).sourceSize({ width: 384, height: 384 }).autoResize(true).width('100%').height('100%').objectFit(ImageFit.Cover)
      } else {
        if (slot.tile.iconKind === 'heart') {
          Column() { Image($r('app.media.ic_heart_fill')).width(52).height(52) }
            .width('100%').height('100%').justifyContent(FlexAlign.Center)
            .linearGradient({ angle: 135, colors: [['#5E1D28', 0], ['#B8334A', 1]] })
        } else {
          Column() { Image(this.tileIcon(slot.tile.iconKind)).width(50).height(50).fillColor(ACCENT) }
            .width('100%').height('100%').justifyContent(FlexAlign.Center)
            .linearGradient({ angle: 135, colors: [[this.gradFor(slot.tile.name)[0], 0], [this.gradFor(slot.tile.name)[1], 1]] })
        }
      }
      Column().width('100%').height('100%')
        .linearGradient({ angle: 180, colors: [['#05070A00', 0.3], ['#D805070A', 1]] })
      Column() {
        Row() {
          Blank()
          Text(slot.tile.count).fontSize(10).fontColor('#F0FFFFFF')
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .backgroundColor('#73000000').borderRadius(9).maxLines(1)
        }.width('100%')
        Blank()
        Column({ space: 3 }) {
          Text(slot.tile.name).fontSize(15).fontWeight(FontWeight.Bold).fontColor('#F6F6F8')
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
          Text(slot.tile.detail).fontSize(11).fontColor('#C9FFFFFF')
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
        }.alignItems(HorizontalAlign.Start).width('100%')
      }.width('100%').height('100%').padding(12)
    }.width(slot.w).height(slot.h).borderRadius(18).border({ width: 0.8, color: '#1AFFFFFF' }).clip(true)
      .position({ x: slot.x, y: slot.y })
      .bindContextMenu(this.tileContextMenu(slot), isHarmonyPc() ? ResponseType.RightClick : ResponseType.LongPress)
      .onClick(() => this.openTile(slot.tile))
  }

  build() {
    Scroll(this.scroller) {
      Column({ space: 8 }) {
        if (this.viewMode === 'list') {
          ForEach(this.orderedTiles, (tile: LibraryTile) => {
            this.listRowView(tile)
          }, (tile: LibraryTile, idx: number) => `list:${tile.tileKey}:${tile.count}:${tile.cover}#${idx}`)
        } else {
          Stack({ alignContent: Alignment.TopStart }) {
            ForEach(this.slots, (slot: MosaicSlot) => {
              this.tileView(slot)
            }, (slot: MosaicSlot) => `${slot.tile.tileKey}:${slot.tile.cover}:${Math.round(slot.x)}:${Math.round(slot.y)}:${Math.round(slot.w)}:${Math.round(slot.h)}`)
          }.width('100%').height(this.mosaicHeight)
        }
      }.width('100%').padding({ top: this.contentTop + 12, bottom: 180 })
    }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).fadingEdge(false)
      .onDidScroll((x: number, y: number, state: ScrollState) => { if (state !== ScrollState.Idle) this.onScroll(this.scroller.currentOffset().yOffset); })
  }
}
