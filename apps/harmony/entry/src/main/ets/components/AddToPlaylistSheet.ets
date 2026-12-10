import { curves, uiMaterial } from '@kit.ArkUI';
import { Song } from '../model/Song';
import { MusicPlaylist, songKey } from '../services/MusicLibrary';
import { LIBRARY_PLATFORM_TABS, LibraryPlatformTabSpec, libraryPlaylistOwner } from './LibraryView';
import { MaterialBall, musicButtonPress } from './MaterialControls';
import { ACCENT, ON_ACCENT, TEXT, MUTED } from './Theme';

export interface AddPlatformOption {
  id: string;
  label: string;
  icon: Resource;
  count: number;
  loggedIn: boolean;
}

/** 严格过滤掉收藏/我喜欢、最近播放与本地音乐，仅保留可添加歌曲的目标歌单。 */
export function isAddTargetPlaylist(playlist: MusicPlaylist): boolean {
  if (!playlist || playlist.isFavorite) return false;
  if (playlist.kind && playlist.kind !== 'lx') return false;
  const id = (playlist.id || '').trim().toLowerCase();
  if (!id) return false;
  if (id === 'huawei-favorites' || id === 'huawei-recent') return false;
  if (id.endsWith(':fav') || id.endsWith(':recent')) return false;
  return true;
}

/**
 * 歌曲添加到歌单独立页（两步固定半透毛玻璃页，上模糊、下穿透）：
 * - 第一步：先选择目标平台（LxMine 本地歌单 + 华为音乐 / QQ 音乐 / 网易云音乐 / 酷狗音乐 / 酷我音乐）；
 * - 第二步：展示该平台下全部非收藏歌单，支持随时点左上返回或系统返回键退回上一步重选平台。
 */
@Component
export struct AddToPlaylistSheet {
  @Prop song: Song;
  @Prop playlists: MusicPlaylist[] = [];
  @Prop loggedInPlatforms: string[] = [];
  @Prop @Watch('onSelectedPlatformChanged') selectedPlatform: string = '';
  @Prop bottomInset: number = 16;
  @State private hasStepped: boolean = false;
  onSelectPlatform: (platformId: string) => void = () => {};
  onSelectPlaylist: (playlist: MusicPlaylist) => void = () => {};
  onClose: () => void = () => {};

  private onSelectedPlatformChanged(): void {
    this.hasStepped = true;
  }

  private platformStepTransition(): TransitionEffect {
    return this.hasStepped
      ? TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ x: -28 }))
        .animation({ curve: curves.springMotion(0.46, 0.84) })
      : TransitionEffect.IDENTITY;
  }

  private playlistStepTransition(): TransitionEffect {
    return TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ x: 42 }))
      .animation({ curve: curves.springMotion(0.46, 0.84) });
  }

  private playlistsFor(platformId: string): MusicPlaylist[] {
    const out: MusicPlaylist[] = [];
    for (const p of this.playlists) {
      if (!isAddTargetPlaylist(p)) continue;
      if (libraryPlaylistOwner(p) === platformId) {
        out.push(p);
      }
    }
    return out;
  }

  private platformOptions(): AddPlatformOption[] {
    const out: AddPlatformOption[] = [];
    for (const spec of LIBRARY_PLATFORM_TABS) {
      const lists = this.playlistsFor(spec.id);
      const logged = spec.id === 'lm' ? true : this.loggedInPlatforms.indexOf(spec.id) >= 0;
      if (spec.id === 'lm' || logged || lists.length > 0) {
        out.push({
          id: spec.id,
          label: spec.id === 'lm' ? 'LxMine 本地歌单' : spec.label,
          icon: spec.icon,
          count: lists.length,
          loggedIn: logged,
        });
      }
    }
    return out;
  }

  private platformSpec(id: string): LibraryPlatformTabSpec {
    for (const spec of LIBRARY_PLATFORM_TABS) {
      if (spec.id === id) return spec;
    }
    return LIBRARY_PLATFORM_TABS[0];
  }

  private platformDisplayName(id: string): string {
    if (id === 'lm') return 'LxMine 本地歌单';
    return this.platformSpec(id).label;
  }

  private playlistCover(playlist: MusicPlaylist): string {
    const custom = (playlist.customCover || '').trim();
    if (custom) return custom;
    const songs = playlist.songs ?? [];
    for (const item of songs) {
      const url = (item?.coverUrl || '').trim();
      if (url) return url;
    }
    return '';
  }

  private containsTargetSong(playlist: MusicPlaylist): boolean {
    const key = songKey(this.song);
    if (!key) return false;
    if (Array.isArray(playlist.songIds) && playlist.songIds.indexOf(key) >= 0) return true;
    const songs = playlist.songs ?? [];
    for (const item of songs) {
      if (item && songKey(item) === key) return true;
    }
    return false;
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      // 内容滚动区通透直达底部（下穿透），两步切换带统一弹簧水平滑动 + 淡入淡出过渡
      if (!this.selectedPlatform) {
        List({ space: 10 }) {
          ForEach(this.platformOptions(), (opt: AddPlatformOption) => {
            ListItem() {
              Row({ space: 14 }) {
                Stack({ alignContent: Alignment.Center }) {
                  Image(opt.icon).width(24).height(24).borderRadius(6).objectFit(ImageFit.Contain)
                }
                  .width(42)
                  .height(42)
                  .borderRadius(12)
                  .backgroundColor($r('app.color.card_surface'))

                Column({ space: 3 }) {
                  Text(opt.label)
                    .fontSize(15.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(TEXT)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(
                    opt.count > 0
                      ? (opt.id === 'lm' ? `${opt.count} 个自建歌单` : `${opt.count} 个歌单 · 支持云端双向同步`)
                      : (opt.id === 'lm' ? '暂无自建歌单，可先在曲库新建' : '暂无可添加歌单，可先在曲库新建或同步')
                  )
                    .fontSize(12)
                    .fontColor(MUTED)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)

                Text('›')
                  .fontSize(20)
                  .fontColor(MUTED)
              }
                .width('100%')
                .padding({ left: 14, right: 16, top: 12, bottom: 12 })
                .borderRadius(16)
                .backgroundColor($r('app.color.card_surface'))
                .onClick(() => { this.onSelectPlatform(opt.id); })
            }
          }, (opt: AddPlatformOption) => `${opt.id}:${opt.count}:${opt.loggedIn ? 1 : 0}`)
        }
          .width('100%')
          .height('100%')
          .padding({ left: 20, right: 20 })
          .contentStartOffset(96)
          .contentEndOffset(Math.max(24, this.bottomInset + 16))
          .scrollBar(BarState.Off)
          .fadingEdge(false)
          .transition(this.platformStepTransition())
      } else {
        Column() {
          if (this.playlistsFor(this.selectedPlatform).length === 0) {
            Column({ space: 14 }) {
              Image(this.platformSpec(this.selectedPlatform).icon).width(44).height(44).borderRadius(11)
              Text(`「${this.platformDisplayName(this.selectedPlatform)}」下暂无可添加的歌单`)
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(TEXT)
                .textAlign(TextAlign.Center)
              Text('（已自动过滤收藏与最近播放，可在曲库对应平台中新建或同步歌单）')
                .fontSize(12)
                .fontColor(MUTED)
                .textAlign(TextAlign.Center)
              Button('返回选择其他平台', { type: ButtonType.Normal })
                .attributeModifier(musicButtonPress)
                .height(38)
                .padding({ left: 18, right: 18 })
                .borderRadius(19)
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(ON_ACCENT)
                .backgroundColor(ACCENT)
                .stateEffect(false)
                .onClick(() => { this.onSelectPlatform(''); })
            }
              .width('100%')
              .height('100%')
              .padding({ left: 28, right: 28, top: 96, bottom: 32 })
              .justifyContent(FlexAlign.Center)
          } else {
            List({ space: 8 }) {
              ForEach(this.playlistsFor(this.selectedPlatform), (playlist: MusicPlaylist) => {
                ListItem() {
                  Row({ space: 12 }) {
                    Stack({ alignContent: Alignment.Center }) {
                      Image($r('app.media.ic_music')).width(20).height(20).fillColor(ACCENT)
                      if (this.playlistCover(playlist)) {
                        Image(this.playlistCover(playlist))
                          .width('100%').height('100%').objectFit(ImageFit.Cover)
                      }
                    }
                      .width(46)
                      .height(46)
                      .borderRadius(11)
                      .clip(true)
                      .backgroundColor($r('app.color.card_surface'))

                    Column({ space: 4 }) {
                      Text(playlist.name || '未命名歌单')
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(TEXT)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(`${playlist.songs?.length ?? playlist.songIds?.length ?? 0} 首歌曲`)
                        .fontSize(12)
                        .fontColor(MUTED)
                        .maxLines(1)
                    }.alignItems(HorizontalAlign.Start).layoutWeight(1)

                    if (this.containsTargetSong(playlist)) {
                      Text('已在歌单')
                        .fontSize(11)
                        .fontColor(ACCENT)
                        .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                        .borderRadius(9)
                        .backgroundColor('#1F64D2FF')
                    } else {
                      Text('添加')
                        .fontSize(12)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(ACCENT)
                        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                        .borderRadius(12)
                        .backgroundColor('#1F64D2FF')
                    }
                  }
                    .width('100%')
                    .padding({ left: 12, right: 14, top: 10, bottom: 10 })
                    .borderRadius(15)
                    .backgroundColor($r('app.color.card_surface'))
                    .onClick(() => { this.onSelectPlaylist(playlist); })
                }
              }, (playlist: MusicPlaylist) => `${playlist.id}:${playlist.songs?.length ?? 0}:${playlist.updatedAt}`)
            }
              .width('100%')
              .height('100%')
              .padding({ left: 20, right: 20 })
              .contentStartOffset(96)
              .contentEndOffset(Math.max(24, this.bottomInset + 16))
              .scrollBar(BarState.Off)
              .fadingEdge(false)
          }
        }
          .width('100%')
          .height('100%')
          .transition(this.playlistStepTransition())
      }

      // 仅顶部悬浮标题区下方做单向渐进模糊（上模糊、下穿透）
      Column()
        .width('100%')
        .height(98)
        .linearGradientBlur(26, {
          fractionStops: [[1, 0], [1, 0.56], [0.45, 0.84], [0, 1]],
          direction: GradientDirection.Bottom
        })
        .hitTestBehavior(HitTestMode.None)

      Row({ space: 12 }) {
        if (this.selectedPlatform) {
          // 严格复用 PageHeader 同款 38vp 沉浸光感返回球（MaterialBall + 16vp 材质上伸）
          MaterialBall({
            icon: $r('app.media.ic_back'),
            diameter: 38,
            label: '返回选择平台',
            symbol: true,
            action: () => { this.onSelectPlatform(''); }
          })
            .transition(
              TransitionEffect.OPACITY
                .combine(TransitionEffect.scale({ x: 0.72, y: 0.72 }))
                .animation({ curve: curves.springMotion(0.42, 0.86) })
            )
        }

        Column({ space: 2 }) {
          Text(this.selectedPlatform ? this.platformDisplayName(this.selectedPlatform) : '添加到歌单')
            .fontSize(21)
            .fontWeight(FontWeight.Bold)
            .fontColor(TEXT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(
            this.selectedPlatform
              ? `选择要加入的歌单 · ${this.song.name}`
              : `先选择平台 · ${this.song.name}${this.song.singer ? ' - ' + this.song.singer : ''}`
          )
            .fontSize(12)
            .fontColor(MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)

        Button('关闭')
          .attributeModifier(musicButtonPress)
          .buttonStyle(ButtonStyleMode.TEXTUAL)
          .backgroundColor(Color.Transparent)
          .systemMaterial(uiMaterial.Material.empty)
          .fontSize(14)
          .fontColor(MUTED)
          .onClick(() => { this.onClose(); })
      }
        .width('100%')
        .padding({ left: 20, right: 16, top: 20, bottom: 10 })
        .alignItems(VerticalAlign.Center)
        .clip(false)
    }
      .width('100%')
      .height('100%')
      .clip(false)
      .id('add-to-playlist-sheet')
  }
}
