import { curves, uiMaterial } from '@kit.ArkUI';
import { musicButtonPress, musicMaterial, musicMenuMaterial, HdsExquisiteCapsule, MaterialSelect, MaterialToggle, MaterialSurface, MATERIAL_PRESS_SCALE, EXQUISITE_PRESS_SCALE } from './MaterialControls';
import { SmoothSlider } from './SmoothSlider';
import { PRODUCT_NAME, VERSION_NAME } from 'BuildProfile';
import { SyncSourcePayload, TrustedDevice } from '../services/LanSyncClient';
import { LanDevice } from '../services/LanDiscovery';
import { LyricPreferences } from '../services/LyricPreferences';
import { MINE_RADIO_MODES, MineRadioMode } from '../model/MineRadioModes';
import { TEXT, MUTED, ACCENT, ON_ACCENT, devicePlatformName } from './Theme';
import {
  AUDIO_FX_BAND_LABELS,
  AUDIO_FX_PRESETS,
  AudioFxConfig,
  AudioFxPreset,
  audioFxSummary,
  defaultAudioFxConfig,
  effectiveAudioFxBands
} from '../services/AudioFxPresets';
import { SMART_STAGE_MODE_ID, SMART_STAGE_MODE_TIP } from '../services/SmartStageSelector';
import { SHORTCUT_ACTIONS, ShortcutActionDef, defaultShortcutBindings, formatKeyEventCombo } from '../services/KeyboardShortcuts';
import { HOME_CHIP_ITEMS, HomeChipItem } from './HomeChips';
import {
  QUALITY_BUCKETS,
  QualityOptionItem,
  qualityBucketLabel,
  qualityOptionsForBucket,
  qualityShortLabelForBucket,
  qualityValueForBucket,
} from '../services/QualityCatalog';
import {
  HuaweiMusicConfig,
  HuaweiStatusSnapshot,
  defaultHuaweiConfig,
} from '../services/HuaweiMusicService';
import {
  PlatformAccountRecord,
  PlatformAccountsSnapshot,
  defaultPlatformAccountsSnapshot,
} from '../services/PlatformAccountsService';

interface SettingsCopy { title: string; detail: string; }
interface SettingsLink { title: string; detail: string; action: () => void; label?: string; }
interface SettingsToggle { title: string; detail: string; value: boolean; action: (value: boolean) => void; }
interface SettingsSelect { title: string; detail: string; labels: string[]; values: string[]; current: string; action: (value: string) => void; }
interface LineLimitOption { count: number; label: string; }
interface ReverbChoice { id: string; label: string; }
interface AccountTileEntry { id: string; name: string; icon: Resource; isVip: boolean; sub: string; }

const REVERB_CHOICES: ReverbChoice[] = [
  { id: 'none', label: '无混响' },
  { id: 'small', label: '室内混响' },
  { id: 'hall', label: '音乐厅' }
];

const LINE_LIMIT_OPTIONS: LineLimitOption[] = [
  { count: 0, label: '铺满屏幕' },
  { count: 1, label: '1 行' },
  { count: 3, label: '3 行' },
  { count: 5, label: '5 行' },
  { count: 7, label: '7 行' },
  { count: 9, label: '9 行' }
];

@Component
export struct AlignedSettings {
  @Prop @Watch('panelChanged') panel: string = 'main';
  @Prop sideInset: number = 20;
  @Prop sources: SyncSourcePayload[] = [];
  @Prop activeId: string = '';
  @Prop quality: string = '128k';
  @Prop qualityPrefsJson: string = '{}';
  @Prop activeQualityBucket: string = 'lx';
  @Prop mode: string = '列表循环';
  @Prop styleName: string = 'mine-7';
  @Prop resolvedStyleLabel: string = '';
  @Prop audioFx: AudioFxConfig = defaultAudioFxConfig();
  @Prop autoMixEnabled: boolean = false;
  @Prop playPauseFadeEnabled: boolean = true;
  @Prop stageResetCameraOnSong: boolean = true;
  @Prop stageBgOpacity: number = 0.78;
  @Prop stageBgMode: string = 'cover';
  @Prop stageBgBlur: number = 0;
  @Prop stageBgScale: number = 1.0;
  @Prop stageBgCustom: boolean = false;
  @Prop pageBgOpacity: number = 0.35;
  @Prop pageBgMode: string = 'cover';
  @Prop pageBgBlur: number = 0;
  @Prop pageBgScale: number = 1.0;
  @Prop pageBgCustom: boolean = false;
  @Prop appearance: string = 'system';
  @Prop showBoostImmersive: boolean = false;
  @Prop boostImmersive: boolean = false;
  @Prop materialLevelLabel: string = '';
  @Prop startupAnimation: boolean = true;
  @Prop resumeOnStartup: boolean = false;
  @Prop gripEnabled: boolean = false;
  @Prop gripSupported: boolean = false;
  @Prop allowLandscapeLocked: boolean = true;
  @Prop mixWithOthers: boolean = false;
  @Prop refreshAlgoDoubleTap: boolean = true;
  @Prop lanAutoSync: boolean = false;
  @Prop lanHandoffEnabled: boolean = true;
  @Prop islandAlign: string = 'auto';
  @Prop islandWidthDelta: number = 0;
  @Prop islandHeightDelta: number = 0;
  @Prop islandOffsetX: number = 0;
  @Prop islandOffsetY: number = 0;
  @Prop islandPreviewActive: boolean = false;
  @Prop trustCircleTransitive: boolean = true;
  @Prop lanLocalAddress: string = '';
  @Prop carDetail: string = '';
  @Prop completedDownloads: number = 0;
  @Prop downloadDetail: string = '';
  @Prop dislikedCount: number = 0;
  @Prop blockedArtistsCount: number = 0;
  @Prop hiddenHomeSectionsJson: string = '[]';
  @Prop devices: LanDevice[] = [];
  @Prop trustedDevices: TrustedDevice[] = [];
  @Prop lanSsid: string = '';
  @Prop soundfieldSummary: string = '多设备协同 · 拖拽摆位与声学校准';
  @Prop message: string = '';
  @Prop lyrics: LyricPreferences = { colorMode: 'cover-gradient', primary: '#7DD3FC', secondary: '#A5B4FC', showTranslation: true, showRomaji: true, scale: 1, lineSpacing: 1.2, maxLines: 0 };
  @Prop lyricOffset: number = 0;
  @Prop previewPrimary: string = '#7DD3FC';
  @Prop previewSecondary: string = '#A5B4FC';
  @Prop previewText: string = '音乐在这里，与你相遇';
  @Prop contentTop: number = 82;
  @Prop updateChecking: boolean = false;
  @Prop isHarmonyPc: boolean = false;
  @Prop volume: number = 1.0;
  @Prop desktopLyrics: boolean = false;
  @Prop desktopLyricsLocked: boolean = false;
  @Prop desktopLyricShowTranslation: boolean = true;
  @Prop desktopLyricShowRomaji: boolean = true;
  @Prop @Watch('onDesktopLyricsScroll') desktopLyricsScrollToken: number = 0;
  @Prop mobileDesktopLyrics: boolean = false;
  @Prop mobileDesktopLyricsLocked: boolean = false;
  @Prop mobileDesktopLyricsSupported: boolean = false;
  @Prop desktopLyricSize: number = 1.0;
  @Prop desktopLyricLines: number = 3;
  @Prop desktopLyricColorMode: string = 'cover-gradient';
  @Prop desktopLyricColor: string = '#7DD3FC';
  @Prop desktopLyricColor2: string = '#A5B4FC';
  @Prop desktopPreviewPrimary: string = '#7DD3FC';
  @Prop desktopPreviewSecondary: string = '#A5B4FC';
  @Prop wallpaperMode: boolean = false;
  @Prop wallpaperBgOpacity: number = 0.42;
  @Prop wallpaperOverallOpacity: number = 0.95;
  @Prop spatialSystemActive: boolean = false;
  @Prop bluetoothCarLyricsEnabled: boolean = false;
  @Prop bluetoothCarLyricsMode: string = 'title';
  @Prop bluetoothAudioConnected: boolean = false;
  @Prop shortcutsEnabled: boolean = true;
  @Prop shortcuts: Record<string, string> = defaultShortcutBindings();
  @Prop huaweiStatus: HuaweiStatusSnapshot = {
    configured: false,
    digestConfigured: false,
    loggedIn: false,
    authPending: false,
    syncing: false,
    config: defaultHuaweiConfig(),
    snsUserId: '',
    displayName: '',
    membership: null,
    syncStats: null,
    favoriteCount: 0,
    recentCount: 0,
    hasSavedCredential: false,
    savedAccountMasked: '',
    autoReloginEnabled: false,
    sessionUpdatedAt: 0,
    lastError: '',
  };
  @Prop huaweiSummary: string = '未登录 · 官方网页直接登录华为账号，同步歌单与会员信息';
  @Prop accountsStatus: PlatformAccountsSnapshot = defaultPlatformAccountsSnapshot();
  @Prop accountsSummary: string = '未登录 · 支持华为、QQ、网易云、酷狗、酷我账号同步歌单与会员优先播放';
  @Prop accountSyncingPlatform: string = '';
  @Prop @Watch('onSelectedAccountTabChanged') selectedAccountTab: string = 'hw';
  @State private accountMenuOpen: boolean = false;
  @State private primaryDraft: string = '';
  @State private secondaryDraft: string = '';
  @State private offsetDraft: string = '0';
  @State private directTargetDraft: string = '';
  @State private recordingShortcutId: string = '';
  @State private shortcutConflictMsg: string = '';
  @State private styleMenuOpen: boolean = false;
  @State private hasPanelTransitioned: boolean = false;
  @State private desktopLyricsAnchorY: number = 900;
  private pendingDesktopLyricsScroll: boolean = false;
  @StorageProp('lxmineBoostImmersive') private boostImmersiveStorage: boolean = false;
  scroller: Scroller = new Scroller();
  private subScroller: Scroller = new Scroller();
  onScroll: (value: number) => void = () => {};
  onOpenSources: () => void = () => {};
  onPanel: (value: string) => void = () => {};
  onDownloads: () => void = () => {};
  onSend: (device: LanDevice) => void = () => {};
  onPair: (device: LanDevice) => void = () => {};
  onRemoveTrusted: (id: string) => void = () => {};
  onSendDirect: (target: string) => void = () => {};
  onLanAutoSync: (value: boolean) => void = () => {};
  onLanHandoffEnabled: (value: boolean) => void = () => {};
  onIslandAlign: (value: string) => void = () => {};
  onIslandWidthDelta: (value: number) => void = () => {};
  onIslandHeightDelta: (value: number) => void = () => {};
  onIslandOffsetX: (value: number) => void = () => {};
  onIslandOffsetY: (value: number) => void = () => {};
  onIslandPreview: (active: boolean) => void = () => {};
  onIslandReset: () => void = () => {};
  onTrustCircleTransitive: (value: boolean) => void = () => {};
  onOpenSoundfield: () => void = () => {};
  onQuality: (value: string) => void = () => {};
  onQualityForBucket: (bucket: string, value: string) => void = () => {};
  onMode: (value: string) => void = () => {};
  onStyle: (value: string) => void = () => {};
  onAudioFx: (value: AudioFxConfig) => void = () => {};
  onAutoMix: (value: boolean) => void = () => {};
  onPlayPauseFade: (value: boolean) => void = () => {};
  onStageResetCameraOnSong: (value: boolean) => void = () => {};
  onStageBgOpacity: (value: number) => void = () => {};
  onStageBgMode: (value: string) => void = () => {};
  onStageBgBlur: (value: number) => void = () => {};
  onStageBgScale: (value: number) => void = () => {};
  onPickStageBgImage: () => void = () => {};
  onClearStageBgImage: () => void = () => {};
  onPageBgOpacity: (value: number) => void = () => {};
  onPageBgMode: (value: string) => void = () => {};
  onPageBgBlur: (value: number) => void = () => {};
  onPageBgScale: (value: number) => void = () => {};
  onPickPageBgImage: () => void = () => {};
  onClearPageBgImage: () => void = () => {};
  onAppearance: (value: string) => void = () => {};
  onBoostImmersive: (value: boolean) => void = () => {};
  onBluetoothCarLyrics: (value: boolean) => void = () => {};
  onBluetoothCarLyricsMode: (value: string) => void = () => {};
  onResume: (value: boolean) => void = () => {};
  onStartup: (value: boolean) => void = () => {};
  onGrip: (value: boolean) => void = () => {};
  onAllowLandscapeLocked: (value: boolean) => void = () => {};
  onMixWithOthers: (value: boolean) => void = () => {};
  onRefreshAlgoDoubleTap: (value: boolean) => void = () => {};
  onClearDisliked: () => void = () => {};
  onManageBlockedArtists: () => void = () => {};
  onToggleHomeSection: (id: string, visible: boolean) => void = () => {};
  onColorMode: (value: string) => void = () => {};
  onPrimary: (value: string) => void = () => {};
  onSecondary: (value: string) => void = () => {};
  onPickPrimaryColor: () => void = () => {};
  onPickSecondaryColor: () => void = () => {};
  onTranslation: (value: boolean) => void = () => {};
  onRomaji: (value: boolean) => void = () => {};
  onScale: (value: number) => void = () => {};
  onLineSpacing: (value: number) => void = () => {};
  onMaxLines: (value: number) => void = () => {};
  onOffset: (value: number) => void = () => {};
  onCheckUpdate: () => void = () => {};
  onVolume: (value: number) => void = () => {};
  onDesktopLyrics: (value: boolean) => void = () => {};
  onDesktopLyricsLocked: (value: boolean) => void = () => {};
  onDesktopLyricShowTranslation: (value: boolean) => void = () => {};
  onDesktopLyricShowRomaji: (value: boolean) => void = () => {};
  onMobileDesktopLyrics: (value: boolean) => void = () => {};
  onMobileDesktopLyricsLocked: (value: boolean) => void = () => {};
  onDesktopLyricSize: (value: number) => void = () => {};
  onDesktopLyricLines: (value: number) => void = () => {};
  onDesktopLyricColorMode: (value: string) => void = () => {};
  onPickDesktopPrimaryColor: () => void = () => {};
  onPickDesktopSecondaryColor: () => void = () => {};
  onWallpaperMode: (value: boolean) => void = () => {};
  onWallpaperBgOpacity: (value: number) => void = () => {};
  onWallpaperOverallOpacity: (value: number) => void = () => {};
  onShortcutsEnabled: (value: boolean) => void = () => {};
  onShortcutChange: (actionId: string, combo: string) => void = () => {};
  onResetShortcuts: () => void = () => {};
  onHuaweiSaveConfig: (next: HuaweiMusicConfig, toast: string) => void = () => {};
  onHuaweiBrowserLogin: () => void = () => {};
  onHuaweiPasswordLogin: () => void = () => {};
  onHuaweiReloginNow: () => void = () => {};
  onHuaweiToggleAutoRelogin: (value: boolean) => void = () => {};
  onHuaweiClearCredential: () => void = () => {};
  onHuaweiCancelLogin: () => void = () => {};
  onHuaweiManualLogin: () => void = () => {};
  onHuaweiRefreshMembership: () => void = () => {};
  onHuaweiSync: () => void = () => {};
  onHuaweiLogout: () => void = () => {};
  onAccountVipPriority: (value: boolean) => void = () => {};
  onAccountMergeFavorites: (value: boolean) => void = () => {};
  onAccountMergeRecent: (value: boolean) => void = () => {};
  onAccountSyncOption: (platform: string, key: string, value: boolean) => void = () => {};
  onAccountWebLogin: (platform: string) => void = () => {};
  onAccountCookieLogin: (platform: string) => void = () => {};
  onAccountSync: (platform: string) => void = () => {};
  onAccountRefresh: (platform: string) => void = () => {};
  onAccountLogout: (platform: string) => void = () => {};

  aboutToAppear(): void {
    this.primaryDraft = this.lyrics.primary;
    this.secondaryDraft = this.lyrics.secondary;
    this.offsetDraft = `${this.lyricOffset}`;
  }

  private panelChanged(): void {
    this.hasPanelTransitioned = true;
    if (this.panel !== 'main') {
      if (this.panel === 'lyrics' && this.pendingDesktopLyricsScroll) {
        this.scrollToDesktopLyricsSection();
      } else {
        setTimeout(() => { try { this.subScroller.scrollTo({ xOffset: 0, yOffset: 0 }); } catch (_) {} }, 16);
      }
    }
  }

  private onDesktopLyricsScroll(): void {
    if (this.desktopLyricsScrollToken <= 0) return;
    this.pendingDesktopLyricsScroll = true;
    if (this.panel === 'lyrics') {
      this.scrollToDesktopLyricsSection();
    }
  }

  private scrollToDesktopLyricsSection(): void {
    this.pendingDesktopLyricsScroll = false;
    setTimeout(() => {
      try {
        const targetY = Math.max(0, this.desktopLyricsAnchorY - this.contentTop - 16);
        this.subScroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { duration: 280, curve: Curve.EaseOut } });
      } catch (_) {}
    }, 90);
  }

  private showInfoDialog(title: string, message: string): void {
    try {
      this.getUIContext().showAlertDialog({
        title,
        message,
        systemMaterial: musicMenuMaterial(),
        confirm: { value: '知道了', action: () => {} }
      });
    } catch (_) {}
  }

  private showSmartStageTip(): void {
    this.showInfoDialog('随声绘色', SMART_STAGE_MODE_TIP);
  }

  private showBoostImmersiveTip(): void {
    this.showInfoDialog(
      '强化沉浸光感',
      '开启后，界面控件将强制启用最高档（EXQUISITE）满血实时材质与光效渲染，可能会引起部分设备出现卡顿、掉帧与发热，请根据设备实际表现酌情开启。'
    );
  }

  private showAutoMixTip(): void {
    this.showInfoDialog(
      '混韵天成',
      '开启后，系统将自动分析前后两首歌曲的节奏、尾奏与前奏区间，在歌曲结尾提前预载下一首并以平滑过渡曲线无缝衔接，避免切歌生硬中断。'
    );
  }

  private styleLabelOf(id: string): string {
    return MINE_RADIO_MODES.find((m: MineRadioMode) => m.id === id)?.label ?? '默认动效';
  }

  @Builder private infoDotButton(label: string, action: () => void) {
    Button('!')
      .width(20).height(20).padding(0).fontSize(11).fontWeight(FontWeight.Bold)
      .fontColor(ACCENT).backgroundColor('#2264D2FF').borderRadius(10)
      .accessibilityText(label)
      .onClick(() => action())
  }

  @Builder private sliderResetButton(active: boolean, label: string, action: () => void) {
    Button({ type: ButtonType.Circle }) {
      Image($r('app.media.refresh')).width(14).height(14).fillColor(active ? ACCENT : MUTED)
    }
      .width(28).height(28).padding(0).backgroundColor('#14FFFFFF')
      .opacity(active ? 1 : 0.55)
      .accessibilityText(label)
      .onClick(() => action())
  }

  @Builder private styleMenuPanel() {
    Scroll() {
      Column({ space: 2 }) {
        ForEach(MINE_RADIO_MODES, (mode: MineRadioMode) => {
          Row({ space: 8 }) {
            Column({ space: 2 }) {
              Text(mode.label)
                .fontSize(14)
                .fontWeight(this.styleName === mode.id ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.styleName === mode.id ? ACCENT : TEXT)
                .maxLines(1)
              if (mode.id === SMART_STAGE_MODE_ID && this.styleName === SMART_STAGE_MODE_ID && this.resolvedStyleLabel) {
                Text(`当前匹配：${this.resolvedStyleLabel}`)
                  .fontSize(11).fontColor(MUTED).maxLines(1)
              }
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            if (mode.id === SMART_STAGE_MODE_ID) {
              Button('!')
                .width(22).height(22).padding(0).fontSize(12).fontWeight(FontWeight.Bold)
                .fontColor(ACCENT).backgroundColor('#2264D2FF').borderRadius(11)
                .accessibilityText('随声绘色说明')
                .onClick(() => {
                  this.styleMenuOpen = false;
                  this.showSmartStageTip();
                })
            }
            if (this.styleName === mode.id) {
              Text('✓').fontSize(13).fontWeight(FontWeight.Bold).fontColor(ACCENT)
            }
          }
          .width(220)
          .padding({ left: 14, right: 12, top: 10, bottom: 10 })
          .borderRadius(12)
          .backgroundColor(this.styleName === mode.id ? '#1C64D2FF' : Color.Transparent)
          .onClick(() => {
            this.styleMenuOpen = false;
            this.onStyle(mode.id);
          })
        }, (mode: MineRadioMode) => mode.id)
      }.padding(6)
    }.constraintSize({ maxHeight: 360 }).scrollBar(BarState.Off).fadingEdge(false)
  }

  private parsedQualityPrefs(): Record<string, string> {
    try {
      const obj = JSON.parse(this.qualityPrefsJson || '{}') as Record<string, string>;
      return obj && typeof obj === 'object' ? obj : {};
    } catch (_) {
      return {};
    }
  }

  private qualitySummary(): string {
    const prefs = this.parsedQualityPrefs();
    const b = this.activeQualityBucket || 'lx';
    const val = qualityValueForBucket(prefs, b, this.quality);
    return `${qualityBucketLabel(b)} ${qualityShortLabelForBucket(b, val)}`;
  }

  private bucketQualityOptions(bucket: string): QualityOptionItem[] {
    return qualityOptionsForBucket(bucket);
  }

  private bucketQualityLabels(bucket: string): string[] {
    return this.bucketQualityOptions(bucket).map((o: QualityOptionItem) => o.label);
  }

  private bucketQualityValues(bucket: string): string[] {
    return this.bucketQualityOptions(bucket).map((o: QualityOptionItem) => o.value);
  }

  private appearanceSummary(): string {
    const themeLabel = this.appearance === 'light' ? '浅色' : (this.appearance === 'dark' ? '深色' : '跟随系统');
    const styleObj = MINE_RADIO_MODES.find((m: MineRadioMode) => m.id === this.styleName);
    const styleLabel = styleObj ? styleObj.label : '默认动效';
    return `${themeLabel} · ${styleLabel}`;
  }

  private lyricSummary(): string {
    const scalePct = Math.round((this.lyrics.scale ?? 1) * 100);
    const spacingPct = Math.round((this.lyrics.lineSpacing ?? 1.2) * 100);
    const limitLabel = (this.lyrics.maxLines ?? 0) > 0 ? `${this.lyrics.maxLines} 行` : '铺满';
    return `字号 ${scalePct}% · 行距 ${spacingPct}% · ${limitLabel}`;
  }

  @Builder private title(value: string) {
    Text(value).fontSize(14).fontWeight(FontWeight.Medium).fontColor(MUTED).width('100%').padding({ top: 22, bottom: 10, left: 4 })
  }
  @Builder private copy($$: SettingsCopy) {
    Column({ space: 5 }) {
      Text($$.title).fontSize(16).fontColor(TEXT).maxLines(2).width('100%')
      if ($$.detail) { Text($$.detail).fontSize(12).fontColor(MUTED).maxLines(3).width('100%') }
    }.alignItems(HorizontalAlign.Start).layoutWeight(1)
  }
  @Builder private link($$: SettingsLink) {
    Row({ space: 12 }) {
      this.copy({ title: $$.title, detail: $$.detail })
      Text($$.label ?? '›').fontSize(14).fontColor(MUTED).maxLines(1)
    }.width('100%').padding(18).borderRadius(16).hoverEffect(HoverEffect.Highlight).onClick($$.action)
  }
  @Builder private toggle($$: SettingsToggle) {
    Row({ space: 12 }) {
      this.copy({ title: $$.title, detail: $$.detail })
      MaterialToggle({ value: $$.value, label: $$.title, onChange: $$.action })
    }.width('100%').padding(18)
  }
  @Builder private select($$: SettingsSelect) {
    Row({ space: 10 }) {
      this.copy({ title: $$.title, detail: $$.detail })
      MaterialSelect({ labels: $$.labels, values: $$.values, value: $$.current, label: $$.title, onChange: $$.action })
    }.width('100%').padding({ left: 18, right: 12, top: 12, bottom: 12 })
  }

  /** 一级设置页：清爽分层入口，详尽选项归入对应二级页面。 */
  @Builder private main() {
    this.title('账号与音源')
    Column({ space: 1 }) {
      this.link({
        title: '音乐平台账号',
        detail: this.accountsSummary,
        action: () => {
          this.onPanel('accounts');
        }
      })
      this.link({
        title: this.sources.find((source: SyncSourcePayload) => source.id === this.activeId)?.name ?? this.sources[0]?.name ?? '未添加音源',
        detail: `${this.sources.length} 个音源 · 当前使用`,
        action: this.onOpenSources
      })
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)

    this.title('个性化与播放')
    Column({ space: 1 }) {
      this.link({
        title: '播放与音效',
        detail: `${this.qualitySummary()} · ${audioFxSummary(this.audioFx)}${this.autoMixEnabled ? ' · 混韵天成' : ''}`,
        action: () => this.onPanel('playback')
      })
      this.link({
        title: '外观与背景',
        detail: this.appearanceSummary(),
        action: () => this.onPanel('appearance')
      })
      this.link({
        title: '歌词设置',
        detail: this.lyricSummary(),
        action: () => this.onPanel('lyrics')
      })
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)

    this.title('系统与互联')
    Column({ space: 1 }) {
      this.link({
        title: '下载管理',
        detail: this.downloadDetail || `${this.completedDownloads} 首已完成`,
        action: this.onDownloads,
        label: '查看'
      })
      this.link({
        title: '局域网同步',
        detail: this.lanAutoSync ? '已开启信任圈自动同步 · 手机、平板与电脑双向合并' : '设备信任圈 · 手机、平板与电脑之间双向同步歌单、音源与设置',
        action: () => this.onPanel('sync')
      })
      this.link({
        title: '自组声场 Beta',
        detail: this.soundfieldSummary,
        label: '配置',
        action: () => this.onOpenSoundfield()
      })
      this.link({
        title: '通用与交互',
        detail: this.isHarmonyPc
          ? '启动行为、推荐刷新与桌面歌词'
          : (this.gripSupported ? '启动行为、推荐刷新、智感握姿与不感兴趣管理' : '启动行为、推荐刷新与不感兴趣管理'),
        action: () => this.onPanel('general')
      })
      if (this.isHarmonyPc) {
        this.link({
          title: '快捷键管理',
          detail: this.shortcutsEnabled ? '已启用 PC 键盘快捷键，点击自定义键位' : '快捷键已关闭',
          action: () => this.onPanel('shortcuts')
        })
      }
      if (PRODUCT_NAME.toString() !== 'store') {
        this.link({ title: 'HiCar', detail: this.carDetail, action: () => this.onPanel('car'), label: '详情' })
      }
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)

    this.title('关于')
    Column({ space: 1 }) {
      this.link({ title: 'LxMine', detail: 'LX 音源 · MineRadio 视觉 · 全端统一体验', action: () => {}, label: VERSION_NAME })
      if (PRODUCT_NAME.toString() !== 'store') {
        this.link({
          title: '检查更新',
          detail: '自动通过国内加速镜像获取 GitHub 最新版 HAP 并保存到指定位置',
          action: this.onCheckUpdate,
          label: this.updateChecking ? '检测中…' : '检查'
        })
      }
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)
  }

  /** 二级页：播放与音效 */
  @Builder private playbackPanel() {
    this.title('分源音质设置')
    Column({ space: 1 }) {
      ForEach(QUALITY_BUCKETS, (bucket: string) => {
        this.select({
          title: qualityBucketLabel(bucket),
          detail: bucket === 'lx'
            ? '已导入第三方 LX 音源脚本播放与下载优先档位'
            : '官方账号播放与下载优先档位（超限自动向下兼容）',
          labels: this.bucketQualityLabels(bucket),
          values: this.bucketQualityValues(bucket),
          current: qualityValueForBucket(this.parsedQualityPrefs(), bucket, this.quality),
          action: (v: string) => this.onQualityForBucket(bucket, v),
        })
      }, (bucket: string) => `${bucket}:${qualityValueForBucket(this.parsedQualityPrefs(), bucket, this.quality)}`)
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)

    this.title('播放选项')
    Column({ space: 1 }) {
      this.select({ title: '播放顺序', detail: '列表循环 / 单曲 / 随机 / 顺序', labels: ['列表循环', '单曲循环', '随机播放', '顺序播放'], values: ['列表循环', '单曲循环', '随机播放', '顺序播放'], current: this.mode, action: this.onMode })
      this.toggle({ title: '启动时继续播放上次内容', detail: '默认关闭，保留上次歌曲和进度，打开软件保持暂停', value: this.resumeOnStartup, action: this.onResume })
      if (this.isHarmonyPc) {
        Column({ space: 8 }) {
          Row({ space: 10 }) {
            this.copy({ title: '播放音量', detail: '独立调节应用内播放音量，也可使用快捷键 Alt+↑ / ↓ / M 控制' })
            Text(`${Math.round(this.volume * 100)}%`).fontSize(13).fontWeight(FontWeight.Medium).fontColor(ACCENT)
            this.sliderResetButton(Math.abs(this.volume - 1) > 0.005, '重置播放音量', () => this.onVolume(1.0))
          }.width('100%')
          SmoothSlider({
            value: Math.round(this.volume * 100),
            min: 0,
            max: 100,
            step: 1,
            selectedColor: ACCENT,
            trackColor: '#38FFFFFF',
            thumbColor: TEXT,
            label: '播放音量',
            onLiveChange: (value: number) => this.onVolume(Math.max(0, Math.min(1, value / 100))),
            onCommit: (value: number) => this.onVolume(Math.max(0, Math.min(1, value / 100)))
          }).width('100%')
        }.width('100%').padding({ left: 18, right: 18, top: 10, bottom: 14 })
      }
      Row({ space: 12 }) {
        Column({ space: 5 }) {
          Row({ space: 6 }) {
            Text('混韵天成').fontSize(16).fontColor(TEXT)
            this.infoDotButton('混韵天成说明', () => this.showAutoMixTip())
          }
          Text('切歌时提前预载下一首并平滑淡出衔接').fontSize(12).fontColor(MUTED).maxLines(2).width('100%')
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        MaterialToggle({ value: this.autoMixEnabled, label: '混韵天成', onChange: this.onAutoMix })
      }.width('100%').padding(18)
      this.toggle({ title: '播放/暂停淡入淡出', detail: '开始播放时音量渐强、暂停时音量渐弱，避免声音戛然而止', value: this.playPauseFadeEnabled, action: this.onPlayPauseFade })
      this.toggle({ title: '切歌自动归位舞台视角', detail: '开启后每次切歌将 360° 舞台视角平滑回正；关闭则保持上一首的旋转角度', value: this.stageResetCameraOnSong, action: this.onStageResetCameraOnSong })
      if (!this.isHarmonyPc) {
        this.toggle({ title: '旋转锁定时允许播放页横屏', detail: '开启后即使系统开启竖屏锁定，横置手机仍可进入沉浸横屏', value: this.allowLandscapeLocked, action: this.onAllowLandscapeLocked })
      }
      this.toggle({ title: '允许与其他应用同时播放', detail: '开启后与其他视频、游戏或导航等应用混音播放，互不打断', value: this.mixWithOthers, action: this.onMixWithOthers })
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)

    this.title('多设备声场')
    Column({ space: 1 }) {
      this.link({
        title: '自组声场 Beta',
        detail: this.soundfieldSummary,
        label: '打开',
        action: () => this.onOpenSoundfield()
      })
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)

    this.title('音效与均衡器')
    Column({ space: 12 }) {
      Row() {
        this.copy({ title: '当前音效', detail: '可在播控栏「更多」中随时快速切换' })
        Text(audioFxSummary(this.audioFx)).fontSize(13).fontWeight(FontWeight.Medium).fontColor(ACCENT)
      }.width('100%')
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
        ForEach(AUDIO_FX_PRESETS, (preset: AudioFxPreset) => {
          Text(preset.label)
            .fontSize(12)
            .fontWeight(this.audioFx.preset === preset.id ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.audioFx.preset === preset.id ? '#081018' : TEXT)
            .padding({ left: 11, right: 11, top: 7, bottom: 7 })
            .margin({ right: 7, bottom: 7 })
            .borderRadius(15)
            .backgroundColor(this.audioFx.preset === preset.id ? ACCENT : '#16FFFFFF')
            .onClick(() => this.onAudioFx({
              preset: preset.id,
              customBands: preset.id === 'custom' ? this.audioFx.customBands.slice() : preset.bands.slice(),
              spatial: preset.spatial,
              reverb: preset.reverb,
              spatialMode: this.audioFx.spatialMode ?? 'system'
            }))
        }, (preset: AudioFxPreset) => preset.id)
      }.width('100%')
      Row({ space: 12 }) {
        this.copy({
          title: '空间音频（Spatial Audio）',
          detail: this.spatialSystemActive
            ? '当前耳机/设备已开启系统空间音频渲染'
            : '自动适配支持空间音频的耳机与多声道外放设备'
        })
        MaterialToggle({
          value: this.audioFx.spatialMode !== 'off',
          label: '空间音频',
          onChange: (value: boolean) => this.onAudioFx({
            preset: this.audioFx.preset,
            customBands: this.audioFx.customBands.slice(),
            spatial: this.audioFx.spatial,
            reverb: this.audioFx.reverb,
            spatialMode: value ? 'system' : 'off'
          })
        })
      }.width('100%')
      Row({ space: 12 }) {
        this.copy({ title: '3D 空间环绕', detail: '拓宽声场宽度，增强沉浸感' })
        MaterialToggle({
          value: this.audioFx.spatial,
          label: '3D 空间环绕',
          onChange: (value: boolean) => this.onAudioFx({
            preset: this.audioFx.preset,
            customBands: this.audioFx.customBands.slice(),
            spatial: value,
            reverb: this.audioFx.reverb,
            spatialMode: this.audioFx.spatialMode ?? 'system'
          })
        })
      }.width('100%')
      Row({ space: 8 }) {
        Text('空间混响').fontSize(15).fontColor(TEXT).layoutWeight(1)
        ForEach(REVERB_CHOICES, (opt: ReverbChoice) => {
          Text(opt.label)
            .fontSize(12)
            .fontColor(this.audioFx.reverb === opt.id ? '#081018' : TEXT)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(12)
            .backgroundColor(this.audioFx.reverb === opt.id ? ACCENT : '#18FFFFFF')
            .onClick(() => this.onAudioFx({
              preset: this.audioFx.preset,
              customBands: this.audioFx.customBands.slice(),
              spatial: this.audioFx.spatial,
              reverb: opt.id,
              spatialMode: this.audioFx.spatialMode ?? 'system'
            }))
        }, (opt: ReverbChoice) => opt.id)
      }.width('100%')
      ForEach(AUDIO_FX_BAND_LABELS, (label: string, idx: number) => {
        Row({ space: 6 }) {
          Text(label).fontSize(12).fontColor(MUTED).width(44)
          SmoothSlider({
            value: effectiveAudioFxBands(this.audioFx)[idx] ?? 0,
            min: -12,
            max: 12,
            step: 1,
            selectedColor: ACCENT,
            trackColor: '#30FFFFFF',
            thumbColor: '#FFFFFF',
            label: `${label} 增益`,
            onLiveChange: (val: number) => {
              const nextBands = effectiveAudioFxBands(this.audioFx).slice();
              const clamped = Math.max(-12, Math.min(12, Math.round(val)));
              if (nextBands[idx] !== clamped) {
                nextBands[idx] = clamped;
                this.onAudioFx({ preset: 'custom', customBands: nextBands, spatial: this.audioFx.spatial, reverb: this.audioFx.reverb, spatialMode: this.audioFx.spatialMode ?? 'system' });
              }
            },
            onCommit: (val: number) => {
              const nextBands = effectiveAudioFxBands(this.audioFx).slice();
              nextBands[idx] = Math.max(-12, Math.min(12, Math.round(val)));
              this.onAudioFx({ preset: 'custom', customBands: nextBands, spatial: this.audioFx.spatial, reverb: this.audioFx.reverb, spatialMode: this.audioFx.spatialMode ?? 'system' });
            }
          }).layoutWeight(1)
          Text(`${(effectiveAudioFxBands(this.audioFx)[idx] ?? 0) > 0 ? '+' : ''}${effectiveAudioFxBands(this.audioFx)[idx] ?? 0}dB`)
            .fontSize(11).fontColor(TEXT).width(38).textAlign(TextAlign.End)
          this.sliderResetButton((effectiveAudioFxBands(this.audioFx)[idx] ?? 0) !== 0, `重置 ${label}`, () => {
            const nextBands = effectiveAudioFxBands(this.audioFx).slice();
            nextBands[idx] = 0;
            this.onAudioFx({ preset: 'custom', customBands: nextBands, spatial: this.audioFx.spatial, reverb: this.audioFx.reverb, spatialMode: this.audioFx.spatialMode ?? 'system' });
          })
        }.width('100%')
      }, (label: string) => label)
    }.width('100%').padding(18).backgroundColor($r('app.color.card_surface')).borderRadius(20)
  }

  private bgModeDesc(mode: string): string {
    if (mode === 'contain') return '保持原图比例完整展示不裁切，四周以同图柔焦自然补边';
    if (mode === 'stretch') return '忽略原图比例，按容器宽高直接拉伸铺满整个画面';
    if (mode === 'tile') return '保持原图比例等比缩放，无缝重复平铺为纹理壁纸';
    if (mode === 'depth') return '保持原图比例自动裁切居中，外围光学虚化并叠加景深暗角';
    return '默认模式：保持原图比例自动居中裁切铺满画面，绝不拉伸变形';
  }

  @Builder private wallpaperTuningSection(
    mode: string,
    blurVal: number,
    scaleVal: number,
    onMode: (v: string) => void,
    onBlur: (v: number) => void,
    onScale: (v: number) => void
  ) {
    this.select({
      title: '壁纸显示模式',
      detail: this.bgModeDesc(mode),
      labels: ['自动裁切', '完整适应', '拉伸铺满', '无缝平铺', '景深虚化'],
      values: ['cover', 'contain', 'stretch', 'tile', 'depth'],
      current: mode,
      action: onMode
    })

    Column({ space: 8 }) {
      Row({ space: 10 }) {
        this.copy({
          title: mode === 'depth' ? '景深虚化强度' : '背景模糊',
          detail: '柔化背景细节、提升前景歌词与文字可读性（景深模式下控制外围虚化与柔焦）'
        })
        Text(blurVal <= 0 ? '关闭' : `${Math.round(blurVal)} vp`).fontSize(13).fontWeight(FontWeight.Medium).fontColor(ACCENT)
        this.sliderResetButton(blurVal > 0, '重置背景模糊', () => onBlur(0))
      }.width('100%').alignItems(VerticalAlign.Center)
      SmoothSlider({
        value: Math.round(Math.max(0, Math.min(24, blurVal))),
        min: 0,
        max: 24,
        step: 1,
        selectedColor: ACCENT,
        thumbColor: '#FFFFFF',
        label: '背景模糊',
        onLiveChange: (v: number) => onBlur(Math.max(0, Math.min(24, Math.round(v)))),
        onCommit: (v: number) => onBlur(Math.max(0, Math.min(24, Math.round(v))))
      }).width('100%')
    }.width('100%').padding({ left: 18, right: 18, top: 8, bottom: 12 })

    Column({ space: 8 }) {
      Row({ space: 10 }) {
        this.copy({
          title: '画面缩放',
          detail: mode === 'tile' ? '调节平铺纹理的单块尺寸与重复密度' : '微调背景图画面放大比例（100%–160%）'
        })
        Text(`${Math.round(scaleVal * 100)}%`).fontSize(13).fontWeight(FontWeight.Medium).fontColor(ACCENT)
        this.sliderResetButton(Math.abs(scaleVal - 1.0) > 0.005, '重置画面缩放', () => onScale(1.0))
      }.width('100%').alignItems(VerticalAlign.Center)
      SmoothSlider({
        value: Math.round(Math.max(100, Math.min(160, scaleVal * 100))),
        min: 100,
        max: 160,
        step: 2,
        selectedColor: ACCENT,
        thumbColor: '#FFFFFF',
        label: '画面缩放',
        onLiveChange: (v: number) => onScale(Math.max(1.0, Math.min(1.6, v / 100))),
        onCommit: (v: number) => onScale(Math.max(1.0, Math.min(1.6, v / 100)))
      }).width('100%')
    }.width('100%').padding({ left: 18, right: 18, top: 8, bottom: 12 })
  }

  /** 二级页：外观与背景 */
  @Builder private appearancePanel() {
    this.title('主题与动效')
    Column({ space: 1 }) {
      this.select({ title: '外观', detail: '深浅色全局适配，自定义背景蒙层同步自动优化可读性', labels: ['深色', '浅色', '跟随系统'], values: ['dark', 'light', 'system'], current: this.appearance, action: this.onAppearance })
      if (this.showBoostImmersive) {
        Row({ space: 12 }) {
          Column({ space: 5 }) {
            Row({ space: 6 }) {
              Text('强化沉浸光感').fontSize(16).fontColor(TEXT)
              this.infoDotButton('强化沉浸光感说明', () => this.showBoostImmersiveTip())
            }
            Text(`当前设备默认材质为${this.materialLevelLabel || '非最高档'}，开启后控件强制启用满血沉浸光感`)
              .fontSize(12).fontColor(MUTED).maxLines(3).width('100%')
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          MaterialToggle({ value: this.boostImmersive, label: '强化沉浸光感', onChange: this.onBoostImmersive })
        }.width('100%').padding(18)
      }
      Row({ space: 8 }) {
        Column({ space: 4 }) {
          Text('MineRadio 动效').fontSize(16).fontColor(TEXT)
          Text(this.styleName === SMART_STAGE_MODE_ID && this.resolvedStyleLabel
            ? `随声绘色已开启 · 当前匹配：${this.resolvedStyleLabel}`
            : '选择播放页动效；选「随声绘色」由 AI 按每首歌内容与封面自动匹配')
            .fontSize(12).fontColor(MUTED).maxLines(3)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Stack({ alignContent: Alignment.Center }) {
          if (this.boostImmersiveStorage) {
            HdsExquisiteCapsule({ pillWidth: 148, pillHeight: 40 })
          }
          Button(this.styleLabelOf(this.styleName))
            .attributeModifier(musicButtonPress)
            .width(148).height(40).fontSize(13).fontColor(TEXT)
            .backgroundColor(Color.Transparent)
            .systemMaterial(this.boostImmersiveStorage ? uiMaterial.Material.empty : musicMaterial())
            .accessibilityText('MineRadio 动效')
            .onClick(() => { this.styleMenuOpen = !this.styleMenuOpen; })
        }
        .width(148).height(40).clip(false)
        .bindMenu(this.styleMenuOpen, this.styleMenuPanel, {
          onDisappear: () => { this.styleMenuOpen = false; },
          systemMaterial: musicMenuMaterial()
        })
      }.width('100%').padding({ left: 18, right: 12, top: 12, bottom: 12 })
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)

    this.title('播放页背景')
    Column({ space: 1 }) {
      Row({ space: 10 }) {
        this.copy({ title: '播放页自定义背景图', detail: this.stageBgCustom ? '已启用自定义背景图（所有播放页模式生效）' : '默认跟随当前歌曲专辑封面' })
        Row({ space: 8 }) {
          Button('选择图片').attributeModifier(musicButtonPress).height(32).fontSize(12).fontColor(ON_ACCENT).backgroundColor(ACCENT).borderRadius(16)
            .padding({ left: 12, right: 12 }).stateEffect(false).onClick(() => this.onPickStageBgImage())
          if (this.stageBgCustom) {
            Button('恢复默认').attributeModifier(musicButtonPress).height(32).fontSize(12).fontColor(TEXT).backgroundColor('#1E808898').borderRadius(16)
              .padding({ left: 12, right: 12 }).stateEffect(false).onClick(() => this.onClearStageBgImage())
          }
        }
      }.width('100%').padding({ left: 18, right: 14, top: 14, bottom: 14 })
      if (this.stageBgCustom) {
        this.wallpaperTuningSection(
          this.stageBgMode,
          this.stageBgBlur,
          this.stageBgScale,
          (v: string) => this.onStageBgMode(v),
          (v: number) => this.onStageBgBlur(v),
          (v: number) => this.onStageBgScale(v)
        )
      }
      Column({ space: 8 }) {
        Row({ space: 10 }) {
          this.copy({ title: '播放页背景透明度', detail: '实时调节封面或自定义背景图的透明程度' })
          Text(`${Math.round(this.stageBgOpacity * 100)}%`).fontSize(13).fontWeight(FontWeight.Medium).fontColor(ACCENT)
          this.sliderResetButton(Math.abs(this.stageBgOpacity - 0.78) > 0.005, '重置播放页背景透明度', () => this.onStageBgOpacity(0.78))
        }.width('100%')
        SmoothSlider({
          value: Math.round(this.stageBgOpacity * 100),
          min: 0,
          max: 100,
          step: 1,
          selectedColor: ACCENT,
          thumbColor: '#FFFFFF',
          label: '播放页背景透明度',
          onLiveChange: (value: number) => this.onStageBgOpacity(Math.max(0, Math.min(1, value / 100))),
          onCommit: (value: number) => this.onStageBgOpacity(Math.max(0, Math.min(1, value / 100)))
        }).width('100%')
      }.width('100%').padding({ left: 18, right: 18, top: 10, bottom: 14 })
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)

    this.title('非播放页背景')
    Column({ space: 1 }) {
      Row({ space: 10 }) {
        this.copy({ title: '页面自定义背景图', detail: this.pageBgCustom ? '已启用自定义背景，自动适配深浅色可读蒙层' : '默认使用纯净深浅主题底色' })
        Row({ space: 8 }) {
          Button('选择图片').attributeModifier(musicButtonPress).height(32).fontSize(12).fontColor(ON_ACCENT).backgroundColor(ACCENT).borderRadius(16)
            .padding({ left: 12, right: 12 }).stateEffect(false).onClick(() => this.onPickPageBgImage())
          if (this.pageBgCustom) {
            Button('恢复默认').attributeModifier(musicButtonPress).height(32).fontSize(12).fontColor(TEXT).backgroundColor('#1E808898').borderRadius(16)
              .padding({ left: 12, right: 12 }).stateEffect(false).onClick(() => this.onClearPageBgImage())
          }
        }
      }.width('100%').padding({ left: 18, right: 14, top: 14, bottom: 14 })
      if (this.pageBgCustom) {
        this.wallpaperTuningSection(
          this.pageBgMode,
          this.pageBgBlur,
          this.pageBgScale,
          (v: string) => this.onPageBgMode(v),
          (v: number) => this.onPageBgBlur(v),
          (v: number) => this.onPageBgScale(v)
        )
        Column({ space: 8 }) {
          Row({ space: 10 }) {
            this.copy({ title: '背景显示强度', detail: '调节非播放页背景图清晰度，深浅模式下自动叠加文字保护蒙层' })
            Text(`${Math.round(this.pageBgOpacity * 100)}%`).fontSize(13).fontWeight(FontWeight.Medium).fontColor(ACCENT)
            this.sliderResetButton(Math.abs(this.pageBgOpacity - 0.35) > 0.005, '重置背景显示强度', () => this.onPageBgOpacity(0.35))
          }.width('100%')
          SmoothSlider({
            value: Math.round(this.pageBgOpacity * 100),
            min: 10,
            max: 85,
            step: 1,
            selectedColor: ACCENT,
            thumbColor: '#FFFFFF',
            label: '背景显示强度',
            onLiveChange: (value: number) => this.onPageBgOpacity(Math.max(0.1, Math.min(0.85, value / 100))),
            onCommit: (value: number) => this.onPageBgOpacity(Math.max(0.1, Math.min(0.85, value / 100)))
          }).width('100%')
        }.width('100%').padding({ left: 18, right: 18, top: 10, bottom: 14 })
      }
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)

    this.title('灵动岛')
    Column({ space: 1 }) {
      this.toggle({ title: '跨设备接续灵动岛', detail: '同局域网在线的 LxMine 设备处于播放或暂停状态时，在顶部前摄/中央弹出灵动岛，支持一键接续播放或关闭（与鸿蒙系统接续共存）', value: this.lanHandoffEnabled, action: this.onLanHandoffEnabled })
      if (this.lanHandoffEnabled) {
        Row({ space: 10 }) {
          this.copy({ title: '缩小态实时校准与复原', detail: '开启预览或拖动下方滑块即可实时微调缩小态尺寸与位置' })
          Row({ space: 8 }) {
            Button(this.islandPreviewActive ? '结束预览' : '预览')
              .attributeModifier(musicButtonPress)
              .height(32)
              .padding({ left: 12, right: 12 })
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.islandPreviewActive ? ON_ACCENT : ACCENT)
              .backgroundColor(this.islandPreviewActive ? ACCENT : '#2064D2FF')
              .borderRadius(16)
              .stateEffect(false)
              .onClick(() => this.onIslandPreview(!this.islandPreviewActive))
            Button('恢复默认')
              .attributeModifier(musicButtonPress)
              .height(32)
              .padding({ left: 12, right: 12 })
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.islandPrefsModified() ? TEXT : MUTED)
              .backgroundColor('#1E808898')
              .borderRadius(16)
              .enabled(this.islandPrefsModified())
              .opacity(this.islandPrefsModified() ? 1 : 0.48)
              .stateEffect(false)
              .onClick(() => this.onIslandReset())
          }
        }.width('100%').padding({ left: 18, right: 14, top: 14, bottom: 14 }).alignItems(VerticalAlign.Center)

        Column({ space: 10 }) {
          // 注意：此处在 Column 内严禁调用带 layoutWeight(1) 的 this.copy()，否则会纵向撑出大段空白。
          Column({ space: 5 }) {
            Text('停靠位置（左 / 中 / 右）').fontSize(16).fontColor(TEXT).maxLines(2).width('100%')
            Text('自动模式按硬件前摄位置识别；左/右侧模式下摄像头一端不放内容').fontSize(12).fontColor(MUTED).maxLines(3).width('100%')
          }.width('100%').alignItems(HorizontalAlign.Start)
          Row({ space: 8 }) {
            ForEach([
              ['auto', '自动'],
              ['left', '左侧'],
              ['center', '居中'],
              ['right', '右侧']
            ], (pair: string[]) => {
              Button(pair[1])
                .attributeModifier(musicButtonPress)
                .layoutWeight(1)
                .height(34)
                .fontSize(13)
                .fontWeight(this.islandAlign === pair[0] ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.islandAlign === pair[0] ? ON_ACCENT : TEXT)
                .backgroundColor(this.islandAlign === pair[0] ? ACCENT : '#1A888888')
                .borderRadius(17)
                .stateEffect(false)
                .onClick(() => this.onIslandAlign(pair[0]))
            }, (pair: string[]) => pair[0])
          }.width('100%')
        }.width('100%').padding({ left: 18, right: 18, top: 10, bottom: 14 }).alignItems(HorizontalAlign.Start)

        Column({ space: 8 }) {
          Row({ space: 10 }) {
            this.copy({ title: '长度（横向）', detail: '微调缩小态胶囊的横向长度' })
            Text(this.formatSignedVp(this.islandWidthDelta)).fontSize(13).fontWeight(FontWeight.Medium).fontColor(ACCENT)
            this.sliderResetButton(this.islandWidthDelta !== 0, '重置灵动岛长度', () => this.onIslandWidthDelta(0))
          }.width('100%').alignItems(VerticalAlign.Center)
          SmoothSlider({
            value: this.islandWidthDelta,
            min: -40,
            max: 120,
            step: 1,
            selectedColor: ACCENT,
            thumbColor: '#FFFFFF',
            label: '灵动岛缩小态长度',
            onLiveChange: (v: number) => this.onIslandWidthDelta(v),
            onCommit: (v: number) => this.onIslandWidthDelta(v)
          }).width('100%')
        }.width('100%').padding({ left: 18, right: 18, top: 10, bottom: 12 })

        Column({ space: 8 }) {
          Row({ space: 10 }) {
            this.copy({ title: '宽度（纵向粗细）', detail: '微调缩小态胶囊的纵向高度，封面与音波条尺寸按比例同步缩放' })
            Text(this.formatSignedVp(this.islandHeightDelta)).fontSize(13).fontWeight(FontWeight.Medium).fontColor(ACCENT)
            this.sliderResetButton(this.islandHeightDelta !== 0, '重置灵动岛宽度', () => this.onIslandHeightDelta(0))
          }.width('100%').alignItems(VerticalAlign.Center)
          SmoothSlider({
            value: this.islandHeightDelta,
            min: -8,
            max: 24,
            step: 1,
            selectedColor: ACCENT,
            thumbColor: '#FFFFFF',
            label: '灵动岛缩小态宽度',
            onLiveChange: (v: number) => this.onIslandHeightDelta(v),
            onCommit: (v: number) => this.onIslandHeightDelta(v)
          }).width('100%')
        }.width('100%').padding({ left: 18, right: 18, top: 10, bottom: 12 })

        Column({ space: 8 }) {
          Row({ space: 10 }) {
            this.copy({ title: '水平位置偏移', detail: '向左或向右微调以精确对准前摄挖孔' })
            Text(this.formatSignedVp(this.islandOffsetX, '右 +', '左 -')).fontSize(13).fontWeight(FontWeight.Medium).fontColor(ACCENT)
            this.sliderResetButton(this.islandOffsetX !== 0, '重置水平位置偏移', () => this.onIslandOffsetX(0))
          }.width('100%').alignItems(VerticalAlign.Center)
          SmoothSlider({
            value: this.islandOffsetX,
            min: -80,
            max: 80,
            step: 1,
            selectedColor: ACCENT,
            thumbColor: '#FFFFFF',
            label: '灵动岛水平位置偏移',
            onLiveChange: (v: number) => this.onIslandOffsetX(v),
            onCommit: (v: number) => this.onIslandOffsetX(v)
          }).width('100%')
        }.width('100%').padding({ left: 18, right: 18, top: 10, bottom: 12 })

        Column({ space: 8 }) {
          Row({ space: 10 }) {
            this.copy({ title: '垂直位置偏移', detail: '向上或向下微调以精确覆盖物理镜头上下边缘' })
            Text(this.formatSignedVp(this.islandOffsetY, '下 +', '上 -')).fontSize(13).fontWeight(FontWeight.Medium).fontColor(ACCENT)
            this.sliderResetButton(this.islandOffsetY !== 0, '重置垂直位置偏移', () => this.onIslandOffsetY(0))
          }.width('100%').alignItems(VerticalAlign.Center)
          SmoothSlider({
            value: this.islandOffsetY,
            min: -16,
            max: 40,
            step: 1,
            selectedColor: ACCENT,
            thumbColor: '#FFFFFF',
            label: '灵动岛垂直位置偏移',
            onLiveChange: (v: number) => this.onIslandOffsetY(v),
            onCommit: (v: number) => this.onIslandOffsetY(v)
          }).width('100%')
        }.width('100%').padding({ left: 18, right: 18, top: 10, bottom: 14 })
      }
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)
  }

  /** 二级页：歌词设置 */
  @Builder private lyricPanel() {
    Column({ space: Math.round(10 * (this.lyrics.lineSpacing ?? 1.2)) }) {
      if (this.isHarmonyPc) {
        Text('播放详情页歌词预览').fontSize(11).fontColor(MUTED).width('100%').textAlign(TextAlign.Start)
      }
      Text(this.previewText)
        .fontSize(Math.round(22 * (this.lyrics.scale ?? 1)))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.previewPrimary)
        .maxLines(2)
        .textAlign(TextAlign.Center)
      Text('Music meets you right here')
        .fontSize(Math.round(15 * (this.lyrics.scale ?? 1)))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.previewSecondary)
        .opacity(0.82)
        .maxLines(1)
      Row().width('70%').height(4).borderRadius(2).linearGradient({ angle: 90, colors: [[this.previewPrimary, 0], [this.previewSecondary, 1]] })
      if (this.isHarmonyPc) {
        Divider().color('#1EFFFFFF').margin({ top: 6, bottom: 2 })
        Text('桌面歌词预览（独立配色与字号）').fontSize(11).fontColor(MUTED).width('100%').textAlign(TextAlign.Start)
        Text(this.previewText)
          .fontSize(Math.round(24 * Math.max(0.72, Math.min(1.35, this.desktopLyricSize || 1))))
          .fontWeight(FontWeight.Bold)
          .fontColor(this.desktopPreviewPrimary)
          .maxLines(2)
          .textAlign(TextAlign.Center)
          .textShadow({ radius: 12, color: '#C0000000', offsetX: 0, offsetY: 1 })
        if (this.desktopLyricShowTranslation) {
          Text('Music meets you right here')
            .fontSize(Math.round(13 * Math.max(0.72, Math.min(1.35, this.desktopLyricSize || 1))))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.desktopPreviewSecondary)
            .opacity(0.86)
            .maxLines(1)
            .textAlign(TextAlign.Center)
        }
        if (this.desktopLyricShowRomaji) {
          Text('yinyue zai zheli yu ni xiangyu')
            .fontSize(Math.round(12 * Math.max(0.72, Math.min(1.35, this.desktopLyricSize || 1))))
            .fontColor('#CCFFFFFF')
            .opacity(0.78)
            .maxLines(1)
            .textAlign(TextAlign.Center)
        }
        Row().width('52%').height(3).borderRadius(2).linearGradient({ angle: 90, colors: [[this.desktopPreviewPrimary, 0], [this.desktopPreviewSecondary, 1]] })
      }
    }.width('100%').padding(24).backgroundColor('#151619').borderRadius(20)

    this.title('排版与显示')
    Column({ space: 1 }) {
      Column({ space: 8 }) {
        Row({ space: 8 }) {
          this.copy({ title: '歌词字体大小', detail: '调节播放详情页歌词字号（55%–150%）' })
          Text(`${Math.round((this.lyrics.scale ?? 1) * 100)}%`).fontSize(13).fontWeight(FontWeight.Medium).fontColor(ACCENT)
          this.sliderResetButton(Math.abs((this.lyrics.scale ?? 1) - 1) > 0.01, '重置歌词字体大小', () => this.onScale(1))
        }.width('100%')
        SmoothSlider({
          value: Math.round((this.lyrics.scale ?? 1) * 100),
          min: 55,
          max: 150,
          step: 1,
          selectedColor: ACCENT,
          trackColor: '#38FFFFFF',
          thumbColor: TEXT,
          label: '歌词字体大小',
          onLiveChange: (value: number) => this.onScale(Math.max(0.55, Math.min(1.5, value / 100))),
          onCommit: (value: number) => this.onScale(Math.max(0.55, Math.min(1.5, value / 100)))
        }).width('100%')
      }.width('100%').padding(18)

      Column({ space: 8 }) {
        Row({ space: 8 }) {
          this.copy({ title: '歌词行间距', detail: '调节歌词行距，英文与大字号下加大行距更舒展（85%–180%）' })
          Text(`${Math.round((this.lyrics.lineSpacing ?? 1.2) * 100)}%`).fontSize(13).fontWeight(FontWeight.Medium).fontColor(ACCENT)
          this.sliderResetButton(Math.abs((this.lyrics.lineSpacing ?? 1.2) - 1.2) > 0.01, '重置歌词行间距', () => this.onLineSpacing(1.2))
        }.width('100%')
        SmoothSlider({
          value: Math.round((this.lyrics.lineSpacing ?? 1.2) * 100),
          min: 85,
          max: 180,
          step: 1,
          selectedColor: ACCENT,
          trackColor: '#38FFFFFF',
          thumbColor: TEXT,
          label: '歌词行间距',
          onLiveChange: (value: number) => this.onLineSpacing(Math.max(0.85, Math.min(1.8, value / 100))),
          onCommit: (value: number) => this.onLineSpacing(Math.max(0.85, Math.min(1.8, value / 100)))
        }).width('100%')
      }.width('100%').padding(18)

      Column({ space: 10 }) {
        Row({ space: 8 }) {
          this.copy({ title: '同时显示行数', detail: '默认铺满屏幕，也可固定为单行或 3 / 5 / 7 / 9 行聚焦显示' })
        }.width('100%')
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
          ForEach(LINE_LIMIT_OPTIONS, (opt: LineLimitOption) => {
            Text(opt.label)
              .fontSize(12)
              .fontWeight((this.lyrics.maxLines ?? 0) === opt.count ? FontWeight.Medium : FontWeight.Normal)
              .fontColor((this.lyrics.maxLines ?? 0) === opt.count ? '#081018' : TEXT)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 6 })
              .borderRadius(15)
              .backgroundColor((this.lyrics.maxLines ?? 0) === opt.count ? ACCENT : '#16FFFFFF')
              .onClick(() => this.onMaxLines(opt.count))
          }, (opt: LineLimitOption) => `${opt.count}`)
        }.width('100%')
      }.width('100%').padding(18)

      this.toggle({ title: '显示翻译', detail: '自动跨平台补齐外语歌曲中文翻译歌词', value: this.lyrics.showTranslation, action: this.onTranslation })
      this.toggle({ title: '显示音译 / 罗马音', detail: '日韩及粤语等歌曲存在官方音译 / 罗马音时同步显示', value: this.lyrics.showRomaji, action: this.onRomaji })
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)

    this.title('颜色与时间')
    Column({ space: 1 }) {
      this.select({ title: '颜色来源', detail: '封面取色或自定义；纯色／渐变', labels: ['封面取色 · 纯色', '封面取色 · 渐变', '自定义 · 纯色', '自定义 · 渐变'], values: ['cover-solid', 'cover-gradient', 'custom-solid', 'custom-gradient'], current: this.lyrics.colorMode, action: this.onColorMode })
      if (this.lyrics.colorMode.startsWith('custom')) {
        Row({ space: 12 }) {
          this.copy({ title: '主色', detail: '点击打开可视化色盘自由选色' })
          Row({ space: 8 }) {
            Row().width(26).height(26).borderRadius(13).backgroundColor(this.lyrics.primary)
              .border({ width: 1.5, color: '#60FFFFFF' })
            Text((this.lyrics.primary || '#7DD3FC').toUpperCase()).fontSize(13).fontColor(TEXT)
            Text('调色 ›').fontSize(13).fontColor(ACCENT)
          }
          .padding({ left: 10, right: 12, top: 6, bottom: 6 })
          .borderRadius(16)
          .backgroundColor('#16FFFFFF')
          .onClick(() => this.onPickPrimaryColor())
        }.padding(18).width('100%')
        if (this.lyrics.colorMode.endsWith('gradient')) {
          Row({ space: 12 }) {
            this.copy({ title: '辅色', detail: '点击打开可视化色盘自由选色' })
            Row({ space: 8 }) {
              Row().width(26).height(26).borderRadius(13).backgroundColor(this.lyrics.secondary)
                .border({ width: 1.5, color: '#60FFFFFF' })
              Text((this.lyrics.secondary || '#A5B4FC').toUpperCase()).fontSize(13).fontColor(TEXT)
              Text('调色 ›').fontSize(13).fontColor(ACCENT)
            }
            .padding({ left: 10, right: 12, top: 6, bottom: 6 })
            .borderRadius(16)
            .backgroundColor('#16FFFFFF')
            .onClick(() => this.onPickSecondaryColor())
          }.padding(18).width('100%')
        }
      }
      Column({ space: 12 }) {
        Row({ space: 8 }) {
          this.copy({ title: '时间偏移', detail: '正值提前显示，负值延后显示' })
          TextInput({ text: this.offsetDraft, placeholder: '0' }).width(74).height(40).fontColor(TEXT).backgroundColor(Color.Transparent).onChange((value: string) => { this.offsetDraft = value; if (value.trim() && Number.isFinite(Number(value))) this.onOffset(Math.max(-10000, Math.min(10000, Math.round(Number(value))))); })
          Text('ms').fontSize(12).fontColor(MUTED)
          this.sliderResetButton(this.lyricOffset !== 0, '重置歌词时间偏移', () => { this.offsetDraft = '0'; this.onOffset(0); })
        }.width('100%')
        SmoothSlider({
          value: this.lyricOffset,
          min: -10000,
          max: 10000,
          step: 50,
          selectedColor: ACCENT,
          trackColor: '#38FFFFFF',
          thumbColor: TEXT,
          label: '歌词时间偏移',
          onLiveChange: (value: number) => { this.offsetDraft = `${Math.round(value)}`; this.onOffset(Math.round(value)); },
          onCommit: (value: number) => { this.offsetDraft = `${Math.round(value)}`; this.onOffset(Math.round(value)); }
        }).width('100%')
      }.width('100%').padding(18)
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)

    if (this.isHarmonyPc) {
      Column() {
        this.title('桌面歌词（鸿蒙 PC）')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .onAreaChange((_oldArea: Area, area: Area) => {
        const y = Number(area.position.y);
        if (Number.isFinite(y) && y > 0) this.desktopLyricsAnchorY = y;
      })
      Column({ space: 1 }) {
        this.toggle({ title: '桌面歌词', detail: '在桌面悬浮置顶显示实时歌词与翻译，支持拖动移动与边缘缩放', value: this.desktopLyrics, action: this.onDesktopLyrics })
        this.toggle({ title: '锁定桌面歌词（鼠标穿透）', detail: '开启后桌面歌词不拦截点击，可在设置页或快捷键随时解锁', value: this.desktopLyricsLocked, action: this.onDesktopLyricsLocked })
        this.toggle({ title: '桌面歌词显示翻译', detail: '存在翻译歌词时单独占用一行显示', value: this.desktopLyricShowTranslation, action: this.onDesktopLyricShowTranslation })
        this.toggle({ title: '桌面歌词显示音译 / 罗马音', detail: '存在音译 / 罗马音时单独占用一行显示', value: this.desktopLyricShowRomaji, action: this.onDesktopLyricShowRomaji })
        Column({ space: 8 }) {
          Row({ space: 10 }) {
            this.copy({ title: '桌面歌词字号', detail: '独立缩放悬浮桌面歌词文字大小（默认 100%）' })
            Text(`${Math.round(this.desktopLyricSize * 100)}%`).fontSize(13).fontWeight(FontWeight.Medium).fontColor(ACCENT)
            this.sliderResetButton(Math.abs(this.desktopLyricSize - 1.0) > 0.005, '重置桌面歌词字号', () => this.onDesktopLyricSize(1.0))
          }.width('100%')
          SmoothSlider({
            value: Math.round(this.desktopLyricSize * 100),
            min: 72,
            max: 155,
            step: 1,
            selectedColor: ACCENT,
            trackColor: '#38FFFFFF',
            thumbColor: TEXT,
            label: '桌面歌词字号',
            onLiveChange: (value: number) => this.onDesktopLyricSize(Math.max(0.72, Math.min(1.55, value / 100))),
            onCommit: (value: number) => this.onDesktopLyricSize(Math.max(0.72, Math.min(1.55, value / 100)))
          }).width('100%')
        }.width('100%').padding({ left: 18, right: 18, top: 10, bottom: 14 })
        this.select({
          title: '桌面歌词显示行数',
          detail: '设置悬浮桌面歌词同时展示的上下文行数',
          labels: ['1 行（单行聚焦）', '2 行', '3 行（推荐）', '5 行（多行沉浸）'],
          values: ['1', '2', '3', '5'],
          current: String(this.desktopLyricLines || 3),
          action: (v: string) => this.onDesktopLyricLines(Number(v) || 3)
        })
        this.select({
          title: '桌面歌词颜色来源',
          detail: '可独立于播放详情页设置桌面歌词颜色',
          labels: ['封面取色 · 纯色', '封面取色 · 渐变', '自定义 · 纯色', '自定义 · 渐变'],
          values: ['cover-solid', 'cover-gradient', 'custom-solid', 'custom-gradient'],
          current: this.desktopLyricColorMode,
          action: this.onDesktopLyricColorMode
        })
        if (this.desktopLyricColorMode.startsWith('custom')) {
          Row({ space: 12 }) {
            this.copy({ title: '桌面歌词主色', detail: '点击打开可视化色盘自由选色' })
            Row({ space: 8 }) {
              Row().width(26).height(26).borderRadius(13).backgroundColor(this.desktopLyricColor)
                .border({ width: 1.5, color: '#60FFFFFF' })
              Text((this.desktopLyricColor || '#7DD3FC').toUpperCase()).fontSize(13).fontColor(TEXT)
              Text('调色 ›').fontSize(13).fontColor(ACCENT)
            }
            .padding({ left: 10, right: 12, top: 6, bottom: 6 })
            .borderRadius(16)
            .backgroundColor('#16FFFFFF')
            .onClick(() => this.onPickDesktopPrimaryColor())
          }.padding(18).width('100%')
          if (this.desktopLyricColorMode.endsWith('gradient')) {
            Row({ space: 12 }) {
              this.copy({ title: '桌面歌词辅色', detail: '点击打开可视化色盘自由选色' })
              Row({ space: 8 }) {
                Row().width(26).height(26).borderRadius(13).backgroundColor(this.desktopLyricColor2)
                  .border({ width: 1.5, color: '#60FFFFFF' })
                Text((this.desktopLyricColor2 || '#A5B4FC').toUpperCase()).fontSize(13).fontColor(TEXT)
                Text('调色 ›').fontSize(13).fontColor(ACCENT)
              }
              .padding({ left: 10, right: 12, top: 6, bottom: 6 })
              .borderRadius(16)
              .backgroundColor('#16FFFFFF')
              .onClick(() => this.onPickDesktopSecondaryColor())
            }.padding(18).width('100%')
          }
        }
      }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)
    } else if (this.mobileDesktopLyricsSupported) {
      Column() {
        this.title('桌面歌词')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .onAreaChange((_oldArea: Area, area: Area) => {
        const y = Number(area.position.y);
        if (Number.isFinite(y) && y > 0) this.desktopLyricsAnchorY = y;
      })
      Column({ space: 1 }) {
        this.toggle({
          title: '桌面歌词',
          detail: '由鸿蒙系统桌面歌词托管显示，样式、颜色与拖动范围由系统统一控制',
          value: this.mobileDesktopLyrics,
          action: this.onMobileDesktopLyrics
        })
        if (this.mobileDesktopLyrics) {
          this.toggle({
            title: '锁定桌面歌词',
            detail: '锁定桌面歌词位置，防止误触拖动',
            value: this.mobileDesktopLyricsLocked,
            action: this.onMobileDesktopLyricsLocked
          })
        }
        this.toggle({
          title: '桌面歌词显示翻译',
          detail: '存在翻译歌词时单独占用一行同步到系统桌面歌词',
          value: this.desktopLyricShowTranslation,
          action: this.onDesktopLyricShowTranslation
        })
        this.toggle({
          title: '桌面歌词显示音译 / 罗马音',
          detail: '存在音译 / 罗马音时单独占用一行同步到系统桌面歌词',
          value: this.desktopLyricShowRomaji,
          action: this.onDesktopLyricShowRomaji
        })
      }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)
    }

    this.title('车载与蓝牙歌词')
    Column({ space: 1 }) {
      this.toggle({
        title: '蓝牙车载歌词',
        detail: '连接蓝牙车载音响时通过 AVRCP 协议同步推送实时歌词（是否显示及刷新频率取决于车型车机支持）',
        value: this.bluetoothCarLyricsEnabled,
        action: this.onBluetoothCarLyrics
      })
      if (this.bluetoothCarLyricsEnabled) {
        this.select({
          title: '车机显示方式',
          detail: '默认将歌词写入曲目名（兼容绝大多数车机），也可按车型切换',
          labels: ['歌词替换歌名（推荐）', '歌词替换歌手', '歌词 + 歌名拼接'],
          values: ['title', 'artist', 'combined'],
          current: this.bluetoothCarLyricsMode,
          action: this.onBluetoothCarLyricsMode
        })
        Row() {
          Text(this.bluetoothAudioConnected ? '已检测到蓝牙音频设备，播放歌曲时自动向车机同步歌词' : '未检测到蓝牙音频设备（连接车载蓝牙后将自动生效）')
            .fontSize(12)
            .fontColor(this.bluetoothAudioConnected ? ACCENT : MUTED)
            .width('100%')
        }.width('100%').padding({ left: 18, right: 18, top: 8, bottom: 14 })
      }
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)
  }

  private isHomeSectionVisible(id: string): boolean {
    try {
      const parsed = JSON.parse(this.hiddenHomeSectionsJson || '[]') as Object;
      if (Array.isArray(parsed)) return !parsed.includes(id);
    } catch (_) {}
    return true;
  }

  /** 二级页：通用与交互 */
  @Builder private generalPanel() {
    this.title('行为与交互')
    Column({ space: 1 }) {
      this.toggle({ title: '双击刷新同步重算推荐', detail: '双击首页左上角标题刷新时，同时重洗猜你喜欢与每日三十首推荐算法', value: this.refreshAlgoDoubleTap, action: this.onRefreshAlgoDoubleTap })
      if (this.gripSupported) {
        this.toggle({ title: '智感握姿', detail: '合并播控时，导航圆钮随握持换边', value: this.gripEnabled, action: this.onGrip })
      }
      this.link({
        title: '清空「不感兴趣」屏蔽列表',
        detail: this.dislikedCount > 0 ? `已屏蔽 ${this.dislikedCount} 首歌曲，点击恢复推荐` : '暂无屏蔽歌曲',
        label: this.dislikedCount > 0 ? '清空' : '无',
        action: () => { if (this.dislikedCount > 0) this.onClearDisliked(); }
      })
      this.link({
        title: '屏蔽歌手管理',
        detail: this.blockedArtistsCount > 0 ? `已屏蔽 ${this.blockedArtistsCount} 位歌手，点击管理或恢复` : '暂无屏蔽歌手',
        label: this.blockedArtistsCount > 0 ? '管理' : '无',
        action: () => { if (this.blockedArtistsCount > 0) this.onManageBlockedArtists(); }
      })
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)

    this.title('首页板块显示')
    Column({ space: 1 }) {
      ForEach(HOME_CHIP_ITEMS, (chip: HomeChipItem) => {
        this.toggle({
          title: chip.label,
          detail: this.isHomeSectionVisible(chip.anchor) ? '在首页与快捷置顶栏显示此板块' : '已隐藏，开启后恢复显示',
          value: this.isHomeSectionVisible(chip.anchor),
          action: (val: boolean) => this.onToggleHomeSection(chip.anchor, val)
        })
      }, (chip: HomeChipItem) => `${chip.anchor}:${this.hiddenHomeSectionsJson}`)
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)

    if (this.isHarmonyPc) {
      this.title('桌面体验（鸿蒙 PC）')
      Column({ space: 1 }) {
        this.toggle({ title: '桌面歌词', detail: '在桌面悬浮置顶显示实时歌词与翻译，拖动可调整位置与大小', value: this.desktopLyrics, action: this.onDesktopLyrics })
        this.toggle({ title: '锁定桌面歌词（鼠标穿透）', detail: '开启后桌面歌词不拦截点击，可在设置页或快捷键随时解锁', value: this.desktopLyricsLocked, action: this.onDesktopLyricsLocked })
        Row({ space: 12 }) {
          Column({ space: 4 }) {
            Row({ space: 8 }) {
              Text('壁纸模式').fontSize(15).fontWeight(FontWeight.Medium).fontColor(TEXT)
              Text('Beta')
                .fontSize(10).fontWeight(FontWeight.Bold).fontColor(ACCENT)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(8).backgroundColor('#2464D2FF')
            }
            Text('独立全屏透明舞台展示 MineRadio 3D / Folia 动效与歌词，主窗口可继续自由操作，按 Esc 可随时退出')
              .fontSize(12).fontColor(MUTED).width('100%')
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          MaterialToggle({
            value: this.wallpaperMode,
            label: '壁纸模式',
            onChange: (value: boolean) => this.onWallpaperMode(value)
          })
        }.width('100%').padding({ left: 18, right: 18, top: 14, bottom: 14 })
        Column({ space: 8 }) {
          Row({ space: 10 }) {
            this.copy({ title: '壁纸背景不透明度', detail: '0% 为完全透明（直接透出桌面，仅浮现动效与歌词），调高则增加封面雾化底色' })
            Text(`${Math.round(this.wallpaperBgOpacity * 100)}%`).fontSize(13).fontWeight(FontWeight.Medium).fontColor(ACCENT)
            this.sliderResetButton(Math.abs(this.wallpaperBgOpacity - 0.42) > 0.005, '重置壁纸背景不透明度', () => this.onWallpaperBgOpacity(0.42))
          }.width('100%')
          SmoothSlider({
            value: Math.round(this.wallpaperBgOpacity * 100),
            min: 0,
            max: 100,
            step: 1,
            selectedColor: ACCENT,
            trackColor: '#38FFFFFF',
            thumbColor: TEXT,
            label: '壁纸背景不透明度',
            onLiveChange: (value: number) => this.onWallpaperBgOpacity(Math.max(0, Math.min(1, value / 100))),
            onCommit: (value: number) => this.onWallpaperBgOpacity(Math.max(0, Math.min(1, value / 100)))
          }).width('100%')
        }.width('100%').padding({ left: 18, right: 18, top: 10, bottom: 14 })
        Column({ space: 8 }) {
          Row({ space: 10 }) {
            this.copy({ title: '壁纸前景不透明度', detail: '调整桌面壁纸层中 3D 动效与歌词的整体可见度' })
            Text(`${Math.round(this.wallpaperOverallOpacity * 100)}%`).fontSize(13).fontWeight(FontWeight.Medium).fontColor(ACCENT)
            this.sliderResetButton(Math.abs(this.wallpaperOverallOpacity - 0.95) > 0.005, '重置壁纸前景不透明度', () => this.onWallpaperOverallOpacity(0.95))
          }.width('100%')
          SmoothSlider({
            value: Math.round(this.wallpaperOverallOpacity * 100),
            min: 25,
            max: 100,
            step: 1,
            selectedColor: ACCENT,
            trackColor: '#38FFFFFF',
            thumbColor: TEXT,
            label: '壁纸前景不透明度',
            onLiveChange: (value: number) => this.onWallpaperOverallOpacity(Math.max(0.25, Math.min(1, value / 100))),
            onCommit: (value: number) => this.onWallpaperOverallOpacity(Math.max(0.25, Math.min(1, value / 100)))
          }).width('100%')
        }.width('100%').padding({ left: 18, right: 18, top: 10, bottom: 14 })
      }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)
    }
  }

  /** 二级页：快捷键管理（鸿蒙 PC） */
  @Builder private shortcutsPanel() {
    this.title('键盘快捷键（鸿蒙 PC）')
    Column({ space: 1 }) {
      this.toggle({
        title: '启用键盘快捷键',
        detail: '关闭后暂停响应窗口内快捷键，输入搜索框时自动避让',
        value: this.shortcutsEnabled,
        action: this.onShortcutsEnabled
      })
      Row({ space: 12 }) {
        this.copy({ title: '自定义按键', detail: '点击右侧按键胶囊后直接按下新的组合键；按 Esc 取消，按 Backspace 清空' })
        Button('恢复默认')
          .attributeModifier(musicButtonPress).height(32).padding({ left: 12, right: 12 })
          .fontSize(12).fontColor(ACCENT).backgroundColor('#2064D2FF').borderRadius(16)
          .onClick(() => {
            this.recordingShortcutId = '';
            this.shortcutConflictMsg = '';
            this.onResetShortcuts();
          })
      }.width('100%').padding(18)
      if (this.shortcutConflictMsg) {
        Text(this.shortcutConflictMsg).fontSize(12).fontColor('#FF8B94').padding({ left: 18, right: 18, bottom: 8 }).width('100%')
      }
      ForEach(SHORTCUT_ACTIONS, (item: ShortcutActionDef) => {
        Row({ space: 8 }) {
          this.copy({ title: item.label, detail: item.detail })
          Button(this.recordingShortcutId === item.id ? '请按键…' : (this.shortcuts[item.id] || '未设置'))
            .attributeModifier(musicButtonPress)
            .height(34)
            .padding({ left: 14, right: 14 })
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.recordingShortcutId === item.id ? '#081018' : TEXT)
            .backgroundColor(this.recordingShortcutId === item.id ? ACCENT : '#1AFFFFFF')
            .borderRadius(17)
            .onClick(() => {
              this.shortcutConflictMsg = '';
              this.recordingShortcutId = this.recordingShortcutId === item.id ? '' : item.id;
            })
            .onKeyEvent((event: KeyEvent) => {
              if (this.recordingShortcutId !== item.id || event.type !== KeyType.Down) return;
              const combo = formatKeyEventCombo(event);
              if (!combo) return;
              if (combo === 'Escape') {
                this.recordingShortcutId = '';
                return;
              }
              if (combo === 'Backspace' || combo === 'Delete') {
                this.shortcutConflictMsg = '';
                this.recordingShortcutId = '';
                this.onShortcutChange(item.id, '');
                return;
              }
              let conflictName = '';
              for (const other of SHORTCUT_ACTIONS) {
                if (other.id !== item.id && this.shortcuts[other.id] === combo) {
                  conflictName = other.label;
                  break;
                }
              }
              if (conflictName) {
                this.shortcutConflictMsg = `键位「${combo}」已被「${conflictName}」占用，请换其他按键`;
                return;
              }
              this.shortcutConflictMsg = '';
              this.recordingShortcutId = '';
              this.onShortcutChange(item.id, combo);
            })
          if (this.shortcuts[item.id] !== item.defaultKey) {
            Button('恢复')
              .height(30).padding({ left: 8, right: 8 }).fontSize(11).fontColor(ACCENT)
              .backgroundColor(Color.Transparent)
              .onClick(() => {
                this.shortcutConflictMsg = '';
                this.recordingShortcutId = '';
                this.onShortcutChange(item.id, item.defaultKey);
              })
          }
          if (this.shortcuts[item.id]) {
            Button('清除')
              .height(30).padding({ left: 8, right: 8 }).fontSize(11).fontColor(MUTED)
              .backgroundColor(Color.Transparent)
              .onClick(() => {
                this.shortcutConflictMsg = '';
                this.recordingShortcutId = '';
                this.onShortcutChange(item.id, '');
              })
          }
        }.width('100%').padding({ left: 18, right: 14, top: 12, bottom: 12 })
      }, (item: ShortcutActionDef) => item.id)
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)
  }

  private isTrustedDeviceId(id: string): boolean {
    return this.trustedDevices.some((item: TrustedDevice) => item.id === id);
  }

  private onlineDeviceById(id: string): LanDevice | undefined {
    return this.devices.find((item: LanDevice) => item.id === id);
  }

  private untrustedNearbyDevices(): LanDevice[] {
    return this.devices
      .filter((item: LanDevice) => !this.isTrustedDeviceId(item.id))
      .sort((a: LanDevice, b: LanDevice) => a.name.localeCompare(b.name));
  }

  private trustedDeviceDetail(item: TrustedDevice): string {
    const online = this.onlineDeviceById(item.id);
    const parts: string[] = [devicePlatformName(item.platform)];
    if (online) {
      parts.push(`在线 · ${online.address}:${online.port}`);
      if (online.autoSyncPlaylists) parts.push('自动同步已开启');
    } else {
      parts.push('离线');
    }
    return parts.join(' · ');
  }

  private nearbyDeviceDetail(device: LanDevice): string {
    const parts: string[] = [
      '未信任',
      devicePlatformName(device.platform),
      `${device.address}:${device.port}`,
    ];
    if (device.ssid) parts.push(device.ssid);
    if (device.autoSyncPlaylists) parts.push('自动同步已开启');
    return parts.join(' · ');
  }

  private confirmRemoveTrusted(item: TrustedDevice): void {
    this.getUIContext().showAlertDialog({
      title: '移出信任圈',
      message: `确定将「${item.name}」移出设备信任圈吗？移出后双方将无法手动发送或自动同步数据。`,
      autoCancel: true,
      systemMaterial: musicMenuMaterial(),
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '确认移出', fontColor: '#FF453A', action: () => { this.onRemoveTrusted(item.id); } }
    });
  }

  private islandPrefsModified(): boolean {
    return this.islandAlign !== 'auto' ||
      this.islandWidthDelta !== 0 ||
      this.islandHeightDelta !== 0 ||
      this.islandOffsetX !== 0 ||
      this.islandOffsetY !== 0;
  }

  private formatSignedVp(value: number, posPrefix: string = '+', negPrefix: string = '-'): string {
    if (value === 0) return '默认';
    return value > 0 ? `${posPrefix}${value} vp` : `${negPrefix}${Math.abs(value)} vp`;
  }

  /** 二级页：局域网同步 */
  @Builder private syncPanel() {
    this.title('局域网同步')
    Text(this.lanSsid ? `本机 Wi‑Fi：${this.lanSsid}${this.lanLocalAddress ? ' · ' + this.lanLocalAddress : ''}` : `设备需连接同一局域网${this.lanLocalAddress ? '（本机 ' + this.lanLocalAddress + '）' : ''}`).fontSize(13).fontColor(MUTED).width('100%')
    Text('仅已加入「设备信任圈」的设备可发送或自动同步数据，防止同 Wi‑Fi 下陌生设备误同步。').fontSize(13).fontColor(MUTED).width('100%').padding({ top: 8, bottom: 12 })
    Column({ space: 1 }) {
      this.toggle({ title: '同局域网自动同步歌单', detail: '仅与信任圈内同样开启此项的设备自动合并歌单与收藏（不覆盖音源与设置）', value: this.lanAutoSync, action: this.onLanAutoSync })
      this.toggle({ title: '信任圈成员互通', detail: '开启后，配对新设备时自动同步对方信任圈里的设备并互相引荐；关闭则仅拉入当前配对设备', value: this.trustCircleTransitive, action: this.onTrustCircleTransitive })
      this.link({ title: '自组空间声场', detail: this.soundfieldSummary, label: '工作台', action: () => this.onOpenSoundfield() })
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)

    // 直接渲染 Text，避免 @Builder 原始值传参导致 trustedDevices.length 变化不刷新。
    Text(`设备信任圈（${this.trustedDevices.length} 台）`)
      .fontSize(14).fontWeight(FontWeight.Medium).fontColor(MUTED)
      .width('100%').padding({ top: 22, bottom: 10, left: 4 })
    Column({ space: 1 }) {
      if (!this.trustedDevices.length) {
        Text('尚未信任任何设备：请在下方「附近设备」点击「加入信任圈」，对端核对验证码确认后即可在此发送同步。')
          .fontSize(13).fontColor(MUTED).width('100%').padding(18)
      }
      ForEach(this.trustedDevices, (item: TrustedDevice) => {
        Row({ space: 10 }) {
          this.copy({ title: item.name, detail: this.trustedDeviceDetail(item) })
          Row({ space: 8 }) {
            Button(this.onlineDeviceById(item.id) ? '发送' : '离线')
              .attributeModifier(musicButtonPress)
              .height(34).padding({ left: 14, right: 14 })
              .fontSize(13).fontWeight(FontWeight.Medium)
              .fontColor(this.onlineDeviceById(item.id) ? ACCENT : MUTED)
              .backgroundColor(this.onlineDeviceById(item.id) ? '#2464D2FF' : $r('app.color.card_surface'))
              .borderRadius(17)
              .enabled(this.onlineDeviceById(item.id) !== undefined)
              .onClick(() => {
                const online = this.onlineDeviceById(item.id);
                if (online) this.onSend(online);
              })
            Button('移除')
              .attributeModifier(musicButtonPress)
              .height(34).padding({ left: 12, right: 12 })
              .fontSize(13).fontColor(MUTED)
              .backgroundColor($r('app.color.card_surface'))
              .borderRadius(17)
              .onClick(() => this.confirmRemoveTrusted(item))
          }
        }.width('100%').padding({ left: 18, right: 14, top: 14, bottom: 14 })
      }, (item: TrustedDevice) => {
        const online = this.onlineDeviceById(item.id);
        return `${item.id}:${item.name}:${online ? `${online.address}:${online.port}:${online.autoSyncPlaylists ? 1 : 0}` : 'offline'}`;
      })
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)

    this.title('附近未信任设备')
    Column({ space: 1 }) {
      if (!this.devices.length) {
        Row({ space: 12 }) {
          LoadingProgress().width(22).height(22)
          Text('正在寻找附近的 LxMine…').fontSize(14).fontColor(MUTED)
        }.width('100%').padding(18)
      } else if (!this.untrustedNearbyDevices().length) {
        Text(`附近发现的 ${this.devices.length} 台设备均已在上方信任圈内，请在信任圈中发送或管理。`)
          .fontSize(13).fontColor(MUTED).width('100%').padding(18)
      } else {
        ForEach(this.untrustedNearbyDevices(), (device: LanDevice) => {
          Row({ space: 10 }) {
            this.copy({ title: device.name, detail: this.nearbyDeviceDetail(device) })
            Button('加入信任圈')
              .attributeModifier(musicButtonPress)
              .height(34).padding({ left: 14, right: 14 })
              .fontSize(13).fontWeight(FontWeight.Medium)
              .fontColor(ACCENT).backgroundColor('#2464D2FF')
              .borderRadius(17)
              .onClick(() => this.onPair(device))
          }.width('100%').padding({ left: 18, right: 14, top: 14, bottom: 14 })
        }, (device: LanDevice) => `${device.id}:${device.address}:${device.port}:${device.autoSyncPlaylists ? '1' : '0'}`)
      }
      Row({ space: 8 }) {
        TextInput({ text: this.directTargetDraft, placeholder: '广播隔离时手动直连 IP:端口' })
          .layoutWeight(1).height(40).fontSize(13).fontColor(TEXT).placeholderColor(MUTED)
          .backgroundColor($r('app.color.card_surface')).borderRadius(12)
          .onChange((value: string) => { this.directTargetDraft = value; })
        Button('直连').attributeModifier(musicButtonPress).height(38).padding({ left: 14, right: 14 })
          .fontSize(13).fontColor(ACCENT).backgroundColor('#2464D2FF').borderRadius(19)
          .enabled(!!this.directTargetDraft.trim())
          .onClick(() => this.onSendDirect(this.directTargetDraft.trim()))
      }.width('100%').padding(14)
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)
    if (this.message) { Text(this.message).fontSize(13).fontColor(ACCENT).width('100%').padding({ top: 12 }) }
  }

  private subPanelTransition(): TransitionEffect {
    return TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ x: 42 }))
      .animation({ curve: curves.springMotion(0.46, 0.84) });
  }

  private mainPanelTransition(): TransitionEffect {
    return this.hasPanelTransitioned
      ? TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ x: -24 }))
        .animation({ curve: curves.springMotion(0.46, 0.84) })
      : TransitionEffect.IDENTITY;
  }

  private cloneHuaweiConfig(): HuaweiMusicConfig {
    const c = this.huaweiStatus.config;
    return {
      clientId: c.clientId,
      clientSecret: c.clientSecret,
      redirectUri: c.redirectUri,
      scopes: c.scopes,
      oauthAuthorizeUrl: c.oauthAuthorizeUrl,
      oauthTokenUrl: c.oauthTokenUrl,
      apiHost: c.apiHost,
      digestUsername: c.digestUsername,
      digestSecret: c.digestSecret,
      digestMode: c.digestMode,
      syncFavorites: c.syncFavorites,
      syncPlaylists: c.syncPlaylists,
      syncRecent: c.syncRecent,
      autoSyncOnLogin: c.autoSyncOnLogin,
      mergeFavorites: c.mergeFavorites,
      mergeRecent: c.mergeRecent,
    };
  }

  private huaweiAccountTitle(): string {
    const st = this.huaweiStatus;
    if (st.loggedIn && st.displayName) return st.displayName;
    if (st.loggedIn && st.snsUserId) return `华为账号 (${st.snsUserId})`;
    if (st.loggedIn) return '已登录华为账号';
    if (st.authPending) return '等待浏览器完成授权…';
    return '未登录华为账号';
  }

  private huaweiAccountDetail(): string {
    const st = this.huaweiStatus;
    const lines: string[] = [];
    if (st.loggedIn) {
      lines.push(`会员状态：${st.membership ? st.membership.summaryText : '点击「刷新会员」获取最新状态'}`);
      lines.push('会话保活：已开启 20 分钟自动保活与 25 分钟会话预刷新，显著减少断连');
    } else {
      lines.push('支持「密码登录器」（HUKS 硬件密钥库加密记住密码，掉线自动续登）或「官方网页登录」，自动同步会员与歌单。');
    }
    if (st.hasSavedCredential) {
      lines.push(`密码登录器：已本机加密记住 ${st.savedAccountMasked || '华为账号'}（${st.autoReloginEnabled ? '掉线自动续登已开启' : '仅手动一键续登'}）`);
    }
    if (st.syncStats && st.syncStats.lastSyncAt > 0) {
      const s = st.syncStats;
      lines.push(`上次同步：收藏 ${s.favoriteCount} 首 · 自建 ${s.ownedPlaylistCount} 个 · 收藏歌单 ${s.savedPlaylistCount} 个 · 最近播放 ${s.recentCount} 首`);
    }
    return lines.join('\n');
  }

  private accountRecordFor(id: string): PlatformAccountRecord {
    if (id === 'tx') return this.accountsStatus.tx;
    if (id === 'kg') return this.accountsStatus.kg;
    if (id === 'kw') return this.accountsStatus.kw;
    return this.accountsStatus.wy;
  }

  private onSelectedAccountTabChanged(): void {
    this.accountMenuOpen = false;
  }

  private platformDetailText(rec: PlatformAccountRecord): string {
    if (!rec.loggedIn) {
      return `通过官方网页登录本人${rec.name}账号后自动同步会员状态、喜欢与歌单，支持双向云端同步，无会员或受限时与已导入音源并发竞速无缝切换。`;
    }
    const base = `会员权益：${rec.vipLabel}${rec.playbackReady ? ' · 支持官方播放竞速' : ' · 缺少播放凭证，建议重新登录'}`;
    if (rec.lastSyncAt > 0) {
      return `${base}\n已同步 ${rec.syncedLists} 个歌单（共 ${rec.syncedTracks} 首）`;
    }
    return base;
  }

  @Builder private accountMenuItemRow(label: string, destructive: boolean, action: () => void) {
    Row() {
      Text(label)
        .fontSize(14)
        .fontWeight(FontWeight.Normal)
        .fontColor(destructive ? '#FF6B6B' : TEXT)
        .maxLines(1)
        .layoutWeight(1)
    }
      .width(216)
      .height(42)
      .padding({ left: 14, right: 14 })
      .borderRadius(12)
      .onClick(() => {
        this.accountMenuOpen = false;
        setTimeout(() => action(), 220);
      })
  }

  @Builder private accountMoreMenu() {
    Column({ space: 2 }) {
      if (this.selectedAccountTab === 'hw') {
        if (this.huaweiStatus.loggedIn) {
          this.accountMenuItemRow('刷新会员状态', false, () => this.onHuaweiRefreshMembership())
          this.accountMenuItemRow(this.huaweiStatus.hasSavedCredential ? '密码登录器（修改 / 续登）' : '密码登录器', false, () => this.onHuaweiPasswordLogin())
          if (this.huaweiStatus.hasSavedCredential) {
            this.accountMenuItemRow('一键自动续登', false, () => this.onHuaweiReloginNow())
          }
          this.accountMenuItemRow('重新网页登录', false, () => this.onHuaweiBrowserLogin())
          this.accountMenuItemRow('手动回调 / 令牌', false, () => this.onHuaweiManualLogin())
          Divider().color('#1E888888').margin({ left: 12, right: 12, top: 2, bottom: 2 })
          if (this.huaweiStatus.hasSavedCredential) {
            this.accountMenuItemRow('清除已存密码', true, () => this.onHuaweiClearCredential())
          }
          this.accountMenuItemRow('退出登录', true, () => this.onHuaweiLogout())
        } else {
          if (this.huaweiStatus.hasSavedCredential) {
            this.accountMenuItemRow('官方网页登录', false, () => this.onHuaweiBrowserLogin())
          }
          this.accountMenuItemRow('手动回调 / 令牌', false, () => this.onHuaweiManualLogin())
          if (this.huaweiStatus.hasSavedCredential) {
            Divider().color('#1E888888').margin({ left: 12, right: 12, top: 2, bottom: 2 })
            this.accountMenuItemRow('清除已存密码', true, () => this.onHuaweiClearCredential())
          }
        }
      } else {
        this.accountMenuItemRow('刷新会员状态', false, () => this.onAccountRefresh(this.selectedAccountTab))
        this.accountMenuItemRow('重新网页登录', false, () => this.onAccountWebLogin(this.selectedAccountTab))
        this.accountMenuItemRow('Cookie 登录 / 更新', false, () => this.onAccountCookieLogin(this.selectedAccountTab))
        Divider().color('#1E888888').margin({ left: 12, right: 12, top: 2, bottom: 2 })
        this.accountMenuItemRow('退出登录', true, () => this.onAccountLogout(this.selectedAccountTab))
      }
    }
      .padding(6)
  }

  private accountTabTransition(): TransitionEffect {
    return TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: 10 }))
      .animation({ curve: curves.springMotion(0.46, 0.84) });
  }

  @Builder private accountsPanel() {
    Column({ space: 2 }) {
      if (this.selectedAccountTab === 'hw') {
        Column({ space: 2 }) { this.huaweiPanel() }.width('100%').alignItems(HorizontalAlign.Start).transition(this.accountTabTransition())
      } else if (this.selectedAccountTab === 'tx') {
        Column({ space: 2 }) { this.platformAccountDetailPanel('tx') }.width('100%').alignItems(HorizontalAlign.Start).transition(this.accountTabTransition())
      } else if (this.selectedAccountTab === 'wy') {
        Column({ space: 2 }) { this.platformAccountDetailPanel('wy') }.width('100%').alignItems(HorizontalAlign.Start).transition(this.accountTabTransition())
      } else if (this.selectedAccountTab === 'kg') {
        Column({ space: 2 }) { this.platformAccountDetailPanel('kg') }.width('100%').alignItems(HorizontalAlign.Start).transition(this.accountTabTransition())
      } else {
        Column({ space: 2 }) { this.platformAccountDetailPanel('kw') }.width('100%').alignItems(HorizontalAlign.Start).transition(this.accountTabTransition())
      }

      this.title('播放竞速与曲库融合')
      Column({ space: 1 }) {
        this.toggle({
          title: '会员账号优先播放',
          detail: '按真实会员权限优先使用官方账号播放；无会员或歌曲受限时与已导入音源并发竞速无缝切换',
          value: this.accountsStatus.settings.accountVipPriority,
          action: (v: boolean) => this.onAccountVipPriority(v)
        })
        this.toggle({
          title: '合并各平台「我的收藏」',
          detail: '开启后实时并入「我的收藏」并双向同步云端；关闭后按平台拆分为独立收藏歌单，点击爱心可弹窗选择收藏到任意已登录平台',
          value: this.accountsStatus.settings.mergeFavorites || this.huaweiStatus.config.mergeFavorites,
          action: (v: boolean) => this.onAccountMergeFavorites(v)
        })
        this.toggle({
          title: '合并各平台「最近播放」',
          detail: '开启后与本机最近播放实时合并；关闭后拆分为各平台独立「最近播放」歌单',
          value: this.accountsStatus.settings.mergeRecent || this.huaweiStatus.config.mergeRecent,
          action: (v: boolean) => this.onAccountMergeRecent(v)
        })
      }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: this.sideInset, right: this.sideInset })
  }

  @Builder private platformAccountDetailPanel(provider: string) {
    this.title(`${this.accountRecordFor(provider).name}账号与会员`)
    Column({ space: 12 }) {
      Row({ space: 10 }) {
        Text(this.accountRecordFor(provider).loggedIn
          ? `${this.accountRecordFor(provider).nickname || this.accountRecordFor(provider).name}${this.accountRecordFor(provider).userId ? ` (ID: ${this.accountRecordFor(provider).userId})` : ''}`
          : `未登录${this.accountRecordFor(provider).name}账号`)
          .fontSize(16).fontWeight(FontWeight.Medium).fontColor(TEXT)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        Text(this.accountRecordFor(provider).loggedIn ? this.accountRecordFor(provider).vipLabel : '未登录')
          .fontSize(11).fontWeight(FontWeight.Medium)
          .fontColor(this.accountRecordFor(provider).loggedIn && this.accountRecordFor(provider).isVip ? ACCENT : MUTED)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(999)
          .backgroundColor(this.accountRecordFor(provider).loggedIn && this.accountRecordFor(provider).isVip ? '#2464D2FF' : '#14888888')
      }.width('100%')

      Text(this.platformDetailText(this.accountRecordFor(provider))).fontSize(12).fontColor(MUTED).lineHeight(18).width('100%')

      if (this.accountRecordFor(provider).lastError) {
        Text(this.accountRecordFor(provider).lastError).fontSize(12).fontColor('#FF6B6B').lineHeight(17).width('100%')
      }

      Row({ space: 10 }) {
        if (this.accountRecordFor(provider).loggedIn) {
          Button(this.accountSyncingPlatform === provider ? '同步中…' : '同步歌单与会员').attributeModifier(musicButtonPress)
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_on_accent'))
            .backgroundColor(ACCENT).borderRadius(20).height(40).layoutWeight(1)
            .enabled(this.accountSyncingPlatform !== provider)
            .onClick(() => this.onAccountSync(provider))
          Button('更多操作').attributeModifier(musicButtonPress)
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor(TEXT)
            .backgroundColor('#1A888888').borderRadius(20).height(40).layoutWeight(1)
            .onClick(() => { this.accountMenuOpen = !this.accountMenuOpen; })
            .bindMenu(this.accountMenuOpen, this.accountMoreMenu, {
              onDisappear: () => { this.accountMenuOpen = false; },
              systemMaterial: musicMenuMaterial()
            })
        } else {
          Button('官方网页登录').attributeModifier(musicButtonPress)
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_on_accent'))
            .backgroundColor(ACCENT).borderRadius(20).height(40).layoutWeight(1)
            .onClick(() => this.onAccountWebLogin(provider))
          Button('Cookie 登录').attributeModifier(musicButtonPress)
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor(TEXT)
            .backgroundColor('#1A888888').borderRadius(20).height(40).layoutWeight(1)
            .onClick(() => this.onAccountCookieLogin(provider))
        }
      }.width('100%').constraintSize({ maxWidth: 420 })

      Text('安全与竞速说明：登录凭证仅保存在本机应用沙箱，绝不上传云端；曲库收藏与自建歌单支持与平台双向同步，非会员或受限曲目将自动无缝回退至已导入音源并发竞速播放。')
        .fontSize(11).fontColor(MUTED).lineHeight(16).width('100%')
    }.width('100%').padding(18).backgroundColor($r('app.color.card_surface')).borderRadius(20).alignItems(HorizontalAlign.Start)

    this.title('曲库同步选项')
    Column({ space: 1 }) {
      this.toggle({
        title: '同步收藏歌曲',
        detail: `双向同步${this.accountRecordFor(provider).name}云端「我喜欢」曲目`,
        value: this.accountRecordFor(provider).syncOptions.syncFavorites,
        action: (v: boolean) => this.onAccountSyncOption(provider, 'syncFavorites', v)
      })
      this.toggle({
        title: '同步自建与收藏歌单',
        detail: '按原歌单结构同步至曲库，增删歌曲与新建/删除歌单同步回云端',
        value: this.accountRecordFor(provider).syncOptions.syncPlaylists,
        action: (v: boolean) => this.onAccountSyncOption(provider, 'syncPlaylists', v)
      })
      this.toggle({
        title: '同步最近播放',
        detail: `同步${this.accountRecordFor(provider).name}云端最近播放记录`,
        value: this.accountRecordFor(provider).syncOptions.syncRecent,
        action: (v: boolean) => this.onAccountSyncOption(provider, 'syncRecent', v)
      })
      this.toggle({
        title: '登录后自动同步',
        detail: '完成网页或 Cookie 登录后自动拉取会员状态、喜欢与歌单',
        value: this.accountRecordFor(provider).syncOptions.autoSyncOnLogin,
        action: (v: boolean) => this.onAccountSyncOption(provider, 'autoSyncOnLogin', v)
      })
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)
  }

  @Builder private huaweiPanel() {
    this.title('华为音乐账号与会员')
    Column({ space: 12 }) {
      Row({ space: 10 }) {
        Text(this.huaweiAccountTitle())
          .fontSize(16).fontWeight(FontWeight.Medium).fontColor(TEXT)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        Text(this.huaweiStatus.loggedIn ? (this.huaweiStatus.membership?.isVip ? this.huaweiStatus.membership.planName : '已登录') : '未登录')
          .fontSize(11).fontWeight(FontWeight.Medium)
          .fontColor(this.huaweiStatus.loggedIn && this.huaweiStatus.membership?.isVip ? ACCENT : MUTED)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(999)
          .backgroundColor(this.huaweiStatus.loggedIn && this.huaweiStatus.membership?.isVip ? '#2464D2FF' : '#14888888')
      }.width('100%')

      Text(this.huaweiAccountDetail()).fontSize(12).fontColor(MUTED).lineHeight(18).width('100%')

      if (this.huaweiStatus.lastError) {
        Text(this.huaweiStatus.lastError).fontSize(12).fontColor('#FF6B6B').lineHeight(17).width('100%')
      }

      Row({ space: 10 }) {
        if (this.huaweiStatus.authPending) {
          Button('取消等待').attributeModifier(musicButtonPress)
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor(TEXT)
            .backgroundColor('#1A888888').borderRadius(20).height(40).layoutWeight(1)
            .onClick(() => this.onHuaweiCancelLogin())
          Button('更多操作').attributeModifier(musicButtonPress)
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor(TEXT)
            .backgroundColor('#1A888888').borderRadius(20).height(40).layoutWeight(1)
            .onClick(() => { this.accountMenuOpen = !this.accountMenuOpen; })
            .bindMenu(this.accountMenuOpen, this.accountMoreMenu, {
              onDisappear: () => { this.accountMenuOpen = false; },
              systemMaterial: musicMenuMaterial()
            })
        } else if (this.huaweiStatus.loggedIn) {
          Button(this.huaweiStatus.syncing ? '同步中…' : '同步歌单与会员').attributeModifier(musicButtonPress)
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_on_accent'))
            .backgroundColor(ACCENT).borderRadius(20).height(40).layoutWeight(1)
            .enabled(!this.huaweiStatus.syncing)
            .onClick(() => this.onHuaweiSync())
          Button('更多操作').attributeModifier(musicButtonPress)
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor(TEXT)
            .backgroundColor('#1A888888').borderRadius(20).height(40).layoutWeight(1)
            .onClick(() => { this.accountMenuOpen = !this.accountMenuOpen; })
            .bindMenu(this.accountMenuOpen, this.accountMoreMenu, {
              onDisappear: () => { this.accountMenuOpen = false; },
              systemMaterial: musicMenuMaterial()
            })
        } else {
          Button(this.huaweiStatus.hasSavedCredential ? '一键自动续登' : '官方网页登录').attributeModifier(musicButtonPress)
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_on_accent'))
            .backgroundColor(ACCENT).borderRadius(20).height(40).layoutWeight(1)
            .onClick(() => {
              if (this.huaweiStatus.hasSavedCredential) this.onHuaweiReloginNow();
              else this.onHuaweiBrowserLogin();
            })
          Button('密码登录器').attributeModifier(musicButtonPress)
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor(TEXT)
            .backgroundColor('#1A888888').borderRadius(20).height(40).layoutWeight(1)
            .onClick(() => this.onHuaweiPasswordLogin())
          Button('···').attributeModifier(musicButtonPress)
            .fontSize(16).fontWeight(FontWeight.Bold).fontColor(TEXT)
            .backgroundColor('#1A888888').borderRadius(20).width(44).height(40).padding(0)
            .accessibilityText('更多登录方式')
            .onClick(() => { this.accountMenuOpen = !this.accountMenuOpen; })
            .bindMenu(this.accountMenuOpen, this.accountMoreMenu, {
              onDisappear: () => { this.accountMenuOpen = false; },
              systemMaterial: musicMenuMaterial()
            })
        }
      }.width('100%').constraintSize({ maxWidth: 420 })

      Text('说明：采用华为账号标准 HMS OAuth 2.0 授权，密码登录器使用鸿蒙 HUKS 硬件密钥库（AES-256-GCM）仅在本机加密保存，不上传任何第三方服务器；触发图形/短信验证时将交由你在官方页面完成。')
        .fontSize(11).fontColor(MUTED).lineHeight(16).width('100%')
    }.width('100%').padding(18).backgroundColor($r('app.color.card_surface')).borderRadius(20).alignItems(HorizontalAlign.Start)

    this.title('曲库同步选项')
    Column({ space: 1 }) {
      if (this.huaweiStatus.hasSavedCredential) {
        this.toggle({
          title: '掉线自动无感续登',
          detail: '检测到华为音乐会话超时后自动利用本机 HUKS 加密凭据与持久会话静默续登',
          value: this.huaweiStatus.autoReloginEnabled,
          action: (v: boolean) => { this.onHuaweiToggleAutoRelogin(v); }
        })
      }
      this.toggle({
        title: '同步收藏歌曲',
        detail: '同步华为音乐云端收藏曲目（自建与收藏歌单始终独立保留）',
        value: this.huaweiStatus.config.syncFavorites,
        action: (v: boolean) => {
          const next = this.cloneHuaweiConfig();
          next.syncFavorites = v;
          this.onHuaweiSaveConfig(next, '');
        }
      })
      this.toggle({
        title: '同步自建与收藏歌单',
        detail: '按原歌单结构同步至曲库，重复同步原地更新',
        value: this.huaweiStatus.config.syncPlaylists,
        action: (v: boolean) => {
          const next = this.cloneHuaweiConfig();
          next.syncPlaylists = v;
          this.onHuaweiSaveConfig(next, '');
        }
      })
      this.toggle({
        title: '同步最近播放',
        detail: '同步华为音乐云端最近播放记录',
        value: this.huaweiStatus.config.syncRecent,
        action: (v: boolean) => {
          const next = this.cloneHuaweiConfig();
          next.syncRecent = v;
          this.onHuaweiSaveConfig(next, '');
        }
      })
      this.toggle({
        title: '登录后自动同步',
        detail: '完成浏览器授权后自动拉取会员信息与歌单',
        value: this.huaweiStatus.config.autoSyncOnLogin,
        action: (v: boolean) => {
          const next = this.cloneHuaweiConfig();
          next.autoSyncOnLogin = v;
          this.onHuaweiSaveConfig(next, '');
        }
      })
    }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(20)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.panel === 'accounts' || this.panel === 'huawei') {
        Scroll(this.subScroller) {
          Column({ space: 2 }) { this.accountsPanel() }
            .width('100%').alignItems(HorizontalAlign.Start).padding({ top: this.contentTop + 56, bottom: 180 })
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).fadingEdge(false)
          .onDidScroll((x: number, y: number, state: ScrollState) => { if (state !== ScrollState.Idle) this.onScroll(this.subScroller.currentOffset().yOffset); })
          .transition(this.subPanelTransition())
      } else if (this.panel === 'playback') {
        Scroll(this.subScroller) {
          Column({ space: 2 }) { this.playbackPanel() }
            .width('100%').alignItems(HorizontalAlign.Start).padding({ left: this.sideInset, right: this.sideInset, top: this.contentTop + 12, bottom: 180 })
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).fadingEdge(false)
          .onDidScroll((x: number, y: number, state: ScrollState) => { if (state !== ScrollState.Idle) this.onScroll(this.subScroller.currentOffset().yOffset); })
          .transition(this.subPanelTransition())
      } else if (this.panel === 'appearance') {
        Scroll(this.subScroller) {
          Column({ space: 2 }) { this.appearancePanel() }
            .width('100%').alignItems(HorizontalAlign.Start).padding({ left: this.sideInset, right: this.sideInset, top: this.contentTop + 12, bottom: 180 })
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).fadingEdge(false)
          .onDidScroll((x: number, y: number, state: ScrollState) => { if (state !== ScrollState.Idle) this.onScroll(this.subScroller.currentOffset().yOffset); })
          .transition(this.subPanelTransition())
      } else if (this.panel === 'lyrics') {
        Scroll(this.subScroller) {
          Column({ space: 2 }) { this.lyricPanel() }
            .width('100%').alignItems(HorizontalAlign.Start).padding({ left: this.sideInset, right: this.sideInset, top: this.contentTop + 12, bottom: 180 })
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).fadingEdge(false)
          .onDidScroll((x: number, y: number, state: ScrollState) => { if (state !== ScrollState.Idle) this.onScroll(this.subScroller.currentOffset().yOffset); })
          .transition(this.subPanelTransition())
      } else if (this.panel === 'general') {
        Scroll(this.subScroller) {
          Column({ space: 2 }) { this.generalPanel() }
            .width('100%').alignItems(HorizontalAlign.Start).padding({ left: this.sideInset, right: this.sideInset, top: this.contentTop + 12, bottom: 180 })
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).fadingEdge(false)
          .onDidScroll((x: number, y: number, state: ScrollState) => { if (state !== ScrollState.Idle) this.onScroll(this.subScroller.currentOffset().yOffset); })
          .transition(this.subPanelTransition())
      } else if (this.panel === 'shortcuts') {
        Scroll(this.subScroller) {
          Column({ space: 2 }) { this.shortcutsPanel() }
            .width('100%').alignItems(HorizontalAlign.Start).padding({ left: this.sideInset, right: this.sideInset, top: this.contentTop + 12, bottom: 180 })
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).fadingEdge(false)
          .onDidScroll((x: number, y: number, state: ScrollState) => { if (state !== ScrollState.Idle) this.onScroll(this.subScroller.currentOffset().yOffset); })
          .transition(this.subPanelTransition())
      } else if (this.panel === 'sync') {
        Scroll(this.subScroller) {
          Column({ space: 2 }) { this.syncPanel() }
            .width('100%').alignItems(HorizontalAlign.Start).padding({ left: this.sideInset, right: this.sideInset, top: this.contentTop + 12, bottom: 180 })
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).fadingEdge(false)
          .onDidScroll((x: number, y: number, state: ScrollState) => { if (state !== ScrollState.Idle) this.onScroll(this.subScroller.currentOffset().yOffset); })
          .transition(this.subPanelTransition())
      } else if (this.panel === 'car' && PRODUCT_NAME.toString() !== 'store') {
        Scroll(this.subScroller) {
          Column({ space: 2 }) {
            this.title('HiCar')
            Text(this.carDetail).fontSize(16).fontColor(TEXT)
            Text('连接检测与车机应用入口分别接入。普通版不会因检测到连接而自动进入车机应用列表。HiCar 兼容版请在车机应用尝鲜区添加“咪咕音乐”，打开后仍为 LxMine；兼容版不能与官方咪咕音乐共存。').fontSize(13).fontColor(MUTED).padding({ top: 16 })
          }
            .width('100%').alignItems(HorizontalAlign.Start).padding({ left: this.sideInset, right: this.sideInset, top: this.contentTop + 12, bottom: 180 })
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).fadingEdge(false)
          .onDidScroll((x: number, y: number, state: ScrollState) => { if (state !== ScrollState.Idle) this.onScroll(this.subScroller.currentOffset().yOffset); })
          .transition(this.subPanelTransition())
      } else {
        Scroll(this.scroller) {
          Column({ space: 2 }) { this.main() }
            .width('100%').alignItems(HorizontalAlign.Start).padding({ left: this.sideInset, right: this.sideInset, top: this.contentTop + 12, bottom: 180 })
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).fadingEdge(false)
          .onDidScroll((x: number, y: number, state: ScrollState) => { if (state !== ScrollState.Idle) this.onScroll(this.scroller.currentOffset().yOffset); })
          .transition(this.mainPanelTransition())
      }
    }.width('100%').height('100%')
  }
}

/** 音乐平台账号页顶部固定悬浮平台切换栏（严格对齐首页 HomeChips：放得下时等宽自适应铺满全宽，超出时左对齐无遮罩横向滑动，绝不居中）。 */
export const ACCOUNTS_CHIPS_VERTICAL_PAD: number = 16;
const ACCT_CHIP_GAP: number = 10;

@Component
export struct AccountsPlatformChipsBar {
  @Prop selectedAccountTab: string = 'hw';
  @Prop sideInset: number = 20;
  @Prop huaweiStatus: HuaweiStatusSnapshot = {
    configured: false,
    digestConfigured: false,
    loggedIn: false,
    authPending: false,
    syncing: false,
    config: defaultHuaweiConfig(),
    snsUserId: '',
    displayName: '',
    membership: null,
    syncStats: null,
    favoriteCount: 0,
    recentCount: 0,
    hasSavedCredential: false,
    savedAccountMasked: '',
    autoReloginEnabled: false,
    sessionUpdatedAt: 0,
    lastError: '',
  };
  @Prop accountsStatus: PlatformAccountsSnapshot = defaultPlatformAccountsSnapshot();
  @StorageProp('lxmineBoostImmersive') private boostImmersive: boolean = false;
  @State private barWidth: number = 0;
  @State private pressedChip: string = '';
  onSelect: (id: string) => void = () => {};

  private accountRecordFor(id: string): PlatformAccountRecord {
    if (id === 'tx') return this.accountsStatus.tx;
    if (id === 'kg') return this.accountsStatus.kg;
    if (id === 'kw') return this.accountsStatus.kw;
    return this.accountsStatus.wy;
  }

  private tiles(): AccountTileEntry[] {
    const hw = this.huaweiStatus;
    const tx = this.accountsStatus.tx;
    const wy = this.accountsStatus.wy;
    const kg = this.accountsStatus.kg;
    const kw = this.accountsStatus.kw;
    return [
      { id: 'hw', name: '华为音乐', icon: $r('app.media.ic_src_hw'), isVip: hw.loggedIn && Boolean(hw.membership?.isVip), sub: '' },
      { id: 'tx', name: 'QQ 音乐', icon: $r('app.media.ic_src_tx'), isVip: tx.loggedIn && tx.isVip, sub: '' },
      { id: 'wy', name: '网易云音乐', icon: $r('app.media.ic_src_wy'), isVip: wy.loggedIn && wy.isVip, sub: '' },
      { id: 'kg', name: '酷狗音乐', icon: $r('app.media.ic_src_kg'), isVip: kg.loggedIn && kg.isVip, sub: '' },
      { id: 'kw', name: '酷我音乐', icon: $r('app.media.ic_src_kw'), isVip: kw.loggedIn && kw.isVip, sub: '' },
    ];
  }

  private isLoggedIn(id: string): boolean {
    if (id === 'hw') return this.huaweiStatus.loggedIn;
    const rec = this.accountRecordFor(id);
    return Boolean(rec && rec.loggedIn);
  }

  private badge(item: AccountTileEntry): string {
    if (!item.isVip) return '';
    if (item.id === 'hw') return 'VIP';
    const rec = this.accountRecordFor(item.id);
    return rec && rec.isSvip ? 'SVIP' : 'VIP';
  }

  private innerWidth(): number {
    return Math.max(0, this.barWidth - this.sideInset * 2);
  }

  private scrollChipWidth(item: AccountTileEntry): number {
    const extra = item.isVip ? 38 : (this.isLoggedIn(item.id) ? 14 : 0);
    return Math.max(96, item.name.length * 14 + 48 + extra);
  }

  private fitsFullWidth(items: AccountTileEntry[]): boolean {
    const count = items.length;
    if (count <= 0 || this.barWidth <= 0) return false;
    let totalMin = Math.max(0, count - 1) * ACCT_CHIP_GAP;
    for (let i = 0; i < count; i++) {
      totalMin += this.scrollChipWidth(items[i]);
    }
    return this.innerWidth() >= totalMin;
  }

  private stretchedChipWidth(count: number): number {
    if (count <= 0 || this.innerWidth() <= 60) return 104;
    return Math.floor((this.innerWidth() - Math.max(0, count - 1) * ACCT_CHIP_GAP) / count);
  }

  @Builder private chipItem(item: AccountTileEntry, pillW: number, stretched: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      if (this.boostImmersive && this.selectedAccountTab !== item.id && pillW > 24) {
        HdsExquisiteCapsule({ pillWidth: pillW, pillHeight: 40 })
      }
      Button({ type: ButtonType.Capsule }) {
        Row({ space: 6 }) {
          Image(item.icon).width(18).height(18).borderRadius(5).objectFit(ImageFit.Contain)
          Text(item.name)
            .fontSize(14)
            .fontWeight(this.selectedAccountTab === item.id ? FontWeight.Medium : FontWeight.Normal)
            .maxLines(1)
            .fontColor(this.selectedAccountTab === item.id ? ON_ACCENT : TEXT)
          if (this.badge(item).length > 0) {
            Text(this.badge(item))
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.selectedAccountTab === item.id ? ON_ACCENT : ACCENT)
              .backgroundColor(this.selectedAccountTab === item.id ? '#28081018' : '#2864D2FF')
              .borderRadius(8)
              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
          } else if (this.isLoggedIn(item.id)) {
            Row().width(6).height(6).borderRadius(3)
              .backgroundColor(this.selectedAccountTab === item.id ? ON_ACCENT : '#34D399')
          }
        }.justifyContent(FlexAlign.Center)
      }
        .width(stretched ? '100%' : pillW).height(40).padding({ left: 12, right: 12 }).stateEffect(false)
        .fontColor(this.selectedAccountTab === item.id ? ON_ACCENT : TEXT)
        .backgroundColor(this.selectedAccountTab === item.id ? ACCENT : Color.Transparent)
        .systemMaterial((this.selectedAccountTab === item.id || this.boostImmersive) ? uiMaterial.Material.empty : musicMaterial())
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down) this.pressedChip = item.id;
          if (event.type === TouchType.Up || event.type === TouchType.Cancel) this.pressedChip = '';
        })
        .onClick(() => this.onSelect(item.id))
    }
      .width(stretched ? undefined : pillW)
      .layoutWeight(stretched ? 1 : 0)
      .height(40).clip(false)
      .scale({
        x: this.pressedChip === item.id ? (this.boostImmersive ? EXQUISITE_PRESS_SCALE : MATERIAL_PRESS_SCALE) : 1,
        y: this.pressedChip === item.id ? (this.boostImmersive ? EXQUISITE_PRESS_SCALE : MATERIAL_PRESS_SCALE) : 1
      })
      .animation(this.boostImmersive ? { curve: curves.springMotion(0.30, 0.72) } : { duration: 150, curve: Curve.EaseOut })
  }

  build() {
    Column() {
      MaterialSurface({ surfaceHeight: 40 }) {
        if (this.fitsFullWidth(this.tiles())) {
          Row({ space: ACCT_CHIP_GAP }) {
            ForEach(this.tiles(), (item: AccountTileEntry) => {
              this.chipItem(item, this.stretchedChipWidth(this.tiles().length), true)
            }, (item: AccountTileEntry) => `${item.id}:${item.isVip}:${this.isLoggedIn(item.id)}:fit`)
          }
            .width('100%')
            .height(40 + ACCOUNTS_CHIPS_VERTICAL_PAD * 2)
            .padding({
              left: this.sideInset,
              right: this.sideInset,
              top: ACCOUNTS_CHIPS_VERTICAL_PAD,
              bottom: ACCOUNTS_CHIPS_VERTICAL_PAD
            })
            .alignItems(VerticalAlign.Center)
            .clip(false)
        } else {
          Scroll() {
            Row({ space: ACCT_CHIP_GAP }) {
              ForEach(this.tiles(), (item: AccountTileEntry) => {
                this.chipItem(item, this.scrollChipWidth(item), false)
              }, (item: AccountTileEntry) => `${item.id}:${item.isVip}:${this.isLoggedIn(item.id)}:scroll`)
            }
              .padding({
                left: this.sideInset,
                right: this.sideInset,
                top: ACCOUNTS_CHIPS_VERTICAL_PAD,
                bottom: ACCOUNTS_CHIPS_VERTICAL_PAD
              })
              .clip(false)
          }
            .width('100%')
            .height(40 + ACCOUNTS_CHIPS_VERTICAL_PAD * 2)
            .align(Alignment.Start)
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .fadingEdge(false)
            .edgeEffect(EdgeEffect.Spring)
            .clip(false)
        }
      }
    }.width('100%').clip(false).hitTestBehavior(HitTestMode.None)
      .onAreaChange((_oldArea: Area, area: Area) => {
        const w = Math.floor(Number(area.width));
        if (w > 0 && w !== this.barWidth) this.barWidth = w;
      })
  }
}
