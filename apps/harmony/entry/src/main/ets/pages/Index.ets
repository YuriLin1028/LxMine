import { musicButtonPress } from '../components/MaterialControls';
import { webview } from '@kit.ArkWeb';
import { PRODUCT_NAME } from 'BuildProfile';
import { AbilityConstant, common, ConfigurationConstant, Want } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { avSession, AVCastPickerStyle } from '@kit.AVSessionKit';
import { ShareService } from '../services/ShareService';
import { deviceInfo } from '@kit.BasicServicesKit';
import { picker, fileIo, fileUri } from '@kit.CoreFileKit';
import { buffer } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { uiMaterial, window, curves, LengthMetrics, display } from '@kit.ArkUI';
import { hdsMaterial } from '@kit.UIDesignKit';
import { GripService, GripSide, isGripSupportedDevice } from '../services/GripService';
import { MINE_RADIO_MODES, MineRadioMode } from '../model/MineRadioModes';
import { MaterialSurface, MaterialIcon, MaterialBall, musicMaterial, musicMenuMaterial, MATERIAL_PRESS_SCALE, EXQUISITE_PRESS_SCALE, HdsExquisiteCapsule, HdsExquisiteCircle, isNativeExquisiteDevice, nativeMaterialLevelLabel, logMaterialCapabilities } from '../components/MaterialControls';
import { Song } from '../model/Song';
import { loadPlaybackSnapshot, savePlaybackSnapshot, loadRecentSongs, saveRecentSongs } from '../services/Store';
import { setLatestPlaybackState } from '../services/Continuation';
import { searchLx, searchAllLx, LxSearchSource, LxSearchResult } from '../services/SearchApi';
import {
  huaweiMusic,
  HuaweiMusicConfig,
  HuaweiStatusSnapshot,
  HuaweiSyncedPlaylistData,
  defaultHuaweiConfig,
} from '../services/HuaweiMusicService';
import {
  platformAccounts,
  PlatformAccountsSnapshot,
  PlatformAccountRecord,
  isAccountEntitledVip,
  AccountSyncedPlaylist,
  defaultPlatformAccountsSnapshot,
  ACCOUNT_PLATFORMS,
  platformDisplayName,
  parseCookieHeader,
  qqUinFromMap,
  qqPlaybackKeyFromMap,
  kugouUserIdFromMap,
  kugouTokenFromMap,
  kuwoUserIdFromMap,
  kuwoTokenFromMap,
  clearPlatformWebSessionAsync,
} from '../services/PlatformAccountsService';
import { raceAccountAndLx, RacePlaybackHit, LxPlaybackResolver, normalizeAccountPlatform } from '../services/PlaybackRacer';
import { dedupeMergedSongs } from '../services/SongDedupe';
import {
  QualityOptionItem,
  clampQualityForTier,
  defaultQualityPrefs,
  normalizeQualityBucket,
  normalizeQualityForBucket,
  normalizeQualityPrefsMap,
  qualityBucketLabel,
  qualityLabelForBucket,
  qualityOptionsForBucket,
  qualityValueForBucket,
  isLosslessQualityValue,
} from '../services/QualityCatalog';
import { CatalogueResults } from '../components/CatalogueResults';
import { CatalogueEntity, searchCatalogue, catalogueTracks, SEARCH_KINDS, SEARCH_KIND_IDS } from '../services/CatalogueApi';
import { LxHost, LxSourceInfo, LxSongInfo, LxHash } from '../services/LxRuntime';
import { PlayerService, SessionLyricLine } from '../services/PlayerService';
import { decodePlaylistFile } from '../services/PlaylistFiles';
import { LyricLine, LyricWord, parseLrc, alignAuxLyricsToMain } from '../services/LyricParser';
import { publicLyricBundle } from '../services/LyricService';
import { initStore, loadAppData, saveAppData, loadDeviceId, loadTrustedDevices, saveTrustedDevices, loadTrustCircleTransitive, saveTrustCircleTransitive, loadPendingVouches, savePendingVouches, saveUiDiagnostics, loadHomeCache, saveHomeCache, AppData } from '../services/Store';
import { LanDiscovery, LanDevice, AnnounceMessage, LanPlaybackSummary, LanHandoffClaimRequest } from '../services/LanDiscovery';
import { LanSyncServer, SyncIncoming, AutoSyncServerReply, PairRespondOptions, VouchHandlerReply, HandoffClaimServerReply } from '../services/LanSyncServer';
import {
  pushBundleDetailed,
  pushDirectDetailed,
  pingDirect,
  pairDirect,
  vouchDirect,
  unpairDirect,
  exchangeAutoPlaylists,
  claimLanHandoff,
  SyncBundle,
  SyncSourcePayload,
  TrustedDevice,
  PairRequestPayload,
  UnpairRequestPayload,
  LanPushResponse,
  PeerSummary,
  IntroducedPeer,
  PendingVouch,
  VouchRequestPayload,
  PENDING_VOUCH_TTL_MS,
  uniqueSyncSources,
  parseTrustedDevices,
  parsePendingVouches,
  generateTrustToken,
  generatePairCode,
  formatPairCode,
  safeTokenEquals,
} from '../services/LanSyncClient';
import { SourceImportBatch } from '../services/SourceImports';
import { MusicPlaylist, createPlaylist, parsePlaylists, canonicalCloudPlaylistKey, deduplicateCloudPlaylists, playlistWithSong, playlistWithSongs, playlistWithoutSongs, playlistRenamed, playlistCoverUpdated, playlistReordered, playlistSongReplaced, playlistCoversPatched, mergeSyncPlaylists, computeSyncDigest, songKey, setGlobalLikedKeys, isGlobalLikedKey } from '../services/MusicLibrary';
import { FeedPlaylist, FeedSongsResult, HomeFeed, FeedSection, loadPlatformSection, loadFeedPlaylistSongs, loadMergedHome, enrichPersonalizedHome, loadMergedChartSongs, platformFeedSongs, hydrateSongCovers, applyCoversToSongs, recordListenHabit, recordDislikeHabit, canonicalSongKey, splitArtists, normArtistToken, isArtistBlocked, isSongHidden, filterHomeFeed, exportHabitState, importHabitState, getHabitArtistScores, fetchRoamBatch } from '../services/HomeFeed';
import { PlatformSwitchDialog } from '../components/PlatformSwitchDialog';
import { AddToPlaylistSheet } from '../components/AddToPlaylistSheet';
import { PlatformWebLoginSheet } from '../components/PlatformWebLoginSheet';
import { UpdateDialog } from '../components/UpdateDialog';
import { AppUpdateInfo, UpdateProgress, isStoreEdition, checkHarmonyUpdate, downloadHapToCache, cancelHarmonyUpdateDownload, saveCachedHapToUserLocation, openAppGalleryInviteTest } from '../services/AppUpdater';
import {
  DesktopLyricBounds,
  DesktopLyricDisplayLine,
  DesktopLyricWordSpan,
  DesktopLyricState,
  HarmonyPcWindowService,
  WallpaperStageState,
  isHarmonyPc
} from '../services/HarmonyPcWindowService';
import { vibrator } from '@kit.SensorServiceKit';
import { IpodTimeline } from '../components/IpodTimeline';
import { DockLayer, PlaybackClockModel } from '../components/DockLayer';
import { SearchPlaybackBar } from '../components/SearchPlaybackBar';
import { MineHome } from '../components/MineHome';
import { HomeChips, HOME_CHIP_ITEMS, HOME_CHIPS_VERTICAL_PAD, HomeChipItem, HomeChipsOffsetModel, StickyHomeChipsHost } from '../components/HomeChips';
import { FeedSectionPage } from '../components/FeedSectionPage';
import { PageHeader } from '../components/PageHeader';
import { DownloadsView } from '../components/DownloadsView';
import { MusicDownloads, MusicDownload, DownloadEnqueueSpec, DownloadResolvedUrl } from '../services/MusicDownloads';
import { CoverPalette, CoverColors, EMPTY_COVER_COLORS } from '../services/CoverPalette';
import { NativePlayer } from '../components/NativePlayer';
import { SongRow } from '../components/SongRow';
import { PlayerMoreSheet, PlayerAudioFxSheet, PlayerSleepTimerSheet } from '../components/PlayerMoreSheet';
import { AutoMixPlan, planAutoMix } from '../services/AutoMixPlanner';
import { AudioFxConfig, defaultAudioFxConfig, normalizeAudioFxConfig } from '../services/AudioFxPresets';
import { SMART_STAGE_MODE_ID, SmartStageCache, selectSmartStageMode } from '../services/SmartStageSelector';
import { EarMonitorService, EarMonitorMode, EarMonitorState } from '../services/EarMonitorService';
import {
  SoundfieldService,
  SoundfieldLyricsBundle,
  SoundfieldLyricItem,
  SoundfieldLyricWordItem,
  SoundfieldSnapshot,
  SoundfieldNodePatch,
  emptySoundfieldSnapshot,
} from '../services/SoundfieldService';
import {
  SoundfieldSheet,
  SoundfieldInviteDialog,
  soundfieldIsActive,
  soundfieldSummaryText,
} from '../components/SoundfieldSheet';
import { defaultShortcutBindings, normalizeShortcutBindings, formatKeyEventCombo } from '../services/KeyboardShortcuts';
import { ColorPickerSheet } from '../components/ColorPickerSheet';
import { BatchDownloadSheet } from '../components/BatchDownloadSheet';
import { BatchCollectSheet } from '../components/BatchCollectSheet';
import { PlaylistCoverSheet } from '../components/PlaylistCoverSheet';
import { EarMonitorSheet } from '../components/EarMonitorSheet';
import { CommentsPanel } from '../components/CommentsPanel';
import { CarConnectivity } from '../services/CarConnectivity';
import { MineRadioStage } from '../components/MineRadioStage';
import { AlignedSettings, AccountsPlatformChipsBar, ACCOUNTS_CHIPS_VERTICAL_PAD } from '../components/AlignedSettings';
import { LyricPreferences, lyricPreferences, lyricPrimary, lyricSecondary } from '../services/LyricPreferences';
import { NativeSettings } from '../components/NativeSettings';
import { LibraryView, LibraryPlatformChipsBar, LIBRARY_CHIPS_VERTICAL_PAD, LibraryTile, computeNextLibraryShape } from '../components/LibraryView';
import { LibraryDiySheet } from '../components/LibraryDiySheet';
import { LocalMusicView } from '../components/LocalMusicView';
import { LocalScanDialog, LocalScanItem } from '../components/LocalScanDialog';
import { SongOrderDialog } from '../components/SongOrderDialog';
import { PlaylistEditDialog } from '../components/PlaylistEditDialog';
import { SongListTools } from '../components/SongListTools';
import { orderSongList } from '../services/SongOrder';
import { LocalMusic, DownloadTrack } from '../services/LocalMusic';
import { SongListView } from '../components/SongListView';
import { AmbientBackdrop, CustomWallpaperLayer, normalizeBgMode } from '../components/AmbientBackdrop';
import { HandoffIsland } from '../components/HandoffIsland';
import { handoffNotice, handoffNoticeKey, handoffNotificationsAllowed, requestHandoffNotifications } from '../services/HandoffNotice';
import { INK, TEXT, MUTED, ACCENT, ON_ACCENT, platformName, devicePlatformName } from '../components/Theme';

// 应用装配与用户动作；可见界面全部原生。
interface PlaybackSnapshot { explicit?: boolean; song: Song; queue: Song[]; positionMs: number; playing: boolean; }
interface SongListInput { songs: Song[]; scroller: Scroller; playQueue?: Song[]; fromSearch?: boolean; preserveQueue?: boolean; }
interface PlatformOption { id: LxSearchSource; label: string; }
interface SongAssets { coverUrl: string; lyric: string; tlyric: string; romalrc: string; exactIdMatch?: boolean; }
interface SongPicture { url: string; }
interface SongMatchInput extends Song { matchSources: string[]; }
interface RaceUrlResult { url?: string; sourceId?: string; sourceName?: string; type?: string; switched?: boolean; switchedPlatform?: string; matchedSong?: Song; }
interface CloudPlaylistRef { platform: string; remoteId: string; }
@Entry
@Component
struct Index {
  @State private tab: string = '发现';
  @State private selectedAccountTab: string = 'hw';
  @State private wide: boolean = false;
  @State private statusInset: number = 28;
  @State private bottomInset: number = 16;
  @State private leftInset: number = 0;
  @State private rightInset: number = 0;
  @State private showSheet: boolean = false;
  @State private gripSupported: boolean = isGripSupportedDevice();
  @State private gripEnabled: boolean = false;
  @State private gripSide: GripSide = 'center';
  @State private miniExpanded: boolean = true;
  @State private searchOpen: boolean = false;
  private searchReturnToPlayer: boolean = false;
  private playlistReturnToPlayer: boolean = false;
  private playingFromSearch: boolean = false;
  private searchAddedPlaylistMap: Map<string, string> = new Map<string, string>();
  @State private searchMorph: number = 0;
  @State private searchPressed: boolean = false;
  @State private searchHistory: string[] = [];
  @State private searchHistoryManage: boolean = false;
  @State private searchHistorySelected: string[] = [];
  @State private homeFeed: HomeFeed | null = null;
  @State private homePlatform: string = 'wy';
  private homeFeedToken:number=0;
  private homeFeedCache:Map<string,HomeFeed>=new Map<string,HomeFeed>();
  private homeFeedRefreshing: boolean = false;
  // 首页爬取结果整表替换会重建整棵列表；滚动/二级页期间先挂起，空闲后再应用。
  private pendingHomeFeed: HomeFeed | null = null;
  private homeFeedApplyTimer: number = -1;
  private lastHomeScrollAt: number = 0;
  @State private discoveryCompact: boolean = false;
  // 首页快捷胶囊：吸顶显隐与当前板块高亮。
  @State private homeChipAnchor: string = 'banner';
  @State private hiddenHomeSections: string[] = [];
  @State private hiddenHomeSectionsJson: string = '[]';
  @State private homeChipsOffset: HomeChipsOffsetModel = new HomeChipsOffsetModel();
  @State private homeChipsDocked: boolean = false;
  private lastChipCompute: number = 0;
  private chipAnchorHoldUntil: number = 0;
  @State private openedFeedSourceId: string = '';
  @State private openedFeedLoading: boolean = false;
  // 底部播控/导航：true = 一栏（单个导航图标与播控并排），false = 两栏（播控在上、导航在下）。
  @State private dockCollapsed: boolean = false;
  private searchWasCompact: boolean = false;
  @State private landscape: boolean = false;
  // 横屏详情页沉浸：false 时只留背景动效与歌词，控件全部隐藏。
  @State @Watch('stageControlsVisibilityChanged') private stageControlsVisible: boolean = true;
  @State private stageControlsReveal: number = 1;
  private chipAnchorTimer: number = -1;
  private arrangedMemoKey: string = '';
  private arrangedMemoRef: Song[] | null = null;
  private arrangedMemoOut: Song[] = [];
  private arrangedRawMemoKey: string = '';
  private arrangedRawMemoRef: Song[] | null = null;
  private arrangedRawMemoOut: Song[] = [];
  // 全局收藏索引本身不触发 UI 刷新，底栏、随心听与转盘通过版本变化同步重绘。
  @State private likedStorageRev: number = 0;
  private displayFavMemoKey: string = '';
  private displayFavMemoOut: Song[] = [];
  private displayPlaylistsMemoKey: string = '';
  private displayPlaylistsMemoOut: MusicPlaylist[] = [];
  private twoFingerActive: boolean = false;
  private twoFingerStartY: number = -1;
  private twoFingerLastY: number = -1;
  private twoFingerStartDist: number = 0;
  private twoFingerLastDist: number = 0;
  private lastScrollOffset: number = -1;
  private scrollTravel: number = 0;
  private maxScrollSeen: number = 0;
  private homeAtBottom: boolean = false;
  private suppressScrollUntil: number = 0;
  private mainWindow: window.Window | null = null;
  private dockReady: boolean = false;
  @State private viewportHeight: number = 800;
  @StorageLink('lxliaForeground') @Watch('foregroundChanged') private foreground: boolean = true;
  @StorageLink('lxmineStageMemoryPressure') @Watch('releaseStageCache') private stageMemoryPressure: number = 0;
  @StorageLink('lxmineSystemColorMode') @Watch('systemThemeChanged') private systemColorMode: number = -1;
  @StorageLink('lxmine_deep_link') @Watch('deepLinkChanged') private deepLink: string = '';
  @StorageLink('lxmine_shared_playlist') @Watch('consumeSharedPlaylist') private sharedPlaylist: string = '';
  @State private keyword: string = '';
  @State private platform: LxSearchSource = 'all';
  @State private searchKind: string = 'music';
  @State private entities: CatalogueEntity[] = [];
  @State private huaweiStatus: HuaweiStatusSnapshot = {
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
  @State private huaweiFavoriteTracks: Song[] = [];
  @State private huaweiRecentTracks: Song[] = [];
  @State private huaweiFavoritePickerSong: Song | null = null;
  @State private huaweiCloudFavoriteHint: string = '';
  @State private accountsStatus: PlatformAccountsSnapshot = defaultPlatformAccountsSnapshot();
  @State private accountFavoriteTracks: Song[] = [];
  @State private accountRecentTracks: Song[] = [];
  @State private accountSyncingPlatform: string = '';
  @State private accountTargetPlatform: string = 'hw';
  @State private accountWebLoginOpen: boolean = false;
  @State private accountWebLoginSessionId: number = 0;
  @State private accountWebLoginUrl: string = '';
  @State private accountWebLoginRelogin: boolean = false;
  @State private libraryPlatformTab: string = 'lm';
  @State private createPlaylistTargetPlatform: string = 'lm';
  private accountWebController: webview.WebviewController = new webview.WebviewController();
  private accountWebPollTimer: number = -1;
  private accountWebCaptured: boolean = false;
  @State private openedEntity: CatalogueEntity | null = null;
  @State private entitySongs: Song[] = [];
  @State private results: Song[] = [];
  @State private loading: boolean = false;
  @State private hasMore: boolean = false;
  @State private selected: Song | null = null;
  @State @Watch('coverColorsChanged') private coverColors: CoverColors = EMPTY_COVER_COLORS;
  @State private queue: Song[] = [];
  @State private playing: boolean = false;
  @State private stageFadingOut: boolean = false;
  @State private playbackUrl: string = '';
  @State private viewportWidth: number = 400;
  @State private resolving: boolean = false;
  @State private positionMs: number = 0;
  @State @Watch('durationChanged') private duration: number = 0;
  @State private stageClockMs: number = 0;
  @State private playbackClock: PlaybackClockModel = new PlaybackClockModel();
  @State private queueOrderOpen: boolean = false;
  @State private moreAudioFxOpen: boolean = false;
  @State private moreSleepOpen: boolean = false;
  private returnSheetAfterSub: string = '';
  @State private lyrics: LyricLine[] = [];
  @State @Watch('playerVisibilityChanged') private showPlayer: boolean = false;
  @State private stageMounted: boolean = false;
  @State private mineStageMounted: boolean = false;
  @State private foliaStageMounted: boolean = false;
  @State private plainStageMounted: boolean = false;
  @State private mineStageReady: boolean = false;
  @State private foliaStageReady: boolean = false;
  @State private dynamicStageReady: boolean = false;
  @State private dynamicStageFailed: boolean = false;
  @State private lastMineStyle: string = 'mine-0';
  @State private lastFoliaStyle: string = 'folia-partita';
  private avoidAreaListening: boolean = false;
  private areaSettleTimer: number = -1;
  private stagePlaceholder: Song = { source: 'local', id: '', name: '', singer: '', albumName: '', albumId: '', durationMs: 0, qualitys: [], coverUrl: '' };
  private previousStyle: string = 'mine-0';
  @State private playerReveal: number = 0;
  @State @Watch('applyAppearance') private commentsOpen: boolean = false;
  @State private downloadsOpen: boolean = false;
  @State private downloadItems: MusicDownload[] = [];
  private adoptedDownloads: string = '';
  @State private playlists: MusicPlaylist[] = [];
  @State private openedPlaylist: MusicPlaylist | null = null;
  @State @Watch('feedSectionChanged') private feedSection: string = '';
  @State private feedSectionLoading: boolean = false;
  private feedOpening: boolean = false;
  @State private feedReveal: number = 0;
  @State private feedAnchorX: number = 0;
  @State private feedAnchorY: number = 0;
  @State private feedAnchorSize: number = 36;
  private feedCloseTimer: number = -1;
  private feedReadyAt: number = 0;
  private backGuardUntil: number = 0;
  @State private feedClosing: boolean = false;
  @State private sourcesReveal: number = 1;
  @State private sourcesClosing: boolean = false;
  private sourcesCloseTimer: number = -1;
  @State private settingsPanel: string = 'main';
  @State private lyricPrefs: LyricPreferences = lyricPreferences();
  @State private stageTranslations: LyricLine[] = [];
  private translatedLyrics: LyricLine[] = [];
  private romajiLyrics: LyricLine[] = [];
  @State recentSongs: Song[] = [];
  @State private localTracks: Song[] = [];
  @State private localMusicBusy: boolean = false;
  @State private scanOpen: boolean = false;
  @State private scanItems: LocalScanItem[] = [];
  @State private listSearchOpen: boolean = false;
  @State private listQuery: string = '';
  @State private librarySearchOpen: boolean = false;
  @State private libraryQuery: string = '';
  @State private pageFloatExpand: number = 0;
  @State private listSortMode: string = 'added';
  @State private manualOrder: string[] = [];
  @State private orderOpen: boolean = false;
  @State private orderSongs: Song[] = [];
  private localMusic: LocalMusic = new LocalMusic();
  private localScroller: Scroller = new Scroller();
  private libraryRestoreOffset: number = 0;
  private playlistReturnTab: string = '资料库';
  private playlistReturnFeed: string = '';
  private playlistReturnSearch: boolean = false;
  private playlistReturnFeedOffset: number = 0;
  private playlistReturnHomeOffset: number = 0;
  @State private sources: SyncSourcePayload[] = [];
  @State private sourcesOpen: boolean = false;
  @State private activeId: string = '';
  @State private sourceReady: boolean = false;
  @State private quality: string = '128k';
  @State private qualityPrefs: Record<string, string> = defaultQualityPrefs('128k');
  @State private hwQualityReset: number = 0;
  @State private qualityPrefsJson: string = JSON.stringify(defaultQualityPrefs('128k'));
  @State private libraryMosaicSeed: number = 0;
  @State private libraryViewMode: string = 'list';
  @State private libraryOrder: string[] = [];
  @State private libraryOrderJson: string = '[]';
  @State private libraryShapes: Record<string, string> = {};
  @State private libraryShapesJson: string = '{}';
  @State private libraryDiyOpen: boolean = false;
  @State private libraryLayoutMenuOpen: boolean = false;
  @State @Watch('visualStyleChanged') private styleName: string = 'mine-7';
  @State private resolvedStyleName: string = 'mine-7';
  @State private audioFx: AudioFxConfig = defaultAudioFxConfig();
  @State private autoMixEnabled: boolean = false;
  @State private autoMixPreview: string = '';
  @State private playPauseFadeEnabled: boolean = true;
  @State private stageResetCameraOnSong: boolean = true;
  private autoMixPlan: AutoMixPlan | null = null;
  private autoMixPreloadingKey: string = '';
  private autoMixPreloadToken: number = 0;
  private autoMixPreloadInFlight: boolean = false;
  private autoMixPreloadStartedAt: number = 0;
  private autoMixPreloadAttempts: number = 0;
  private autoMixPreloadRetryAt: number = 0;
  private autoMixFailedUrls: Map<string, string[]> = new Map();
  private autoMixNextLyricsCache: Map<string, LyricLine[]> = new Map();
  private autoMixNextLyricsPending: Set<string> = new Set();
  private autoMixPlanDurationMs: number = 0;
  private autoMixNextSong: Song | null = null;
  private autoMixPreloadedSourceId: string = '';
  private autoMixPreloadedSourceName: string = '';
  private autoMixPreloadedQuality: string = '';
  private autoMixShuffleForKey: string = '';
  private autoMixShuffleCandidate: Song | null = null;
  private autoMixTriggeredFor: string = '';
  @State private dislikedKeys: string[] = [];
  @State private blockedArtists: string[] = [];
  @State private blockedArtistsOpen: boolean = false;
  @State private pendingBlockArtists: string[] = [];
  @State private pendingBlockArtistOpen: boolean = false;
  @State private roamMode: boolean = false;
  @State private roamLoading: boolean = false;
  @State private roamReasonText: string = '';
  @State private roamIpodMode: boolean = false;
  @State private roamIpodLocked: boolean = false;
  private roamPool: Song[] = [];
  private roamHistory: Song[] = [];
  private roamSeenKeys: string[] = [];
  private roamReasons: Map<string, string> = new Map();
  private roamBatchSeed: number = 0;
  private roamToken: number = 0;
  private roamFetchPromise: Promise<void> | null = null;
  private roamAdvanceSeq: number = 0;
  private lastAdvanceAt: number = 0;
  private accountWebLoginOpenSeq: number = 0;
  private accountWebLoginOpenTimer: number = -1;
  private hwLoginStarting: boolean = false;
  private persistRunning: boolean = false;
  private persistDirty: boolean = false;
  private persistWaiters: Array<() => void> = [];
  private roamLastSong: Song | null = null;
  private roamLastPositionMs: number = 0;
  private roamLastReasonText: string = '';
  @State private sleepMode: string = 'off';
  @State private sleepEndAt: number = 0;
  @State private sleepFinishSong: boolean = false;
  @State private sleepPendingStop: boolean = false;
  @State private sleepRemainingText: string = '';
  private sleepTimerHandle: number = -1;
  private smartStageCache: SmartStageCache = { catalogSignature: '', choices: {} };
  private smartStageTimer: number = -1;
  @State private stageBgOpacity: number = 0.78;
  @State private stageBgMode: string = 'cover';
  @State private stageBgBlur: number = 0;
  @State private stageBgScale: number = 1.0;
  @State private stageBgImage: string = '';
  @State private pageBgOpacity: number = 0.35;
  @State private pageBgMode: string = 'cover';
  @State private pageBgBlur: number = 0;
  @State private pageBgScale: number = 1.0;
  @State private pageBgImage: string = '';
  @State @Watch('applyAppearance') private appearance: string = 'system';
  private readonly nativeExquisiteMaterial: boolean = isNativeExquisiteDevice();
  @State private boostImmersive: boolean = false;
  @State private bluetoothCarLyricsEnabled: boolean = false;
  @State private bluetoothCarLyricsMode: string = 'title';
  @State private bluetoothAudioConnected: boolean = false;
  @State private mode: string = '列表循环';
  @State private lyricOffset: number = 0;
  @State private devices: LanDevice[] = [];
  @State private trustedDevices: TrustedDevice[] = [];
  @State private trustCircleTransitive: boolean = true;
  private trustedMap: Map<string, TrustedDevice> = new Map();
  private soundfield: SoundfieldService = new SoundfieldService();
  @State private soundfieldState: SoundfieldSnapshot = emptySoundfieldSnapshot();
  @State private soundfieldCalibrating: boolean = false;
  @State private soundfieldCalStatus: string = '';
  private lastSoundfieldMetaAt: number = 0;
  private lastSoundfieldLyricsSig: string = '';
  private sfBarrierHoldActive: boolean = false;
  private sfBarrierCommitTimer: number = -1;
  private sfPeerSongKey: string = '';
  private sfPeerTickTimer: number = -1;
  private pendingVouches: PendingVouch[] = [];
  private vouchInFlight: Set<string> = new Set();
  private vouchBackoff: Map<string, number> = new Map();
  @State private deviceName: string = 'Harmony';
  @State private lanSsid: string = '';
  @State private lanLocalAddress: string = '';
  @State private lanAutoSync: boolean = false;
  @State private lanHandoffEnabled: boolean = true;
  @State private systemHandoff: boolean = false;
  @State private handoffNoticeBlocked: boolean = false;
  @State private handoffPicking: boolean = false;
  private handoffCandidates: LanDevice[] = [];
  @StorageProp('lxmine_handoff_expired') @Watch('onHandoffExpired') private expiredHandoff: number = 0;
  private onHandoffExpired(): void { this.notify('接续提示已过期，请查看当前在线设备'); }
  @State private lanHandoffPeers: LanDevice[] = [];
  @State private islandAlign: string = 'auto';
  @State private islandWidthDelta: number = 0;
  @State private islandHeightDelta: number = 0;
  @State private islandOffsetX: number = 0;
  @State private islandOffsetY: number = 0;
  @State private islandPreviewActive: boolean = false;
  @State private handoffIslandExpanded: boolean = false;
  @State private handoffFoldSignal: string = '';
  private handoffFoldSeq: number = 0;
  private handoffIslandActive: boolean = false;
  private stableStatusInset: number = 28;
  @State private cutoutTopLeft: number = 0;
  @State private cutoutTopTop: number = 0;
  @State private cutoutTopWidth: number = 0;
  @State private cutoutTopHeight: number = 0;
  private cutoutFetchSeq: number = 0;
  private cutoutExactMode: boolean = false;
  private handoffDismissed: Map<string, string> = new Map();
  private handoffClaimedGuard: Map<string, number> = new Map();
  private handoffAnnounceTimer: number = -1;
  private lastHandoffAnnounceAt: number = 0;
  private lastHandoffRev: number = 0;
  private lastHandoffStateSig: string = '';
  @State private allowLandscapeLocked: boolean = true;
  @State private mixWithOthers: boolean = false;
  @State private refreshAlgoDoubleTap: boolean = true;
  private algoRefreshSeed: number = 0;
  private homeFeedFetchedAt: number = 0;
  private homeFeedDayKey: number = 0;
  private habitDirtyEvents: number = 0;
  private lastLiveHomeReenrichAt: number = 0;
  private listenAccumMs: number = 0;
  private listenLastTickAt: number = 0;
  private listenTrackScrobbled: boolean = false;
  @State private editPlaylistOpen: boolean = false;
  @State private switchTargetSong: Song | null = null;
  @State private switchTargetScope: string = '';
  @State private platformSwitchOpen: boolean = false;
  @State private addToPlaylistOpen: boolean = false;
  @State private addToPlaylistTarget: Song | null = null;
  @State private addToPlaylistPlatform: string = '';
  @State private sourcesVisited: boolean = false;
  private autoSyncTimer: number = -1;
  private suppressAutoSyncUntil: number = 0;
  @State private carAvailable: boolean = false;
  @State private carConnected: boolean = false;
  @State private carDetail: string = '正在检测 HiCar…';
  @State private message: string = '';
  @State private error: string = '';
  @State private incoming: SyncIncoming | null = null;
  @State private applying: boolean = false;
  @State private sheet: string = '';
  @State private draft: string = '';
  @State private busy: boolean = false;
  @State private intro: boolean = false;
  @State private startupAnimation: boolean = false;
  @State private resumeOnStartup: boolean = false;
  @State private downloadSyncLyrics: boolean = false;
  @State private introOpacity: number = 1;
  @State private introScale: number = 0.93;
  private readonly tabs: string[] = ['发现', '资料库', '设置'];
  private readonly platforms: PlatformOption[] = [{ id: 'all', label: '聚合搜索' }, { id: 'tx', label: 'QQ 音乐' }, { id: 'wy', label: '网易云音乐' }, { id: 'kg', label: '酷狗音乐' }, { id: 'kw', label: '酷我音乐' }];
  private readonly searchSuggestions: string[] = ['华语流行', '周杰伦', '林俊杰', '邓紫棋', '陈奕迅', '薛之谦', '经典老歌', '纯音乐', '粤语', '轻音乐'];
  private controller: webview.WebviewController = new webview.WebviewController();
  private searchController: SearchController = new SearchController();
  private searchScroller: Scroller = new Scroller();
  private homeScroller: Scroller = new Scroller();
  private homeVisibleStart: number = 0;
  private homeVisibleEnd: number = 8;
  private blurStopsCacheKey: string = '';
  private blurStopsCache: Array<FractionStop> = [[1.0, 0.0], [0.82, 0.08], [0.26, 0.16], [0.0, 0.23]];
  private roamScroller: Scroller = new Scroller();
  private dockPanLastY: number = 0;
  private dockPanTravel: number = 0;
  private feedScroller: Scroller = new Scroller();
  private libraryScroller: Scroller = new Scroller();
  // 歌单详情单独一个 Scroller：和网格共用时，切换到详情会继承网格滚动偏移，
  // 列表头会被顶进状态栏。每次打开歌单重新 new 一个，保证从顶部开始。
  private playlistScroller: Scroller = new Scroller();
  private settingsScroller: Scroller = new Scroller();
  private settingsRestoreOffset: number = 0;
  private downloadsReturnTab: string = '资料库';
  @State private updateChecking: boolean = false;
  @State private updateDialogOpen: boolean = false;
  @State private updateInfo: AppUpdateInfo | null = null;
  @State private updateError: string = '';
  @State private updateDownloading: boolean = false;
  @State private updateProgress: UpdateProgress = { mirror: '', received: 0, total: 0, percent: 0 };
  @State private updateDownloadedPath: string = '';
  // 必须直接声明在 @Component 属性初始化器中，确保 ets-loader 正确改写 @Link 双向引用，彻底根治点击检测更新闪退。
  private updateDialogController: CustomDialogController = new CustomDialogController({
    builder: UpdateDialog({
      info: this.updateInfo,
      errorText: this.updateError,
      downloading: this.updateDownloading,
      progress: this.updateProgress,
      downloadedPath: this.updateDownloadedPath,
      onDismiss: () => this.dismissUpdateDialog(),
      onRetryCheck: () => { this.dismissUpdateDialog(); this.checkAppUpdate(false).catch(() => {}); },
      onStartDownload: () => { this.startUpdateHapDownload().catch(() => {}); },
      onCancelDownload: () => { cancelHarmonyUpdateDownload(); this.updateDownloading = false; },
      onSaveToLocation: () => { this.saveUpdateHapToLocation().catch(() => {}); },
      onOpenInvite: () => { this.openUpdateInviteLink().catch(() => {}); }
    }),
    alignment: DialogAlignment.Center,
    autoCancel: true,
    customStyle: false,
    systemMaterial: musicMenuMaterial(),
    onWillDismiss: (action: DismissDialogAction) => {
      if (this.updateDownloading) return;
      action.dismiss();
      this.updateDialogOpen = false;
    },
    cancel: () => {
      if (!this.updateDownloading) this.updateDialogOpen = false;
    }
  });
  @State private volume: number = 1.0;
  private preMuteVolume: number = 1.0;
  @State private desktopLyrics: boolean = false;
  @State private desktopLyricsLocked: boolean = false;
  @State private desktopLyricShowTranslation: boolean = true;
  @State private desktopLyricShowRomaji: boolean = true;
  @State private desktopLyricsScrollToken: number = 0;
  private matchedFromKey: string = '';
  @State private mobileDesktopLyrics: boolean = false;
  @State private mobileDesktopLyricsLocked: boolean = false;
  @State private mobileDesktopLyricsSupported: boolean = false;
  @State private desktopLyricSize: number = 1.0;
  @State private desktopLyricLines: number = 3;
  @State private desktopLyricColorMode: string = 'cover-gradient';
  @State private desktopLyricColor: string = '#7DD3FC';
  @State private desktopLyricColor2: string = '#A5B4FC';
  @State private wallpaperMode: boolean = false;
  @State private wallpaperBgOpacity: number = 0.42;
  @State private wallpaperOverallOpacity: number = 0.95;
  private desktopLyricBounds: DesktopLyricBounds | null = null;
  @State private pcImmersiveHovered: boolean = false;
  @State private spatialSystemActive: boolean = false;
  @State private earMonitorState: EarMonitorState = { mode: 'off', micVolume: 1.0, vocalVolume: 1.0, active: false, statusText: '未开启' };
  @State private colorPickerTarget: string = '';
  @State private colorPickerOpen: boolean = false;
  @State private batchDownloadSongs: Song[] | null = null;
  @State private batchDownloadOpen: boolean = false;
  @State private batchCollectSongs: Song[] | null = null;
  @State private batchCollectTitle: string = '批量收藏歌曲';
  @State private batchCollectOpen: boolean = false;
  private upNextKeys: string[] = [];
  private shuffleBagKeys: string[] = [];
  private shufflePlayedKeys: Set<string> = new Set<string>();
  private shuffleHistoryKeys: string[] = [];
  private shuffleQueueSig: string = '';
  @State private coverPickerPlaylist: MusicPlaylist | null = null;
  @State private coverPickerOpen: boolean = false;
  @State private shortcutsEnabled: boolean = true;
  @State private shortcuts: Record<string, string> = defaultShortcutBindings();
  private earMonitor: EarMonitorService = new EarMonitorService();
  private restoringSettings: boolean = false;
  private preResolveKey: string = '';
  private lastDownloadUiAt: number = 0;
  @StorageProp('lxmine_pc_lyric_cmd') @Watch('onPcLyricCmd') private pcLyricCmd: string = '';
  private pcWindow: HarmonyPcWindowService = new HarmonyPcWindowService();
  private lastPcLyricPushAt: number = 0;
  private queueScroller: Scroller = new Scroller();
  private host: LxHost = new LxHost();
  private player: PlayerService = new PlayerService();
  private car: CarConnectivity = new CarConnectivity();
  private foldListener = (status: display.FoldStatus): void => {
    console.info(`[Fold] status=${status}`);
    this.configureWindow();
    this.introTimers.push(setTimeout(() => this.prewarmStages(), 350));
  };
  private downloads: MusicDownloads = new MusicDownloads();
  private downloadDirPath: string = '';
  private coverPalette: CoverPalette = new CoverPalette();
  private discovery: LanDiscovery | null = null;
  private syncServer: LanSyncServer = new LanSyncServer();
  private autoSyncReconcileTimer: number = -1;
  private autoSyncInFlight: Set<string> = new Set();
  private autoSyncExchanged: Map<string, string> = new Map();
  private autoSyncBackoff: Map<string, number> = new Map();
  private lastAutoSyncToastAt: number = 0;
  private shareService: ShareService = new ShareService();
  private grip: GripService = new GripService();
  private promptedIncoming: string = '';
  private deviceId: string = '';
  private settings: Record<string, Object> = {};
  private hostReady: boolean = false;
  private storeReady: boolean = false;
  private disposed: boolean = false;
  private pendingPlayback: PlaybackSnapshot | null = null;
  // 鸿蒙应用接续：EntryAbility.onContinue 产出快照，接收侧经 want.parameters 回灌。
  // explicit=true：无视"启动时继续播放"设置，接续即按原进度播放。
  @StorageProp('lxmine_continue_playback') @Watch('onContinuationArrived') private continuationWant: string = '';
  private continuationConsumed: string = '';
  private onContinuationArrived(): void {
    this.consumeContinuation(this.continuationWant);
  }
  private consumeContinuation(json: string): void {
    if (typeof json !== 'string' || !json || this.continuationConsumed === json) return;
    this.continuationConsumed = json;
    try {
      const saved = JSON.parse(json) as PlaybackSnapshot;
      if (saved.song && typeof saved.song.id === 'string' && typeof saved.song.name === 'string' && Array.isArray(saved.queue) && Number.isFinite(saved.positionMs)) {
        saved.explicit = true;
        this.pendingPlayback = saved; this.selected = saved.song; this.queue = saved.queue; this.shareService.setSong(saved.song);
        this.positionMs = Math.max(0, saved.positionMs); this.livePositionMs = this.positionMs; this.playbackClock.positionMs = this.positionMs; this.stageClockMs = this.positionMs; this.duration = saved.song.durationMs;
        this.restorePlaybackIfReady();
      }
    } catch (_) {}
  }
  private lastPlaybackSave: number = 0;
  private lastPlaybackDiskSave: number = 0;
  private lastPositionUiAt: number = 0;
  private livePositionMs: number = 0;
  private snapshotSong: Song | null = null;
  private snapshotQueue: Song[] | null = null;
  private snapshotSongJson: string = '';
  private snapshotQueueJson: string = '';
  private lastContinuationAt: number = 0;
  private lastForeground: boolean = true;
  private searchToken: number = 0;
  // 搜索进度回调节流：searchAllLx 每页/每平台都会带全量数组回调，
  // 整表替换 @State 会让滚动期整列表反复重建而严重掉帧，600ms 内的中间帧跳过。
  private searchProgressAt: number = 0;
  private playToken: number = 0;
  private lyricActiveToken: number = 0;
  private previewRetryKey: string = '';
  private previewRetryCount: number = 0;
  private previewBadUrls: string[] = [];
  private previewBadSourceIds: string[] = [];
  @State private currentResolvedSourceId: string = '';
  @State private currentResolvedSourceName: string = '';
  @State private currentActualQuality: string = '';
  private desiredPlayDuringSwitch: boolean = false;
  private previewRecovering: boolean = false;
  private consecutiveAutoSkipCount: number = 0;
  private consecutiveMismatchSkips: number = 0;
  private lastStageSyncAt: number = 0;
  private lastStageSyncPos: number = 0;
  private syncTimelineStageDark(): void {
    const eff = this.effectiveStyleName();
    this.playbackClock.dockDark = !this.stageLight();
    this.playbackClock.stageDark = !this.stageLight() || (eff !== 'off' && !eff.startsWith('folia-') && !this.dynamicStageFailed);
  }
  private coverColorsChanged(): void {
    this.playbackClock.colorFirst = this.coverColors.first;
    this.playbackClock.colorLast = this.coverColors.last;
    this.syncTimelineStageDark();
  }
  private durationChanged(): void {
    this.playbackClock.duration = this.duration;
  }
  private expectedTrackDurationMs(song: Song | null): number {
    const metaDur = song?.durationMs ?? 0;
    if (metaDur >= 45000) return metaDur;
    const lastLyricMs = this.lyrics.length ? this.lyrics[this.lyrics.length - 1].timeMs : 0;
    const lyricFloor = lastLyricMs > 0 ? lastLyricMs + 8000 : 0;
    return Math.max(metaDur, lyricFloor);
  }
  private classifyStreamDurationMismatch(song: Song | null, rawMs: number): string {
    if (!song || song.source === 'local' || this.downloads.offline(song)) return 'ok';
    if (rawMs <= 3000) return 'ok';
    const expectedMs = this.expectedTrackDurationMs(song);
    if (expectedMs >= 45000 && rawMs <= 72000 && rawMs < expectedMs * 0.58) {
      return 'preview';
    }
    const metaDur = song.durationMs ?? 0;
    if (metaDur >= 45000 && Math.abs(rawMs - metaDur) > 15000) {
      return 'wrong';
    }
    return 'ok';
  }
  private handleMismatchExhausted(mismatch: string, token: number): void {
    if (token !== this.playToken || this.disposed) return;
    const canAutoNext = this.mode !== '单曲循环' &&
      (this.roamMode || this.queue.length > 1) &&
      this.consecutiveMismatchSkips < 5;
    if (canAutoNext) {
      this.consecutiveMismatchSkips++;
      this.player.keepPlayingDuringSwitch();
      this.player.pauseForSwitch().catch(() => {});
      this.notify(
        mismatch === 'wrong'
          ? '当前歌曲音源曲目不符，已自动切换下一首'
          : '当前歌曲暂无完整音源，已自动切换下一首',
        2600
      );
      setTimeout(() => {
        if (token === this.playToken && !this.disposed) {
          this.advance(1, false, true);
        }
      }, 260);
      return;
    }
    this.playing = false;
    this.resolving = false;
    this.player.pause(false).catch(() => {});
    this.notify(
      mismatch === 'wrong'
        ? '检测到音源返回曲目与原曲不符，已拦截，请切换音源或平台'
        : '检测到试听片段且暂无可用完整音源，已停止',
      3200
    );
  }
  private recoverVipPreviewOrShortStream(resumeAtMs: number, reason: string = 'preview', onExhausted?: () => void): boolean {
    const cur = this.selected;
    if (!cur || cur.source === 'local' || this.downloads.offline(cur) || this.previewRecovering || this.previewRetryCount >= 3) {
      return false;
    }
    this.previewRecovering = true;
    this.previewRetryKey = songKey(cur);
    if (this.playbackUrl && !this.previewBadUrls.includes(this.playbackUrl)) {
      this.previewBadUrls.push(this.playbackUrl);
    }
    if (this.currentResolvedSourceId && !this.previewBadSourceIds.includes(this.currentResolvedSourceId)) {
      this.previewBadSourceIds.push(this.currentResolvedSourceId);
    }
    const retryToken = this.playToken;
    const safeResume = reason === 'wrong' ? 0 : Math.max(0, Math.round(resumeAtMs));
    const notifyLabel = reason === 'wrong'
      ? '检测到曲目不符，正在自动切换匹配音源…'
      : '检测到试听片段，正在自动切换完整音源…';
    if (this.previewRetryCount === 0) {
      this.notify(notifyLabel, 2000);
    }
    const runAttempts = async (): Promise<void> => {
      while (this.previewRetryCount < 3) {
        if (retryToken !== this.playToken || this.disposed) return;
        const attempt = this.previewRetryCount++;
        const hasOtherSource = this.sources.some((s: SyncSourcePayload) => Boolean(s.id) && !this.previewBadSourceIds.includes(s.id ?? ''));
        if (attempt === 0 && !hasOtherSource) continue;
        const preferCross = attempt >= 1;
        const excludeIds = attempt === 0
          ? this.previewBadSourceIds.slice()
          : (attempt >= 2 ? this.previewBadSourceIds.slice() : []);
        const excludeUrls = this.previewBadUrls.slice();
        try {
          const hit = await this.raceAllSourcesForSong(cur, excludeIds, true, true, preferCross, excludeUrls);
          if (retryToken !== this.playToken || this.disposed) return;
          const nextUrl = hit.url ?? '';
          if (!nextUrl || this.previewBadUrls.includes(nextUrl)) continue;
          if (hit.sourceId && !hit.sourceId.startsWith('account:') && hit.sourceId !== this.activeId) {
            this.activeId = hit.sourceId;
            this.save();
          }
          this.playbackUrl = nextUrl;
          this.currentResolvedSourceId = hit.sourceId ?? '';
          this.currentResolvedSourceName = hit.sourceName ?? '';
          this.currentActualQuality = hit.type ?? '';
          this.previewRecovering = false;
          const nextIntent = this.player.beginSwitch(true);
          await this.player.playUrl(nextUrl, cur, safeResume, true, nextIntent);
          return;
        } catch (_) {}
      }
      if (retryToken !== this.playToken || this.disposed) return;
      this.previewRecovering = false;
      onExhausted?.();
    };
    runAttempts().catch(() => {
      if (retryToken !== this.playToken || this.disposed) return;
      this.previewRecovering = false;
      onExhausted?.();
    });
    return true;
  }

  private async checkAppUpdate(silent: boolean = false): Promise<void> {
    if (isStoreEdition() || this.updateChecking || this.disposed) return;
    this.updateChecking = true;
    if (!silent) this.updateError = '';
    try {
      const info = await checkHarmonyUpdate();
      if (this.disposed) return;
      this.updateInfo = info;
      this.updateError = '';
      this.updateDownloadedPath = '';
      if (info.hasUpdate || !silent) {
        this.openUpdateDialog();
      }
    } catch (error) {
      if (!silent && !this.disposed) {
        this.updateInfo = null;
        this.updateError = (error as Error).message || '无法连接更新服务器';
        this.openUpdateDialog();
      }
    } finally {
      this.updateChecking = false;
    }
  }

  private async startUpdateHapDownload(): Promise<void> {
    if (isStoreEdition()) return;
    const asset = this.updateInfo?.asset;
    if (!asset || this.updateDownloading) return;
    this.updateDownloading = true;
    this.updateError = '';
    this.updateProgress = { mirror: '', received: 0, total: asset.size, percent: 0 };
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      const path = await downloadHapToCache(ctx, asset, (p: UpdateProgress) => {
        this.updateProgress = p;
      });
      this.updateDownloadedPath = path;
      this.updateDownloading = false;
      await this.saveUpdateHapToLocation();
    } catch (error) {
      this.updateDownloading = false;
      const msg = (error as Error).message || '下载失败，请稍后重试';
      if (msg !== '已取消下载') this.updateError = msg;
    }
  }

  private async saveUpdateHapToLocation(): Promise<void> {
    if (isStoreEdition()) return;
    const cached = this.updateDownloadedPath;
    const asset = this.updateInfo?.asset;
    if (!cached || !asset) return;
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      const saved = await saveCachedHapToUserLocation(ctx, cached, asset.name);
      if (saved) {
        this.closeUpdateDialog();
        this.notify(`已保存 ${asset.name} 到指定位置`, 3200);
      }
    } catch (error) {
      this.updateError = `保存失败：${(error as Error).message}`;
    }
  }

  private async openUpdateInviteLink(): Promise<void> {
    if (isStoreEdition()) return;
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      await openAppGalleryInviteTest(ctx, this.updateInfo?.releaseUrl);
      this.closeUpdateDialog();
    } catch (error) {
      this.updateError = `无法打开应用市场邀测链接：${(error as Error).message}`;
    }
  }

  private openColorPicker(target: string): void {
    this.colorPickerTarget = target;
    this.colorPickerOpen = true;
  }

  private closeColorPicker(): void {
    this.colorPickerOpen = false;
  }

  private closeBatchDownload(): void {
    this.batchDownloadOpen = false;
  }

  private closeBatchCollect(): void {
    this.batchCollectOpen = false;
  }

  private openCoverPicker(playlist: MusicPlaylist): void {
    this.coverPickerPlaylist = playlist;
    this.coverPickerOpen = true;
  }

  private closeCoverPicker(): void {
    this.coverPickerOpen = false;
  }

  private closePlatformSwitch(returnParent: boolean = false): void {
    this.platformSwitchOpen = false;
    if (returnParent) this.maybeReturnToParentSheet();
  }

  private closeAddToPlaylist(returnParent: boolean = false): void {
    this.addToPlaylistOpen = false;
    this.addToPlaylistPlatform = '';
    if (returnParent) this.maybeReturnToParentSheet();
  }

  private openUpdateDialog(): void {
    if (isStoreEdition() || this.disposed) return;
    this.updateDialogOpen = true;
    try { this.updateDialogController.open(); } catch (_) {}
  }

  private closeUpdateDialog(): void {
    this.updateDialogOpen = false;
    try { this.updateDialogController.close(); } catch (_) {}
  }

  private dismissUpdateDialog(): void {
    cancelHarmonyUpdateDownload();
    this.updateDownloading = false;
    this.closeUpdateDialog();
  }

  private onPcLyricCmd(): void {
    const cmd = this.pcLyricCmd;
    if (!cmd) return;
    if (cmd.startsWith('close:')) {
      this.applyHarmonyPcDesktopLyrics(false);
    } else if (cmd.startsWith('lock:')) {
      const locked = cmd.startsWith('lock:1:');
      this.applyHarmonyPcDesktopLyricsLocked(locked);
    } else if (cmd.startsWith('prev:')) {
      this.advance(-1);
    } else if (cmd.startsWith('toggle:')) {
      this.toggle();
    } else if (cmd.startsWith('next:')) {
      this.advance(1);
    } else if (cmd.startsWith('show_app:')) {
      this.pcWindow.focusMainWindow().catch(() => {});
    } else if (cmd.startsWith('open_lyrics_settings:')) {
      this.pcWindow.focusMainWindow().catch(() => {});
      this.showSheet = false;
      this.returnSheetAfterSub = '';
      this.moreAudioFxOpen = false;
      this.moreSleepOpen = false;
      this.queueOrderOpen = false;
      this.platformSwitchOpen = false;
      this.addToPlaylistOpen = false;
      this.addToPlaylistPlatform = '';
      this.commentsOpen = false;
      this.showPlayer = false;
      this.sourcesOpen = false;
      this.downloadsOpen = false;
      this.searchOpen = false;
      this.tab = '设置';
      this.openSettingsPanel('lyrics');
      this.desktopLyricsScrollToken++;
    } else if (cmd.startsWith('wallpaper_exit:')) {
      this.toggleHarmonyPcWallpaper(false);
    }
  }

  private applyHarmonyPcDesktopLyrics(enabled: boolean): void {
    this.desktopLyrics = enabled;
    this.save();
    this.pcWindow.setDesktopLyrics(enabled, this.desktopLyricsLocked, this.desktopLyricBounds, this.desktopLyricLines).catch(() => {});
    if (enabled) this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true);
  }

  private applyHarmonyPcDesktopLyricsLocked(locked: boolean): void {
    this.desktopLyricsLocked = locked;
    this.save();
    this.pcWindow.setDesktopLyricsLocked(locked).catch(() => {});
    if (this.desktopLyrics) this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true);
  }

  private applyMobileDesktopLyrics(enabled: boolean): void {
    if (isHarmonyPc()) return;
    this.mobileDesktopLyrics = enabled;
    this.save();
    this.player.setSystemDesktopLyrics(enabled, this.mobileDesktopLyricsLocked).then((ok: boolean) => {
      if (this.disposed) return;
      if (!ok && enabled) {
        this.mobileDesktopLyrics = false;
        this.save();
        this.notify('当前系统暂不支持桌面歌词', 2400);
      } else if (ok) {
        this.notify(enabled ? '桌面歌词已开启（切至桌面即可查看）' : '桌面歌词已关闭', 1800);
      }
    }).catch(() => {});
  }

  private applyMobileDesktopLyricsLocked(locked: boolean): void {
    if (isHarmonyPc()) return;
    this.mobileDesktopLyricsLocked = locked;
    this.save();
    this.player.setSystemDesktopLyricsLocked(locked).catch(() => {});
    this.notify(locked ? '已锁定桌面歌词位置' : '已解锁桌面歌词', 1600);
  }

  private buildDesktopLyricLines(activeIdx: number, count: number, auxCount: number = 0): DesktopLyricDisplayLine[] {
    if (!this.lyrics.length) return [];
    const total = Math.max(1, Math.min(5, Math.round(count || 3)));
    const active = Math.max(0, Math.min(this.lyrics.length - 1, activeIdx));
    const remaining = Math.max(0, total - 1 - Math.max(0, auxCount));
    const before = Math.floor(remaining / 2);
    const after = remaining - before;
    const start = Math.max(0, active - before);
    const end = Math.min(this.lyrics.length, active + after + 1);
    const out: DesktopLyricDisplayLine[] = [];
    for (let i = start; i < end; i += 1) {
      out.push({ text: this.lyrics[i]?.text || '', active: i === active });
    }
    return out;
  }

  private buildDesktopLyricWordSpans(line: LyricLine | undefined, nextLine: LyricLine | undefined, adjMs: number): DesktopLyricWordSpan[] {
    if (!line || !line.words || line.words.length <= 1) return [];
    const words: LyricWord[] = line.words;
    const spans: DesktopLyricWordSpan[] = [];
    for (let i = 0; i < words.length; i += 1) {
      const w = words[i];
      const txt = w.text || '';
      if (!txt) continue;
      const start = w.timeMs;
      const fallbackEnd = i + 1 < words.length
        ? words[i + 1].timeMs
        : (nextLine && nextLine.timeMs > start ? nextLine.timeMs : start + 420);
      const dur = w.durationMs > 0 ? Math.max(20, w.durationMs) : Math.max(20, fallbackEnd - start);
      const end = start + dur;
      if (adjMs >= end) {
        spans.push({ text: txt, state: 2 });
      } else if (adjMs <= start) {
        spans.push({ text: txt, state: 0 });
      } else {
        const frac = Math.max(0, Math.min(1, (adjMs - start) / dur));
        if (txt.length > 1) {
          const split = Math.max(0, Math.min(txt.length, Math.floor(frac * txt.length)));
          if (split > 0) spans.push({ text: txt.slice(0, split), state: 2 });
          if (split < txt.length) {
            spans.push({ text: txt.slice(split, split + 1), state: 1 });
            if (split + 1 < txt.length) spans.push({ text: txt.slice(split + 1), state: 0 });
          }
        } else {
          spans.push({ text: txt, state: frac >= 0.45 ? 2 : 1 });
        }
      }
    }
    return spans;
  }

  private computeDesktopLyricProgress(line: LyricLine | undefined, nextLine: LyricLine | undefined, adjMs: number): number {
    if (!line) return 0;
    const words = line.words || [];
    if (words.length > 1) {
      let totalChars = 0;
      for (let i = 0; i < words.length; i += 1) totalChars += Math.max(1, (words[i].text || '').length);
      if (totalChars <= 0) return 0;
      let doneChars = 0;
      for (let i = 0; i < words.length; i += 1) {
        const w = words[i];
        const len = Math.max(1, (w.text || '').length);
        const start = w.timeMs;
        const fallbackEnd = i + 1 < words.length
          ? words[i + 1].timeMs
          : (nextLine && nextLine.timeMs > start ? nextLine.timeMs : start + 420);
        const dur = w.durationMs > 0 ? Math.max(20, w.durationMs) : Math.max(20, fallbackEnd - start);
        if (adjMs >= start + dur) doneChars += len;
        else if (adjMs > start) doneChars += len * Math.max(0, Math.min(1, (adjMs - start) / dur));
      }
      return Math.max(0, Math.min(1, doneChars / totalChars));
    }
    const start = line.timeMs;
    const end = nextLine && nextLine.timeMs > start ? nextLine.timeMs : start + 4200;
    return Math.max(0, Math.min(1, (adjMs - start) / Math.max(200, end - start)));
  }

  private findAlignedAuxLine(auxList: LyricLine[], targetMs: number, toleranceMs: number = 650): string {
    if (!auxList.length) return '';
    let best = '';
    let bestDiff = toleranceMs + 1;
    for (let i = 0; i < auxList.length; i += 1) {
      const item = auxList[i];
      const text = (item.text || '').trim();
      if (!text || /^[\/\\\-—–_~·•\s]+$/.test(text)) continue;
      const diff = Math.abs(item.timeMs - targetMs);
      if (diff < bestDiff) {
        bestDiff = diff;
        best = text;
        if (diff === 0) break;
      }
    }
    return best;
  }

  private pushSessionLyrics(): void {
    const alignedTrans = this.desktopLyricShowTranslation ? alignAuxLyricsToMain(this.lyrics, this.translatedLyrics) : [];
    const alignedRoma = this.desktopLyricShowRomaji ? alignAuxLyricsToMain(this.lyrics, this.romajiLyrics) : [];
    const sessionLines: SessionLyricLine[] = this.lyrics.map((line: LyricLine) => {
      const aux: string[] = [];
      if (this.desktopLyricShowTranslation) {
        const t = this.findAlignedAuxLine(alignedTrans, line.timeMs, 650);
        if (t) aux.push(t);
      }
      if (this.desktopLyricShowRomaji) {
        const r = this.findAlignedAuxLine(alignedRoma, line.timeMs, 650);
        if (r && !aux.includes(r)) aux.push(r);
      }
      return aux.length > 0
        ? ({ timeMs: line.timeMs, text: line.text, auxLines: aux } as SessionLyricLine)
        : ({ timeMs: line.timeMs, text: line.text } as SessionLyricLine);
    });
    this.player.setLyricData(sessionLines, this.lyricOffset);
  }

  private desktopLyricPrimaryColor(): string {
    return this.desktopLyricColorMode.startsWith('custom') ? this.desktopLyricColor : this.coverColors.first;
  }

  private desktopLyricSecondaryColor(): string {
    if (!this.desktopLyricColorMode.endsWith('gradient')) return this.desktopLyricPrimaryColor();
    return this.desktopLyricColorMode.startsWith('custom') ? this.desktopLyricColor2 : this.coverColors.last;
  }

  private applyVolume(value: number, showToast: boolean = false): void {
    const clamped = Math.max(0, Math.min(1, Math.round(value * 100) / 100));
    this.volume = clamped;
    if (clamped > 0.01) this.preMuteVolume = clamped;
    this.player.setVolume(clamped);
    this.scheduleSave();
    if (showToast) {
      this.notify(clamped <= 0 ? '已静音' : `音量：${Math.round(clamped * 100)}%`, 1100);
    }
  }

  private toggleMute(): void {
    if (this.volume > 0.01) {
      this.preMuteVolume = this.volume;
      this.applyVolume(0, true);
    } else {
      this.applyVolume(this.preMuteVolume > 0.05 ? this.preMuteVolume : 0.8, true);
    }
  }

  private activeQualityBucket(songOverride?: Song | null): string {
    const song = songOverride !== undefined ? songOverride : this.selected;
    const resolvedId = (this.currentResolvedSourceId || '').trim().toLowerCase();
    if (songOverride === undefined && resolvedId.length > 0) {
      if (resolvedId.startsWith('account:')) return normalizeQualityBucket(resolvedId);
      return 'lx';
    }
    if (song && this.accountsStatus.settings.accountVipPriority) {
      const b = normalizeQualityBucket(song.source ?? '');
      if (b === 'hw' && this.huaweiStatus.loggedIn) return 'hw';
      if (b === 'wy' && this.accountsStatus.wy.loggedIn) return 'wy';
      if (b === 'tx' && this.accountsStatus.tx.loggedIn) return 'tx';
      if (b === 'kg' && this.accountsStatus.kg.loggedIn) return 'kg';
      if (b === 'kw' && this.accountsStatus.kw.loggedIn) return 'kw';
    }
    return 'lx';
  }

  private entitlementTierForBucket(bucket: string): number {
    const b = normalizeQualityBucket(bucket);
    if (b === 'lx') return 3;
    if (b === 'hw') {
      if (!this.huaweiStatus.loggedIn) return 0;
      const m = this.huaweiStatus.membership;
      if (!m || !m.isVip || (m.expireMs > 0 && m.expireMs <= Date.now())) return 0;
      if (m.isSuperDiamond === true || (m.tier ?? 0) >= 3) return 3;
      if (m.isSvip === true || (m.tier ?? 0) >= 2) return 2;
      if (m.isVip === true || (m.tier ?? 0) >= 1) return 1;
      return 0;
    }
    const rec: PlatformAccountRecord | null = b === 'tx'
      ? this.accountsStatus.tx
      : (b === 'wy'
        ? this.accountsStatus.wy
        : (b === 'kg' ? this.accountsStatus.kg : (b === 'kw' ? this.accountsStatus.kw : null)));
    if (!rec || !isAccountEntitledVip(rec)) return 0;
    if (rec.isSvip) return 2;
    if (rec.isVip) return 1;
    return 0;
  }

  private effectiveQualityForSong(song?: Song | null): string {
    const bucket = this.activeQualityBucket(song);
    const raw = qualityValueForBucket(this.qualityPrefs, bucket, this.quality);
    return clampQualityForTier(bucket, raw, this.entitlementTierForBucket(bucket), '128k');
  }

  private refreshingQuality: Set<string> = new Set<string>();

  private async refreshQualityOptions(bucket: string): Promise<void> {
    if (this.refreshingQuality.has(bucket)) return;
    this.refreshingQuality.add(bucket);
    try {
      if (bucket === 'lx') {
        const song = this.selected;
        if (!song || song.source === 'local' || !this.sourceReady) {
          this.notify('当前没有可查询的在线音源'); return;
        }
        const supported = qualityOptionsForBucket('lx').filter((o: QualityOptionItem) =>
          this.host.quality(song.source ?? 'kw', o.value) === o.value);
        this.notify('当前音源支持 ' + supported.map((o: QualityOptionItem) => o.shortLabel).join('、'), 2400);
        return;
      }
      if (bucket === 'hw') {
        if (!this.huaweiStatus.loggedIn) { this.notify('此版本未安装华为音乐接入模块'); return; }
        await huaweiMusic.refreshMembership();
        if (this.disposed) return;
        this.refreshHuaweiState();
      } else {
        const rec = await platformAccounts.refreshAccount(bucket);
        if (this.disposed) return;
        this.refreshAccountsState();
        if (!rec.loggedIn) { this.notify('请先登录' + platformDisplayName(bucket)); return; }
        if (rec.lastError || !rec.membershipVerified) { this.notify('会员权益未能核实，请稍后重试'); return; }
      }
      const opts = qualityOptionsForBucket(bucket, this.entitlementTierForBucket(bucket));
      this.notify(qualityBucketLabel(bucket) + '音质已刷新 · ' + opts.map((o: QualityOptionItem) => o.shortLabel).join('、'), 2500);
    } catch (_) {
      if (!this.disposed) this.notify('音质刷新失败，请检查登录状态和网络后重试');
    } finally {
      this.refreshingQuality.delete(bucket);
    }
  }

  private setPlaybackFx(value: AudioFxConfig): void {
    const resetHw = this.qualityPrefs['hw'] === 'spatial' && (value.spatial || value.spatialMode !== 'off');
    if (resetHw) this.applyQuality('flac', false, 'hw');
    this.audioFx = value;
    this.player.setAudioEffect(value);
    this.scheduleSave();
    if (resetHw) this.notify('已关闭华为空间音频，恢复默认音质');
  }

  private checkSpatialRoute(): void {
    if (this.qualityPrefs['hw'] !== 'spatial' || this.player.canUseHuaweiSpatial()) return;
    this.applyQuality('flac', false, 'hw');
    this.notify('当前输出不支持华为空间音频，已恢复默认音质');
  }

  private applyQuality(value: string, showToast: boolean = false, bucketOverride?: string): void {
    const bucket = normalizeQualityBucket(bucketOverride ?? this.activeQualityBucket());
    const maxTier = this.entitlementTierForBucket(bucket);
    const normVal = clampQualityForTier(bucket, value, maxTier, '128k');
    if (bucket === 'hw' && value === 'spatial') {
      if (normVal !== 'spatial' || !this.player.canUseHuaweiSpatial()) {
        // ArkUI Select commits its label before onSelect. Rebind just the rejected selector.
        this.hwQualityReset++;
        if (normVal !== 'spatial') { this.notify('请先刷新华为音乐超钻会员权益'); return; }
        this.checkSpatialRoute();
        this.notify('请佩戴指定耳机，并开启系统空间音频');
        return;
      }
      const original = defaultAudioFxConfig();
      original.spatialMode = 'off';
      original.customBands = this.audioFx.customBands.slice();
      this.setPlaybackFx(original);
    }
    const nextPrefs = normalizeQualityPrefsMap(this.qualityPrefs, this.quality);
    const prevEffective = clampQualityForTier(bucket, nextPrefs[bucket] ?? this.quality, maxTier, '128k');
    const changed = prevEffective !== normVal || nextPrefs[bucket] !== normVal;
    nextPrefs[bucket] = normVal;
    this.qualityPrefs = nextPrefs;
    this.qualityPrefsJson = JSON.stringify(nextPrefs);
    if (bucket === 'lx') this.quality = normVal;
    this.save();
    const label = qualityLabelForBucket(bucket, normVal);
    const bLabel = qualityBucketLabel(bucket);
    const curBucket = this.activeQualityBucket();
    const actualNorm = this.currentActualQuality
      ? normalizeQualityForBucket(curBucket, this.currentActualQuality, '')
      : '';
    const needsReload = Boolean(
      this.selected &&
      this.selected.source !== 'local' &&
      bucket === curBucket &&
      (changed || (actualNorm && actualNorm !== normVal) || Boolean(this.downloads.offline(this.selected)))
    );
    if (needsReload && this.selected) {
      if (showToast) this.notify(`正在切换${bLabel}音质至 ${label}…`, 1400);
      const resumeMs = Math.max(0, this.livePositionMs);
      const q = this.queue.length ? this.queue : [this.selected];
      const wantPlay = this.playing || this.desiredPlayDuringSwitch;
      this.desiredPlayDuringSwitch = wantPlay;
      this.autoMixPreloadToken++;
      this.autoMixPreloadInFlight = false;
      this.autoMixPreloadedSourceId = '';
      this.autoMixPreloadedSourceName = '';
      this.autoMixPreloadedQuality = '';
      this.player.cancelAutoMix();
      this.playSong(this.selected, q, resumeMs, wantPlay, this.playingFromSearch, false, true, false, this.roamMode, false, bucket, true, showToast ? normVal : '').catch(() => {});
    } else if (showToast) {
      this.notify(`已保存${bLabel}默认音质为 ${label}`, 1600);
    }
  }

  private uniqueDislikedCount(): number {
    if (!this.dislikedKeys.length) return 0;
    const explicit = this.dislikedKeys.filter((k: string) => k.includes(':'));
    return explicit.length > 0 ? explicit.length : this.dislikedKeys.length;
  }

  private dismissTopView(): boolean {
    if (this.incoming) return true;
    if (this.accountWebLoginOpen) { this.closeAccountWebLoginSheet(); return true; }
    if (this.colorPickerOpen) { this.closeColorPicker(); return true; }
    if (this.batchDownloadOpen) { this.closeBatchDownload(); return true; }
    if (this.batchCollectOpen) { this.closeBatchCollect(); return true; }
    if (this.coverPickerOpen) { this.closeCoverPicker(); return true; }
    if (this.platformSwitchOpen) { this.closePlatformSwitch(true); return true; }
    if (this.editPlaylistOpen) { this.editPlaylistOpen = false; return true; }
    if (this.orderOpen) { this.orderOpen = false; return true; }
    if (this.queueOrderOpen) { this.queueOrderOpen = false; this.maybeReturnToParentSheet(); return true; }
    if (this.scanOpen) { this.closeScanDialog(); return true; }
    if (this.moreAudioFxOpen) { this.moreAudioFxOpen = false; this.maybeReturnToParentSheet(); return true; }
    if (this.moreSleepOpen) { this.moreSleepOpen = false; this.maybeReturnToParentSheet(); return true; }
    if (this.showSheet) { this.returnSheetAfterSub = ''; this.showSheet = false; return true; }
    if (this.commentsOpen) { this.commentsOpen = false; return true; }
    if (this.roamIpodMode) {
      if (this.roamIpodLocked) { return true; }
      this.exitRoamIpodMode();
      return true;
    }
    if (this.wallpaperMode && this.showPlayer && !this.stageControlsVisible) { this.toggleHarmonyPcWallpaper(false); return true; }
    if (this.showPlayer && !this.stageControlsVisible) { this.stageControlsVisible = true; return true; }
    if (this.showPlayer) { this.showPlayer = false; return true; }
    if (this.sourcesOpen) { this.closeSources(); return true; }
    if (this.settingsPanel !== 'main') { this.openSettingsPanel('main'); return true; }
    if (this.downloadsOpen) { this.closeDownloads(); return true; }
    if (this.feedSection) { this.closeFeedSection(); return true; }
    if (this.openedPlaylist) { this.closeOpenedPlaylist(); return true; }
    if (this.openedEntity) { this.openedEntity = null; return true; }
    if (this.searchOpen) { this.closeSearch(); return true; }
    return false;
  }

  private syncHarmonyPcDesktopLyrics(timeMs: number, force: boolean = false): void {
    if (!this.desktopLyrics || !isHarmonyPc()) return;
    const now = Date.now();
    const minInterval = this.playing ? 50 : 160;
    if (!force && now - this.lastPcLyricPushAt < minInterval) return;
    this.lastPcLyricPushAt = now;
    const adj = timeMs + this.lyricOffset;
    let mainLine = this.selected ? `${this.selected.name}${this.selected.singer ? ' - ' + this.selected.singer : ''}` : 'LxMine';
    let translationLine = '';
    let romajiLine = '';
    let wordSpans: DesktopLyricWordSpan[] = [];
    let progress = 0;
    let displayLines: DesktopLyricDisplayLine[] = [];
    const lineCount = [1, 2, 3, 5].includes(this.desktopLyricLines) ? this.desktopLyricLines : 3;
    if (this.lyrics.length) {
      let idx = 0;
      for (let i = 0; i < this.lyrics.length; i += 1) {
        if (this.lyrics[i].timeMs <= adj) idx = i;
        else break;
      }
      const curLine = this.lyrics[idx];
      const nextLine = idx + 1 < this.lyrics.length ? this.lyrics[idx + 1] : undefined;
      mainLine = curLine?.text || mainLine;
      const lineTime = curLine.timeMs;
      if (this.desktopLyricShowTranslation) {
        translationLine = this.findAlignedAuxLine(this.translatedLyrics, lineTime, 650);
      }
      if (this.desktopLyricShowRomaji) {
        romajiLine = this.findAlignedAuxLine(this.romajiLyrics, lineTime, 650);
        if (romajiLine && romajiLine === translationLine) romajiLine = '';
      }
      const auxCount = (translationLine ? 1 : 0) + (romajiLine ? 1 : 0);
      displayLines = this.buildDesktopLyricLines(idx, lineCount, auxCount);
      wordSpans = this.buildDesktopLyricWordSpans(curLine, nextLine, adj);
      progress = this.computeDesktopLyricProgress(curLine, nextLine, adj);
    }
    const payload: DesktopLyricState = {
      mainText: mainLine,
      subText: '',
      translationText: translationLine,
      romajiText: romajiLine,
      wordSpans,
      progress,
      lines: displayLines,
      lineCount,
      primaryColor: this.desktopLyricPrimaryColor(),
      secondaryColor: this.desktopLyricSecondaryColor(),
      gradient: this.desktopLyricColorMode.endsWith('gradient'),
      fontSizeScale: this.desktopLyricSize,
      playing: this.playing,
      locked: this.desktopLyricsLocked
    };
    this.pcWindow.syncLyrics(payload);
  }

  private syncHarmonyPcWallpaperState(): void {
    if (!this.wallpaperMode || !isHarmonyPc()) return;
    const state: WallpaperStageState = {
      song: this.selected ?? this.stagePlaceholder,
      audioUrl: this.playbackUrl,
      mode: this.effectiveStyleName(),
      lines: this.lyrics,
      translationLines: this.stageTranslations,
      lyricColorMode: this.lyricPrefs.colorMode.endsWith('gradient') ? 'custom-gradient' : 'custom-solid',
      lyricPrimary: lyricPrimary(this.lyricPrefs, this.coverColors),
      lyricSecondary: lyricSecondary(this.lyricPrefs, this.coverColors),
      light: this.stageLight(),
      bgImage: this.stageBgImage,
      bgOpacity: this.stageBgOpacity,
      bgMode: this.stageBgMode,
      bgBlur: this.stageBgBlur,
      bgScale: this.stageBgScale,
      wallpaperBgOpacity: this.wallpaperBgOpacity,
      wallpaperOverallOpacity: this.wallpaperOverallOpacity,
      duration: this.duration,
      lyricOffset: this.lyricOffset,
      lyricScale: this.lyricPrefs.scale ?? 1,
      lyricLineSpacing: this.lyricPrefs.lineSpacing ?? 1.2,
      lyricMaxLines: this.lyricPrefs.maxLines ?? 0,
      resetCameraOnSong: this.stageResetCameraOnSong
    };
    this.pcWindow.syncWallpaperState(state);
    this.pcWindow.syncWallpaperClock(this.livePositionMs, this.playing);
  }

  private toggleHarmonyPcWallpaper(enabled: boolean): void {
    this.wallpaperMode = enabled;
    if (enabled) {
      this.syncHarmonyPcWallpaperState();
    }
    this.pcWindow.setWallpaperMode(enabled).then((independentWin: boolean) => {
      if (this.disposed) return;
      if (enabled && !independentWin) {
        // 子窗口不可用时回退至主窗口沉浸全屏展示
        this.showPlayer = true;
        this.stageControlsVisible = false;
      } else if (!enabled) {
        this.stageControlsVisible = true;
      }
      if (enabled) {
        this.syncHarmonyPcWallpaperState();
        this.notify(independentWin ? '已进入独立壁纸舞台（按 Esc 可随时退出）' : '已进入壁纸沉浸模式', 2400);
      }
    }).catch(() => {});
  }
  private assetRetryTimer: number = -1;
  private page: number = 1;
  private submitted: string = '';
  private pollTimer: number = -1;
  private lanKeepAlive: boolean = false;
  private introTimers: number[] = [];
  private sourceInfo: LxSourceInfo = { name: '', description: '', version: '', author: '', homepage: '' };
  aboutToAppear(): void {
    this.disposed = false;
    // A fresh process should open on Home, not restore a transient overlay from the last UI snapshot.
    this.tab = '发现'; this.openedPlaylist = null; this.feedSection = ''; this.feedClosing = false; this.sourcesOpen = false; this.sourcesClosing = false;
    this.downloadsOpen = false; this.searchOpen = false; this.openedEntity = null; this.showPlayer = false; this.playerReveal = 0; this.searchMorph = 0; this.commentsOpen = false;
    this.configureWindow();
    this.pcWindow.onLyricBoundsChanged = (bounds: DesktopLyricBounds) => {
      this.desktopLyricBounds = bounds;
      this.scheduleSave(320);
    };
    try { display.on('foldStatusChange', this.foldListener); } catch (_) {}
    console.info(`[LxMineMaterial] supported=${uiMaterial.isImmersiveMaterialSupported()} level=${uiMaterial.getGlobalMaterialLevel()}`);
    this.player.initialize(getContext(this) as common.UIAbilityContext);
    this.spatialSystemActive = this.player.isSystemSpatialAudioActive();
    this.player.onSpatialAudioChange((active: boolean) => {
      if (this.disposed) return;
      this.spatialSystemActive = active;
      this.checkSpatialRoute();
    });
    this.player.onBluetoothAudioChange((connected: boolean) => {
      if (!this.disposed) this.bluetoothAudioConnected = connected;
    });
    this.earMonitor.initialize(getContext(this) as common.UIAbilityContext);
    this.earMonitor.onStateChange((state: EarMonitorState) => {
      if (!this.disposed) {
        this.earMonitorState = state;
        this.syncHarmonyVocalCancel();
      }
    });
    this.earMonitor.onVocalGainChange((_gain: number) => {
      this.syncHarmonyVocalCancel();
    });
    if (PRODUCT_NAME.toString() !== 'store') {
      this.car.start((connected: boolean, detail: string) => {
        this.carAvailable = this.car.available;
        this.carConnected = connected;
        this.carDetail = detail;
        if (connected) this.notify('检测到 HiCar 连接，请在车机确认应用入口', 2500);
      });
    }
    this.shareService.start();
    this.player.onBeforePlay(async () => { await this.setLanKeepAlive(false); });
    setTimeout(() => {
      if (this.disposed) return;
      const runStartupVerify = async (): Promise<void> => {
        const snap: PlatformAccountsSnapshot = platformAccounts.status();
        const checks: Array<PlatformAccountRecord> = [snap.tx, snap.wy, snap.kg, snap.kw];
        for (let i = 0; i < checks.length; i += 1) {
          const acc = checks[i];
          if (acc && acc.loggedIn && !this.disposed) {
            await platformAccounts.refreshAccount(acc.provider).catch(() => null);
          }
        }
        if (!this.disposed) this.refreshAccountsState();
      };
      runStartupVerify().catch(() => {});
    }, 1200);
    this.localMusic.onChange = (songs: Song[]) => {
      this.localTracks = songs;
      if (this.openedPlaylist?.kind === 'local') {
        this.openedPlaylist = { id: this.openedPlaylist.id, name: this.openedPlaylist.name, kind: 'local',
          songs, songIds: songs.map((song: Song) => songKey(song)), createdAt: this.openedPlaylist.createdAt, updatedAt: Date.now() };
      }
    };
    this.localMusic.onError = (message: string) => { this.error = message; };
    this.localMusic.initialize(getContext(this) as common.UIAbilityContext);
    this.downloads.urlResolver = async (song: Song, quality: string): Promise<DownloadResolvedUrl> => {
      const hit = await this.raceAllSourcesForSong(song, [], true, true, false, [], '', quality);
      if (!hit.url) throw new Error('未获取到有效下载地址');
      return { url: hit.url, quality: hit.type || quality || this.quality };
    };
    this.downloads.lyricResolver = async (song: Song): Promise<string> => {
      try {
        const direct = await publicLyricBundle(song);
        let mainLines = direct.lines;
        let transLines = direct.translation;
        if (!mainLines.length && this.hostReady) {
          try {
            const raw: string = await this.host.catalogue('song-assets', JSON.stringify(song));
            const full = JSON.parse(raw) as SongAssets;
            const lrcStr = typeof full.lyric === 'string' ? full.lyric : '';
            const tStr = typeof full.tlyric === 'string' ? full.tlyric : '';
            if (lrcStr) mainLines = parseLrc(lrcStr);
            if (tStr) transLines = parseLrc(tStr);
          } catch (_) {}
        }
        if (!mainLines.length) return '';
        const out: string[] = [];
        if (song.name) out.push(`[ti:${song.name}]`);
        if (song.singer) out.push(`[ar:${song.singer}]`);
        if (song.albumName) out.push(`[al:${song.albumName}]`);
        const fmtTag = (ms: number): string => {
          const safe = Math.max(0, Math.floor(ms || 0));
          const m = String(Math.floor(safe / 60000)).padStart(2, '0');
          const s = String(Math.floor((safe % 60000) / 1000)).padStart(2, '0');
          const cs = String(Math.floor((safe % 1000) / 10)).padStart(2, '0');
          return `[${m}:${s}.${cs}]`;
        };
        const tMap = new Map<number, string>();
        for (const tl of transLines) {
          const txt = (tl.text || '').trim();
          if (txt) tMap.set(Math.floor(tl.timeMs / 250), txt);
        }
        for (const line of mainLines) {
          const txt = (line.text || '').trim();
          if (!txt) continue;
          const tag = fmtTag(line.timeMs);
          out.push(`${tag}${txt}`);
          const bucket = Math.floor(line.timeMs / 250);
          const tr = tMap.get(bucket) || tMap.get(bucket - 1) || tMap.get(bucket + 1) || '';
          if (tr && tr !== txt) out.push(`${tag}${tr}`);
        }
        return out.join('\n').trim();
      } catch (_) {
        return '';
      }
    };
    this.downloads.onError = (message: string) => { this.error = message; this.notify(message, 3000); };
    this.downloads.onChange = (items: MusicDownload[]) => {
      const prevMap = new Map<string, MusicDownload>();
      for (const old of this.downloadItems) prevMap.set(old.id, old);
      let stateChanged = items.length !== this.downloadItems.length;
      for (const item of items) {
        const previous = prevMap.get(item.id);
        if (!previous || previous.state !== item.state || previous.exported !== item.exported) stateChanged = true;
        if (item.state === 'complete' && previous && previous.state !== 'complete') {
          this.localMusic.unmarkDismissedDownloads([songKey(item.song)]);
          this.notify('下载完成：' + item.song.name, 2600);
        }
      }
      const now = Date.now();
      if (stateChanged || now - this.lastDownloadUiAt >= 500) {
        this.lastDownloadUiAt = now;
        this.downloadItems = items;
      }
      if (stateChanged) {
        const completed = items.filter((item: MusicDownload) => item.state === 'complete')
          .map((item: MusicDownload): DownloadTrack => { return { song: item.song, path: item.path, lyric: this.downloads.readLyricText(item) }; });
        const signature = completed.map((item: DownloadTrack) => `${item.path}|${(item.lyric || '').length}`).join('|');
        if (completed.length && signature !== this.adoptedDownloads) {
          this.adoptedDownloads = signature;
          this.localMusic.adoptDownloads(completed);
          this.localTracks = this.localMusic.songs();
        }
      }
    };
    this.downloads.initialize(getContext(this) as common.UIAbilityContext);
    this.localMusic.adoptDownloads(this.downloadItems.filter((item: MusicDownload) => item.state === 'complete')
      .map((item: MusicDownload): DownloadTrack => { return { song: item.song, path: item.path, lyric: this.downloads.readLyricText(item) }; }));
    this.localTracks = this.localMusic.songs();
    this.player.onFadeOutChange((fadingOut: boolean) => {
      this.stageFadingOut = fadingOut;
      if (!fadingOut) {
        this.stageClockMs = this.livePositionMs;
        this.lastStageSyncAt = Date.now();
        this.lastStageSyncPos = this.livePositionMs;
      }
    });
    this.player.onDesktopLyricChange((visible: boolean) => {
      if (this.disposed || isHarmonyPc()) return;
      if (this.mobileDesktopLyrics !== visible) {
        this.mobileDesktopLyrics = visible;
        this.scheduleSave();
      }
    }, (locked: boolean) => {
      if (this.disposed || isHarmonyPc()) return;
      if (this.mobileDesktopLyricsLocked !== locked) {
        this.mobileDesktopLyricsLocked = locked;
        this.scheduleSave();
      }
    });
    if (!isHarmonyPc()) {
      this.player.checkDesktopLyricSupported().then((supported: boolean) => {
        if (!this.disposed) this.mobileDesktopLyricsSupported = supported;
      }).catch(() => {});
    }
    this.player.onBeforePreparedPlay((rawMs: number): boolean => {
      const cur = this.selected;
      const mismatch = this.classifyStreamDurationMismatch(cur, rawMs);
      if (mismatch === 'ok') return true;
      const activeToken = this.playToken;
      const stopExhausted = (): void => this.handleMismatchExhausted(mismatch, activeToken);
      const started = this.recoverVipPreviewOrShortStream(0, mismatch, stopExhausted);
      if (!started) {
        stopExhausted();
      }
      return false;
    });
    this.player.onState((state: string) => {
      this.playing = state === 'playing'; this.duration = this.player.durationMs();
      if (isHarmonyPc()) {
        this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true);
        if (this.wallpaperMode) {
          this.syncHarmonyPcWallpaperState();
        }
      }
      if ((state === 'prepared' || state === 'playing') && this.selected && this.selected.source !== 'local') {
        const rawMs = this.player.rawDurationMs();
        const mismatch = this.classifyStreamDurationMismatch(this.selected, rawMs);
        if (mismatch !== 'ok') {
          this.player.keepPlayingDuringSwitch();
          this.player.pauseForSwitch().catch(() => {});
          const activeToken = this.playToken;
          const stopExhausted = (): void => this.handleMismatchExhausted(mismatch, activeToken);
          const started = this.recoverVipPreviewOrShortStream(0, mismatch, stopExhausted);
          if (!started && !this.previewRecovering) {
            stopExhausted();
          }
          return;
        }
      }
      if (state === 'playing') {
        this.consecutiveMismatchSkips = 0;
        this.stageClockMs = this.livePositionMs;
        this.lastStageSyncAt = Date.now();
        this.lastStageSyncPos = this.livePositionMs;
        this.syncHarmonyVocalCancel();
        this.setLanKeepAlive(false).catch(() => {});
        if (this.selected) {
          const song = this.selected;
          this.recentSongs = [song, ...this.recentSongs.filter((item: Song) => songKey(item) !== songKey(song))];
          saveRecentSongs(JSON.stringify(this.recentSongs)).catch(() => {});
          this.preResolveNextTrack();
        }
      }
      if (state === 'completed') {
        if (this.player.isAutoMixActive() || this.previewRecovering) return;
        const cur = this.selected;
        const expectedMs = this.expectedTrackDurationMs(cur);
        const endedPos = Math.max(this.livePositionMs, this.player.currentPositionMs());
        const isPrematureVip = Boolean(
          cur && cur.source !== 'local' && !this.downloads.offline(cur) &&
          expectedMs >= 75000 && endedPos >= 2500 &&
          endedPos < expectedMs * 0.72 && (expectedMs - endedPos) >= 22000
        );
        if (isPrematureVip) {
          this.player.keepPlayingDuringSwitch();
          const started = this.recoverVipPreviewOrShortStream(Math.max(0, endedPos - 1200), 'preview', () => {
            if (this.sleepMode === 'song' || this.sleepPendingStop) {
              this.clearSleepTimer();
              this.player.pause().catch(() => {});
              this.notify('定时关闭已生效，播放已暂停', 2600);
            } else {
              this.advance(1, true);
            }
          });
          if (started) return;
        }
        if (cur) {
          const finDur = Math.max(this.duration, cur.durationMs || 0);
          const finListened = Math.max(this.listenAccumMs, finDur);
          recordListenHabit(cur, finListened, finDur, true);
          this.reportListenScrobble(cur, this.listenAccumMs, finDur, true);
        }
        if (this.sleepMode === 'song' || this.sleepPendingStop) {
          this.clearSleepTimer();
          this.player.pause().catch(() => {});
          this.notify('定时关闭已生效，播放已暂停', 2600);
        } else {
          this.advance(1, true);
        }
      }
      if (state === 'playing' || state === 'paused') this.savePlayback(true);
    });
    this.player.onAutoMixCommit((nextSong: Song, nextUrl: string, startPosMs: number) => {
      if (this.disposed) return;
      this.playToken++;
      const token = this.playToken;
      const committedKey = songKey(nextSong);
      this.upNextKeys = this.upNextKeys.filter((k: string) => k !== committedKey);
      this.markShufflePlayed(committedKey);
      this.selected = nextSong;
      this.listenAccumMs = 0;
      this.listenLastTickAt = 0;
      this.listenTrackScrobbled = false;
      this.matchedFromKey = '';
      this.playbackUrl = nextUrl;
      this.lyrics = []; this.translatedLyrics = []; this.romajiLyrics = []; this.stageTranslations = [];
      this.player.setLyricData([], this.lyricOffset);
      this.previewRetryKey = '';
      this.previewRetryCount = 0;
      this.previewBadUrls = [];
      this.previewBadSourceIds = [];
      this.currentResolvedSourceId = this.autoMixPreloadedSourceId;
      this.currentResolvedSourceName = this.autoMixPreloadedSourceName;
      this.currentActualQuality = this.autoMixPreloadedQuality;
      this.autoMixPreloadedSourceId = '';
      this.autoMixPreloadedSourceName = '';
      this.autoMixPreloadedQuality = '';
      this.previewRecovering = false;
      const actualPos = Math.max(0, startPosMs || 0);
      this.positionMs = actualPos;
      this.livePositionMs = actualPos;
      this.playbackClock.positionMs = actualPos;
      this.stageClockMs = actualPos;
      this.lastStageSyncAt = Date.now();
      this.lastStageSyncPos = actualPos;
      this.lastPositionUiAt = Date.now();
      this.duration = this.player.durationMs() || nextSong.durationMs || 0;
      this.playing = true;
      this.resolving = false;
      this.autoMixPlan = null;
      this.autoMixNextSong = null;
      this.autoMixShuffleForKey = '';
      this.autoMixShuffleCandidate = null;
      this.autoMixPreloadToken++;
      this.autoMixPreloadInFlight = false;
      this.autoMixPreloadAttempts = 0;
      this.autoMixPreloadingKey = '';
      this.autoMixPreloadRetryAt = 0;
      this.autoMixTriggeredFor = '';
      this.shareService.setSong(nextSong);
      this.recentSongs = [nextSong, ...this.recentSongs.filter((item: Song) => songKey(item) !== songKey(nextSong))];
      saveRecentSongs(JSON.stringify(this.recentSongs)).catch(() => {});
      this.coverPalette.colors(nextSong.coverUrl).then((colors: CoverColors) => {
        if (token === this.playToken && !this.disposed) {
          this.coverColors = colors;
          this.updateSmartStage(true);
          this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true);
          this.syncHarmonyPcWallpaperState();
        }
      });
      this.updateSmartStage(false);
      this.loadLyrics(this.songInfo(nextSong), nextSong, token);
      this.refreshAutoMixPlan();
      this.savePlayback(true);
    });
    this.player.onTime((time: number) => {
      // 切歌解析期间忽略旧轨残余进度回调，确保进度条与歌词第一时间归零。
      if (this.resolving) return;
      this.livePositionMs = time;
      const now = Date.now();
      if (this.playing) {
        if (this.listenLastTickAt > 0) {
          this.listenAccumMs += Math.min(2500, Math.max(0, now - this.listenLastTickAt));
        }
        this.listenLastTickAt = now;
        if (!this.listenTrackScrobbled && this.selected) {
          const dur = Math.max(this.duration, this.selected.durationMs || 0);
          this.reportListenScrobble(this.selected, this.listenAccumMs, dur, false);
        }
      } else {
        this.listenLastTickAt = 0;
      }
      // 播放页直接更新轻量 PlaybackClockModel 叶节点，零触发 Index 根组件树重绘以保障 120Hz 满帧。
      if (now - this.lastPositionUiAt >= (this.showPlayer || this.roamIpodMode ? 200 : 1000)) {
        this.lastPositionUiAt = now;
        this.playbackClock.positionMs = time;
        if (!this.showPlayer && this.settingsPanel === 'lyrics') {
          this.positionMs = time;
        }
      }
      if (this.showPlayer || this.vocalCancelEngaged()) {
        const expectedStage = this.lastStageSyncPos + (this.playing ? now - this.lastStageSyncAt : 0);
        if (!this.lastStageSyncAt || Math.abs(time - expectedStage) > 90 || (this.playing && now - this.lastStageSyncAt >= 1000)) {
          this.lastStageSyncAt = now;
          this.lastStageSyncPos = time;
          this.stageClockMs = time;
        }
      }
      this.syncHarmonyPcDesktopLyrics(time, false);
      this.pushSoundfieldMeta(false);
      if (this.wallpaperMode && isHarmonyPc()) {
        this.pcWindow.syncWallpaperClock(time, this.playing);
      }
      const duration = this.player.durationMs();
      if (duration !== this.duration) {
        this.duration = duration;
        if (this.autoMixEnabled && duration > 24000 && Math.abs(duration - this.autoMixPlanDurationMs) > 3500) {
          this.refreshAutoMixPlan();
        }
      }
      this.tickAutoMix(time, duration);
      if (now - this.lastPlaybackSave > 5000) this.savePlayback();
      // 每秒刷新接续内存槽（不落盘）；只存对象引用，不再每秒 JSON.stringify 整条队列。
      else if (this.selected && !this.pendingPlayback && now - this.lastContinuationAt > 1000) {
        this.lastContinuationAt = now;
        setLatestPlaybackState(this.selected, this.queue, time, this.playing);
      }
    });
    this.player.onError((message: string) => {
      this.resolving = false;
      const cur = this.selected;
      const curKey = cur ? songKey(cur) : '';
      // 容器/解码/网络异常时静默触发跨平台换源，不弹报错横幅干扰听歌
      if (cur && curKey && this.previewRetryKey !== curKey) {
        this.previewRetryKey = curKey;
        this.error = '';
        const retryToken = this.playToken;
        this.raceAllSourcesForSong(cur, this.activeId ? [this.activeId] : [], true).then((hit: RaceUrlResult) => {
          if (retryToken !== this.playToken || this.disposed || !hit.url) return;
          if (hit.sourceId && !hit.sourceId.startsWith('account:') && hit.sourceId !== this.activeId) {
            this.activeId = hit.sourceId;
            this.save();
          }
          this.playbackUrl = hit.url ?? '';
          this.currentResolvedSourceId = hit.sourceId ?? '';
          this.currentResolvedSourceName = hit.sourceName ?? '';
          this.currentActualQuality = hit.type ?? '';
          const nextIntent = this.player.beginSwitch(true);
          this.player.playUrl(hit.url, cur, 0, true, nextIntent).then(() => {
            if (retryToken === this.playToken) this.playbackUrl = hit.url ?? '';
          }).catch(() => {});
        }).catch(() => {});
        return;
      }
      console.warn(`[Player] playback error suppressed: ${message}`);
    });
    this.player.onNext((step: number) => this.advance(step));
    this.initialize().catch((error: Error) => { this.error = `初始化失败：${error.message}`; });
  }
  aboutToDisappear(): void {
    handoffNotice.clear();
    if (this.saveDebounceTimer >= 0) {
      clearTimeout(this.saveDebounceTimer);
      this.saveDebounceTimer = -1;
      if (this.storeReady && !this.restoringSettings) {
        this.persist().catch(() => {});
      }
    }
    if (this.accountWebLoginOpenTimer >= 0) {
      clearTimeout(this.accountWebLoginOpenTimer);
      this.accountWebLoginOpenTimer = -1;
    }
    this.stopAccountLoginTimers();
    this.savePlayback(true);
    this.grip.stop();
    this.disposed = true; this.playToken++; this.searchToken++;
    clearInterval(this.pollTimer);
    clearTimeout(this.chipAnchorTimer);
    clearTimeout(this.areaSettleTimer);
    clearTimeout(this.feedCloseTimer);
    clearTimeout(this.sourcesCloseTimer);
    clearTimeout(this.homeFeedApplyTimer);
    clearTimeout(this.assetRetryTimer);
    clearTimeout(this.autoSyncTimer);
    clearInterval(this.sleepTimerHandle);
    clearTimeout(this.smartStageTimer);
    clearTimeout(this.saveDebounceTimer);
    clearTimeout(this.areaSettleTimer);
    try { this.mainWindow?.off('avoidAreaChange'); } catch (_) {}
    this.pendingHomeFeed = null;
    for (const timer of this.introTimers) clearTimeout(timer);
    if (this.autoSyncReconcileTimer >= 0) { clearTimeout(this.autoSyncReconcileTimer); this.autoSyncReconcileTimer = -1; }
    this.soundfield.stop();
    if (this.sfBarrierCommitTimer >= 0) { clearTimeout(this.sfBarrierCommitTimer); this.sfBarrierCommitTimer = -1; }
    if (this.sfPeerTickTimer >= 0) { clearInterval(this.sfPeerTickTimer); this.sfPeerTickTimer = -1; }
    this.discovery?.stop(); this.syncServer.stop().catch(() => {});
    this.pcWindow.dispose().catch(() => {});
    try { display.off('foldStatusChange', this.foldListener); } catch (_) {}
    this.car.stop();
    this.shareService.stop();
    this.earMonitor.release().catch(() => {});
    try { this.updateDialogController.close(); } catch (_) {}
    this.host.dispose(); this.player.release().catch(() => {});
  }
  onBackPress(): boolean {
    const now = Date.now();
    if (now < this.backGuardUntil) return true;
    const consume = (): boolean => { this.backGuardUntil = now + 250; return true; };
    console.info(`[BackPress] player=${this.showPlayer} feed=${this.feedSection} playlist=${!!this.openedPlaylist} search=${this.searchOpen}`);
    if (this.soundfieldState.pendingInvite) { this.soundfield.respondInvite(false); return consume(); }
    if (this.incoming) return consume();
    if (this.librarySearchOpen) { this.closePageFloatSearch(); return consume(); }
    if (this.listSearchOpen) { this.closePageFloatSearch(); return consume(); }
    if (this.colorPickerOpen) { this.closeColorPicker(); return consume(); }
    if (this.batchDownloadOpen) { this.closeBatchDownload(); return consume(); }
    if (this.batchCollectOpen) { this.closeBatchCollect(); return consume(); }
    if (this.coverPickerOpen) { this.closeCoverPicker(); return consume(); }
    if (this.platformSwitchOpen) { this.closePlatformSwitch(true); return consume(); }
    if (this.addToPlaylistOpen) {
      if (this.addToPlaylistPlatform) {
        this.addToPlaylistPlatform = '';
        return consume();
      }
      this.closeAddToPlaylist(true);
      return consume();
    }
    if (this.editPlaylistOpen) { this.editPlaylistOpen = false; return consume(); }
    if (this.orderOpen) { this.orderOpen = false; return consume(); }
    if (this.queueOrderOpen) { this.queueOrderOpen = false; this.maybeReturnToParentSheet(); return consume(); }
    if (this.scanOpen) { this.closeScanDialog(); return consume(); }
    if (this.moreAudioFxOpen) { this.moreAudioFxOpen = false; this.maybeReturnToParentSheet(); return consume(); }
    if (this.accountWebLoginOpen) { this.closeAccountWebLoginSheet(); return consume(); }
    if (this.moreSleepOpen) { this.moreSleepOpen = false; this.maybeReturnToParentSheet(); return consume(); }
    if (this.showSheet) { this.returnSheetAfterSub = ''; this.showSheet = false; return consume(); }
    if (this.commentsOpen) { this.commentsOpen = false; return consume(); }
    if (this.roamIpodMode) {
      if (this.roamIpodLocked) { return consume(); }
      this.exitRoamIpodMode();
      return consume();
    }
    if (this.showPlayer && !this.stageControlsVisible) { this.stageControlsVisible = true; return consume(); }
    if (this.showPlayer) { this.showPlayer = false; return consume(); }
    if (this.sourcesOpen) { this.closeSources(); return consume(); }
    if (this.settingsPanel !== 'main') { this.openSettingsPanel('main'); return consume(); }
    if (this.downloadsOpen) { this.closeDownloads(); return consume(); }
    if (this.feedSection) { this.closeFeedSection(); return consume(); }
    if (this.openedPlaylist) { this.closeOpenedPlaylist(); return consume(); }
    if (this.openedEntity) { this.openedEntity = null; return consume(); }
    if (this.searchOpen) { this.closeSearch(); return consume(); }
    if (this.playing || soundfieldIsActive(this.soundfieldState)) {
      try {
        (getContext(this) as common.UIAbilityContext).moveAbilityToBackground().catch(() => {});
        return true;
      } catch (_) {}
    }
    return false;
  }
  private async initialize(): Promise<void> {
    await initStore(getContext(this) as common.UIAbilityContext);
    await huaweiMusic.init(getContext(this) as common.UIAbilityContext);
    await platformAccounts.init(getContext(this) as common.UIAbilityContext);
    this.refreshHuaweiState();
    this.refreshAccountsState();
    this.deviceId = await loadDeviceId();
    this.deviceName = deviceInfo.marketName || deviceInfo.productModel || 'Harmony';
    await this.loadTrustedCircle();
    // Start LAN discovery before the stage/source bundle so a slow renderer
    // cannot delay peer visibility.
    this.syncServer.setIdentity(this.deviceId, this.deviceName);
    this.syncServer.setVerifyTrust((peerId: string, token: string): boolean => this.verifyTrustedPeer(peerId, token));
    this.syncServer.onAcceptVouch((_voucherId: string, introduced: IntroducedPeer): VouchHandlerReply => this.handleIncomingVouch(introduced));
    this.syncServer.onUnpair((peerId: string) => {
      setTimeout(() => {
        if (!this.disposed) this.removeTrustedLocal(peerId);
      }, 0);
    });
    this.syncServer.onAutoPlaylists((peerId: string, peerName: string, peerDigest: string, playlistsJson: string): AutoSyncServerReply => {
      try {
        const beforeJson = JSON.stringify(this.playlists);
        const incomingLists = parsePlaylists(playlistsJson);
        const merged = mergeSyncPlaylists(this.playlists, incomingLists);
        const changed = JSON.stringify(merged) !== beforeJson;
        const postDigest = computeSyncDigest(merged);
        if (peerId) {
          this.autoSyncExchanged.set(peerId, `${postDigest}|${peerDigest}`);
        }
        if (changed) {
          this.suppressAutoSyncUntil = Date.now() + 2500;
          this.playlists = merged;
          this.syncLikedKeysStorage();
          if (this.openedPlaylist) {
            const updated = this.openedPlaylist.isFavorite
              ? merged.find((item: MusicPlaylist) => item.isFavorite)
              : merged.find((item: MusicPlaylist) => item.id === this.openedPlaylist?.id);
            if (updated) this.openedPlaylist = updated;
          }
          this.save();
          this.discovery?.announceNow();
          const now = Date.now();
          if (now - this.lastAutoSyncToastAt >= 2500) {
            this.lastAutoSyncToastAt = now;
            this.notify(peerName ? `已自动合并「${peerName}」的歌单与收藏` : '已自动合并局域网歌单与我的收藏', 1800);
          }
          this.scheduleAutoSyncReconcile(450, false);
        }
        return { accepted: true, changed, syncDigest: postDigest, playlists: merged };
      } catch (_) {
        return { accepted: false, changed: false, syncDigest: computeSyncDigest(this.playlists), playlists: [] };
      }
    });
    this.discovery = new LanDiscovery(this.deviceId, this.deviceName);
    this.syncServer.onPeerAnnounce((peer: AnnounceMessage, remoteAddress: string) => {
      this.discovery?.injectPeer(peer, remoteAddress, true);
    });
    this.syncServer.onHandoffClaim((claim: LanHandoffClaimRequest): HandoffClaimServerReply | null => {
      return this.handleIncomingLanHandoffClaim(claim);
    });
    this.syncServer.onSoundfieldLyrics((): string => this.soundfield.getLeaderLyricsJson());
    this.soundfield.setHttpPortProvider(() => this.syncServer.currentPort());
    this.discovery.pendingRequests = () => this.syncServer.pullRequests();
    this.discovery.syncDigestProvider = () => computeSyncDigest(this.playlists);
    this.discovery.playbackProvider = () => this.buildLocalLanPlaybackSummary();
    this.discovery.onHandoffClaimUdp = (claim: LanHandoffClaimRequest) => {
      setTimeout(() => {
        if (!this.disposed) this.handleIncomingLanHandoffClaim(claim);
      }, 0);
    };
    this.discovery.onDevices((devices: LanDevice[]) => {
      setTimeout(() => {
        if (this.disposed) return;
        this.devices = devices;
        this.refreshLanHandoffCandidate();
        this.syncTrustedDisplayNames(devices);
        this.flushPendingVouches();
        if (this.lanAutoSync && this.storeReady) {
          this.scheduleAutoSyncReconcile(350, false);
        }
      }, 0);
    });
    try {
      const port = await this.syncServer.start();
      this.discovery.setPort(port);
    } catch (error) {
      this.message = `局域网同步启动失败：${(error as Error).message}`;
    }
    this.syncServer.onIncoming((incoming: SyncIncoming) => {
      setTimeout(() => {
        if (this.disposed || this.applying) return;
        this.incoming = this.syncServer.pollIncoming() ?? incoming;
        if (this.incoming && this.incoming.id !== this.promptedIncoming) this.askIncoming();
      }, 0);
    });
    this.discovery.start().then(() => {
      if (!this.disposed) {
        this.lanSsid = this.discovery?.getSsid() ?? '';
        const ip = this.discovery?.getLocalIp() ?? '';
        const port = this.syncServer.currentPort();
        this.lanLocalAddress = ip && port > 0 ? `${ip}:${port}` : ip;
      }
    }).catch(() => {});
    this.soundfield.initialize(
      getContext(this) as common.UIAbilityContext,
      () => this.deviceId,
      () => this.deviceName,
      () => this.devices,
      (peerId: string): string => this.trustedMap.get(peerId)?.token ?? '',
      (peerId: string, token: string): boolean => this.verifyTrustedPeer(peerId, token),
      (snap: SoundfieldSnapshot) => {
        const prevMode = this.soundfieldState.mode;
        this.soundfieldState = snap;
        if (prevMode !== snap.mode) this.refreshLanHandoffCandidate();
        this.player.setExternalAudioKeepAlive(soundfieldIsActive(snap)).catch(() => {});
        if (snap.mode === 'slave') {
          if (prevMode !== 'slave') {
            this.notify('已加入多设备声场 · 点击播放页右上角可随时调节', 2600);
          }
          this.syncPeerPlayerFromSoundfield(snap);
        } else if (prevMode === 'slave') {
          this.exitPeerPlayerFromSoundfield();
        }
      },
      () => { if (this.playing) this.player.pause().catch(() => {}); },
      (wantPlaying: boolean, targetPosMs: number) => {
        if (this.sfBarrierCommitTimer >= 0) { clearTimeout(this.sfBarrierCommitTimer); this.sfBarrierCommitTimer = -1; }
        if (wantPlaying && this.playing) {
          this.sfBarrierHoldActive = true;
          this.player.pause().catch(() => {});
          if (Math.abs(this.livePositionMs - targetPosMs) > 60) {
            this.player.seek(targetPosMs);
          }
        }
      },
      (wantPlaying: boolean, targetPosMs: number, localStartAtMs: number) => {
        if (this.sfBarrierCommitTimer >= 0) { clearTimeout(this.sfBarrierCommitTimer); this.sfBarrierCommitTimer = -1; }
        if (!wantPlaying) {
          this.sfBarrierHoldActive = false;
          return;
        }
        const waitMs = Math.max(0, Math.round(localStartAtMs - Date.now()));
        this.sfBarrierCommitTimer = setTimeout(() => {
          this.sfBarrierCommitTimer = -1;
          this.sfBarrierHoldActive = false;
          if (Math.abs(this.livePositionMs - targetPosMs) > 120) {
            this.player.seek(targetPosMs);
          }
          this.player.resumeImmediateForSync(this.selected ? songKey(this.selected) : undefined).catch(() => {});
          this.playing = true;
          this.pushSoundfieldMeta(true, true);
        }, waitMs);
      },
      (action: string, op: string, posMs: number, song: Song | null) => {
        if (action === 'playback') {
          if (op === 'toggle') this.toggle();
          else if (op === 'play') { if (!this.playing) this.toggle(); }
          else if (op === 'pause') { if (this.playing) this.toggle(); }
          else if (op === 'seek') this.seekToPosition(posMs);
          else if (op === 'next') this.advance(1);
          else if (op === 'prev') this.advance(-1);
        } else if (action === 'play-song' && song) {
          this.playSong(song, this.queue.length ? this.queue : [song], 0, true, false, false, true, false, false, true).catch(() => {});
        }
      },
    );
    // Keep original chain tail no-op safe:
    Promise.resolve().then(() => {
    }).catch((error: Error) => { this.message = `设备发现暂不可用：${error.message}`; });
    // Media playback owns the single continuous task. A DATA_TRANSFER task here
    // used to linger and replace the system media/live-view capsule.
    try { await backgroundTaskManager.stopBackgroundRunning(getContext(this) as common.UIAbilityContext); } catch (_) {}
    this.lanKeepAlive = false;
    await saveUiDiagnostics(JSON.stringify({ immersive: uiMaterial.isImmersiveMaterialSupported(), level: uiMaterial.getGlobalMaterialLevel(), state: uiMaterial.getMaterialInfo(), hdsTypes: hdsMaterial.getSystemMaterialTypes() }));
    const data = await loadAppData();
    try { this.settings = JSON.parse(data.settingsJson || '{}') as Record<string, Object>; } catch (_) { this.settings = {}; }
    const playbackJson = await loadPlaybackSnapshot();
    if (playbackJson) {
      try {
        const saved = JSON.parse(playbackJson) as PlaybackSnapshot;
        if (saved.song && typeof saved.song.id === 'string' && typeof saved.song.name === 'string' && Array.isArray(saved.queue) && Number.isFinite(saved.positionMs)) {
          this.pendingPlayback = saved; this.selected = saved.song; this.queue = saved.queue; this.shareService.setSong(saved.song); this.positionMs = Math.max(0, saved.positionMs); this.livePositionMs = this.positionMs; this.playbackClock.positionMs = this.positionMs; this.stageClockMs = this.positionMs; this.duration = saved.song.durationMs;
          this.coverPalette.colors(saved.song.coverUrl).then((colors: CoverColors) => {
            if (this.selected?.id === saved.song.id) {
              this.coverColors = colors;
              this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true);
              this.syncHarmonyPcWallpaperState();
            }
          }).catch(() => {});
        }
      } catch (_) {}
    }
    const continuedJson = AppStorage.get<string>('lxmine_continue_playback');
    if (typeof continuedJson === 'string' && continuedJson) {
      AppStorage.delete('lxmine_continue_playback');
      this.consumeContinuation(continuedJson);
    }
    if (this.deepLink) this.handleDeepLink(this.deepLink);
    this.restoreSettings();
    // 先渲染上次的首页快照，网络刷新在后台替换，避免冷启动长时间空白。
    try {
      const cachedFeed = await loadHomeCache('all');
      if (cachedFeed) {
        const parsed = JSON.parse(cachedFeed) as HomeFeed;
        // 只接受带融合榜单的缓存，旧格式（榜单带平台角标）直接丢弃走网络刷新。
        if (parsed.charts?.[0]?.parts?.length) this.homeFeed = filterHomeFeed(parsed, this.dislikedKeys, this.blockedArtists);
      }
    } catch (_) {}
    this.playlists = parsePlaylists(data.playlistsJson);
    if (!this.playlists.some((item: MusicPlaylist) => item.isFavorite)) this.playlists.unshift(createPlaylist('我的收藏', true));
    this.syncLikedKeysStorage();
    try { this.sources = uniqueSyncSources(JSON.parse(data.sourcesJson || '[]') as SyncSourcePayload[]); } catch (_) { this.sources = []; }
    try { this.recentSongs = JSON.parse(await loadRecentSongs()) as Song[]; } catch (_) { this.recentSongs = []; }
    if (!this.sources.length && data.sourceScript) this.sources = [this.sourceFromScript(data.sourceScript)];
    this.activeId = data.activeSourceId || this.sources[0]?.id || ''; this.storeReady = true; this.save(); this.restorePlaybackIfReady(); this.consumeSharedPlaylist();
    if (this.lanAutoSync) {
      this.discovery?.announceNow();
      this.scheduleAutoSyncReconcile(450, true);
    }
    this.restoreSource();
    this.refreshHomeFeed().catch(() => {});
  }
  private async refreshHomeFeed(force: boolean = false, refreshAlgo: boolean = false): Promise<void> {
    if(!this.hostReady||!this.storeReady)return;
    // 启动期 initialize 与 Web onPageEnd 会各触发一次；同一轮爬取未结束时不再重复发车。
    if (this.homeFeedRefreshing && !force) return;
    this.homeFeedRefreshing = true;
    if (refreshAlgo) this.algoRefreshSeed += 1;
    const seed = this.algoRefreshSeed;
    const token=++this.homeFeedToken;const startedAt=Date.now();
    try {
      const baseFeed = await loadMergedHome(this.host, seed, this.dislikedKeys, this.blockedArtists);
      const feed = await enrichPersonalizedHome(baseFeed, this.recentSongs, this.playlists, this.host, seed, this.searchHistory, this.dislikedKeys, this.blockedArtists).catch((): HomeFeed => baseFeed);
      const cleanFeed = filterHomeFeed(feed, this.dislikedKeys, this.blockedArtists);
      this.homeFeedCache.set('all', cleanFeed);
      if(token!==this.homeFeedToken||this.disposed)return;
      console.info(`[HomeFeed] merged platforms ok sections=${cleanFeed.sections?.length??0} playlists=${cleanFeed.playlists.length} new=${cleanFeed.newSongs.length} charts=${cleanFeed.charts.length} seed=${seed} load=${Date.now()-startedAt}ms`);
      this.queueHomeFeed(cleanFeed);
      if (force) {
        this.notify(refreshAlgo ? '首页与推荐算法已刷新' : '首页信息已刷新', 1800);
      }
      this.hydrateLibraryCovers().catch(() => {});
    } catch (error) { if(token===this.homeFeedToken)this.error=`首页读取失败：${(error as Error).message}`; }
    finally { if (token === this.homeFeedToken) this.homeFeedRefreshing = false; }
  }
  private async hydrateLibraryCovers(): Promise<void> {
    if (!this.hostReady || !this.storeReady || this.disposed) return;
    const missing: Song[] = [];
    for (const list of this.playlists) {
      const songs = list.songs ?? [];
      if (!songs.length) continue;
      if (!songs.some((s: Song) => s.coverUrl.length > 0)) {
        missing.push(songs[0]);
      }
    }
    for (const s of this.recentSongs.slice(0, 20)) {
      if (!s.coverUrl && s.source !== 'local') missing.push(s);
    }
    for (const s of this.queue.slice(0, 24)) {
      if (!s.coverUrl && s.source !== 'local') missing.push(s);
    }
    if (!missing.length) return;
    const covers = await hydrateSongCovers(this.host, missing);
    if (!covers.size || this.disposed) return;
    let playlistChanged = false;
    this.playlists = this.playlists.map((list: MusicPlaylist): MusicPlaylist => {
      const patched = playlistCoversPatched(list, covers);
      if (patched !== list) playlistChanged = true;
      return patched;
    });
    const nextRecent = applyCoversToSongs(this.recentSongs, covers);
    if (nextRecent !== this.recentSongs) {
      this.recentSongs = nextRecent;
      saveRecentSongs(JSON.stringify(this.recentSongs)).catch(() => {});
    }
    this.queue = applyCoversToSongs(this.queue, covers);
    if (this.openedPlaylist) {
      this.openedPlaylist = playlistCoversPatched(this.openedPlaylist, covers);
    }
    if (playlistChanged) this.save();
  }
  private async hydrateOpenedListCovers(): Promise<void> {
    if (!this.hostReady || this.disposed) return;
    const opened = this.openedPlaylist;
    if (!opened || !opened.songs?.length || opened.kind === 'local') return;
    const covers = await hydrateSongCovers(this.host, opened.songs);
    if (!covers.size || this.disposed) return;
    if (this.openedPlaylist && this.openedPlaylist.id === opened.id) {
      this.openedPlaylist = playlistCoversPatched(this.openedPlaylist, covers);
    }
    if (opened.kind === 'recent') {
      this.recentSongs = applyCoversToSongs(this.recentSongs, covers);
      saveRecentSongs(JSON.stringify(this.recentSongs)).catch(() => {});
      return;
    }
    let changed = false;
    this.playlists = this.playlists.map((list: MusicPlaylist): MusicPlaylist => {
      if (list.id !== opened.id) return list;
      const patched = playlistCoversPatched(list, covers);
      if (patched !== list) changed = true;
      return patched;
    });
    if (changed) this.save();
  }
  /** 只比较会改变布局的内容（板块/条目 id、数量、歌曲 id），忽略播放量等文字刷新。 */
  private homeFeedSignature(feed: HomeFeed | null): string {
    if (!feed) return '';
    const listSig = (items: FeedPlaylist[]): string => items.map((item: FeedPlaylist) => `${item.id}:${item.count}`).join(',');
    const songSig = (songs: Song[]): string => songs.map((song: Song) => `${song.source}:${song.id}`).join(',');
    const sectionSig = (feed.sections ?? []).map((section: FeedSection) => `${section.id}:${listSig(section.items)}`).join('|');
    return `${sectionSig}#${listSig(feed.charts)}#${songSig(feed.newSongs)}#${songSig(feed.forYou ?? [])}#${songSig(feed.similar)}#${feed.daily?.count ?? 0}#${songSig(feed.dailySongs ?? [])}`;
  }
  private loadPersistedRoamSeen(): string[] {
    try {
      const raw = this.settings['roamSeenLive'];
      if (typeof raw !== 'string' || !raw) return [];
      const arr = JSON.parse(raw) as Array<Record<string, Object>>;
      if (!Array.isArray(arr)) return [];
      const now = Date.now();
      const out: string[] = [];
      for (const item of arr) {
        const k = typeof item['k'] === 'string' ? item['k'] as string : '';
        const t = typeof item['t'] === 'number' ? item['t'] as number : 0;
        if (k && now - t <= 5 * 86400000) out.push(k);
      }
      return out;
    } catch (_) {
      return [];
    }
  }
  private persistRoamSeenSongs(songs: Song[]): void {
    if (!songs.length) return;
    const now = Date.now();
    const map = new Map<string, number>();
    try {
      const raw = this.settings['roamSeenLive'];
      if (typeof raw === 'string' && raw) {
        const arr = JSON.parse(raw) as Array<Record<string, Object>>;
        if (Array.isArray(arr)) {
          for (const item of arr) {
            const k = typeof item['k'] === 'string' ? item['k'] as string : '';
            const t = typeof item['t'] === 'number' ? item['t'] as number : 0;
            if (k && now - t <= 5 * 86400000) map.set(k, t);
          }
        }
      }
    } catch (_) {}
    for (const s of songs) {
      const k = songKey(s);
      const ck = canonicalSongKey(s);
      if (k) map.set(k, now);
      if (ck) map.set(ck, now);
    }
    const entries: Array<Record<string, Object>> = [];
    map.forEach((t: number, k: string) => {
      const row: Record<string, Object> = {};
      row['k'] = k;
      row['t'] = t;
      entries.push(row);
    });
    const trimmed = entries.length > 260 ? entries.slice(entries.length - 260) : entries;
    this.settings['roamSeenLive'] = JSON.stringify(trimmed);
    this.scheduleSave(1500);
  }
  private pruneRoamPoolForArtist(singer: string): void {
    if (!this.roamPool.length || !singer) return;
    const skipped = new Set<string>(splitArtists(singer).map((a: string) => normArtistToken(a)).filter((n: string) => n.length > 0));
    if (!skipped.size) return;
    this.roamPool = this.roamPool.filter((c: Song) => !splitArtists(c.singer).some((a: string) => skipped.has(normArtistToken(a))));
  }
  private maybeRefreshHomeLive(): void {
    if (!this.hostReady || !this.storeReady || this.homeFeedRefreshing || this.disposed) return;
    const now = Date.now();
    const dayKey = Math.floor(now / 86400000);
    const stale = (this.homeFeedDayKey > 0 && this.homeFeedDayKey !== dayKey) || (this.homeFeedFetchedAt > 0 && now - this.homeFeedFetchedAt >= 30 * 60000);
    if (stale) {
      this.refreshHomeFeed(false, true).catch(() => {});
      return;
    }
    if (this.habitDirtyEvents >= 3 && this.homeFeed && now - this.lastLiveHomeReenrichAt >= 90000) {
      this.lastLiveHomeReenrichAt = now;
      this.habitDirtyEvents = 0;
      const base = this.homeFeed;
      enrichPersonalizedHome(base, this.recentSongs, this.playlists, this.host, this.algoRefreshSeed + 1, this.searchHistory, this.dislikedKeys, this.blockedArtists)
        .then((updated: HomeFeed) => {
          if (!this.disposed) this.queueHomeFeed(updated);
        }).catch(() => {});
    }
  }
  private queueHomeFeed(feed: HomeFeed): void {
    const clean = filterHomeFeed(feed, this.dislikedKeys, this.blockedArtists);
    this.homeFeedFetchedAt = Date.now();
    this.homeFeedDayKey = Math.floor(this.homeFeedFetchedAt / 86400000);
    // 没有旧内容（冷启动/双击刷新）时无滚动可保护，直接回填，避免多等一个延迟窗口。
    if (!this.homeFeed) {
      console.info('[HomeFeed] apply first feed');
      this.pendingHomeFeed = null; clearTimeout(this.homeFeedApplyTimer);
      this.homeFeed = clean;
      saveHomeCache('all', JSON.stringify(clean)).catch(() => {});
      return;
    }
    // 缓存快照与网络结果通常完全一致；直接跳过整表替换，避免滚动中无意义重建。
    if (this.homeFeedSignature(clean) === this.homeFeedSignature(this.homeFeed)) {
      this.pendingHomeFeed = null; clearTimeout(this.homeFeedApplyTimer);
      console.info('[HomeFeed] refresh unchanged; skip rebuild');
      return;
    }
    this.pendingHomeFeed = clean;
    this.schedulePendingHomeFeed();
  }
  private schedulePendingHomeFeed(): void {
    clearTimeout(this.homeFeedApplyTimer);
    this.homeFeedApplyTimer = setTimeout(() => this.applyPendingHomeFeed(), 700);
  }
  /** 滚动结束后再换首页数据；不在滑动惯性中做 JSON 序列化/整树重建。 */
  private applyPendingHomeFeed(): void {
    const feed = this.pendingHomeFeed;
    if (!feed || this.disposed) return;
    const scrolling = Date.now() - this.lastHomeScrollAt < 650;
    const busyPage = this.tab !== '发现' || this.searchOpen || !!this.feedSection || !!this.openedPlaylist || this.showPlayer;
    if (scrolling || busyPage) {
      this.homeFeedApplyTimer = setTimeout(() => this.applyPendingHomeFeed(), 600);
      return;
    }
    this.pendingHomeFeed = null;
    console.info('[HomeFeed] apply refreshed feed');
    this.homeFeed = feed;
    // 大对象序列化和 preferences flush 也放到空闲时，避免爬取完成瞬间抢 UI 线程。
    saveHomeCache('all', JSON.stringify(feed)).catch(() => {});
  }
  /** 曲库右上角刷新：换一个持久化种子，立即重排，重启后保持新排列。 */
  private refreshLibraryMosaic(): void {
    this.libraryMosaicSeed = Math.floor(Math.random() * 0x7fffffff) + 1;
    this.libraryOrder = [];
    this.libraryOrderJson = '[]';
    this.libraryShapes = {};
    this.libraryShapesJson = '{}';
    this.settings['lxmine_mosaic_seed'] = this.libraryMosaicSeed;
    this.save();
    this.notify('曲库排列已刷新', 1500);
  }
  private setLibraryViewMode(mode: string): void {
    this.libraryViewMode = mode === 'list' ? 'list' : 'mosaic';
    this.save();
    this.notify(this.libraryViewMode === 'list' ? '已切换为常规列表模式' : '已切换为拼贴模式', 1500);
  }
  private setLibraryOrder(keys: string[]): void {
    const dedup: string[] = [];
    const seen = new Set<string>();
    for (const k of keys) {
      if (k && !seen.has(k)) { seen.add(k); dedup.push(k); }
    }
    this.libraryOrder = dedup;
    this.libraryOrderJson = JSON.stringify(dedup);
    this.save();
  }
  private pinLibraryTileTop(tileKey: string, currentOrder: string[]): void {
    const base = this.libraryOrder.length > 0 ? this.libraryOrder.slice() : currentOrder.slice();
    this.setLibraryOrder([tileKey, ...base.filter((k: string) => k !== tileKey)]);
    this.notify('已置顶到曲库首位', 1500);
  }
  private adjustLibraryTileShape(tileKey: string, action: string, fallbackCode: string, maxCols: number): void {
    const curCode = this.libraryShapes[tileKey] || fallbackCode || '1x1';
    const next = computeNextLibraryShape(curCode, action, maxCols);
    const updated: Record<string, string> = {};
    for (const k of Object.keys(this.libraryShapes)) updated[k] = this.libraryShapes[k];
    updated[tileKey] = next.code;
    this.libraryShapes = updated;
    this.libraryShapesJson = JSON.stringify(updated);
    this.save();
    this.notify(`已调整为 ${next.label}`, 1400);
  }
  private resetLibraryLayout(): void {
    this.libraryViewMode = 'list';
    this.libraryOrder = [];
    this.libraryOrderJson = '[]';
    this.libraryShapes = {};
    this.libraryShapesJson = '{}';
    this.save();
    this.notify('已恢复默认曲库布局', 1600);
  }
  private buildLibraryTilesForDiy(): LibraryTile[] {
    const firstCover = (songs: Song[] | undefined): string => {
      if (!songs) return '';
      for (const s of songs) { if (s && s.coverUrl) return s.coverUrl; }
      return '';
    };
    const tiles: LibraryTile[] = [];
    const fav = this.playlists.find((p: MusicPlaylist) => Boolean(p.isFavorite));
    if (fav) {
      tiles.push({ tileKey: '__favorite__', kind: 'playlist', id: fav.id, name: fav.name,
        count: `${fav.songs?.length ?? fav.songIds?.length ?? 0} 首歌曲`, detail: '你收藏的歌曲',
        cover: (fav.customCover || '').trim() || firstCover(fav.songs), iconKind: 'heart' });
    }
    tiles.push({ tileKey: '__recent__', kind: 'recent', id: 'recent-local', name: '最近播放',
      count: `${this.recentSongs.length} 首歌曲`, detail: '按最近播放时间排列',
      cover: firstCover(this.recentSongs), iconKind: 'clock' });
    for (const pl of this.playlists) {
      if (pl.isFavorite) continue;
      const cnt = pl.songs?.length ?? pl.songIds?.length ?? 0;
      tiles.push({ tileKey: `pl:${pl.id}`, kind: 'playlist', id: pl.id, name: pl.name,
        count: pl.kind === 'lx' ? `${cnt} 首歌曲` : '本地文件歌单', detail: '歌单',
        cover: (pl.customCover || '').trim() || firstCover(pl.songs), iconKind: 'music' });
    }
    tiles.push({ tileKey: '__local__', kind: 'local', id: 'local-hm', name: '本地音乐',
      count: `${this.localTracks.length} 首本地歌曲`, detail: '智能识别手机里的音频',
      cover: firstCover(this.localTracks), iconKind: 'music' });
    if (this.libraryOrder.length > 0) {
      const byKey = new Map<string, LibraryTile>();
      for (const t of tiles) byKey.set(t.tileKey, t);
      const out: LibraryTile[] = [];
      const seen = new Set<string>();
      for (const k of this.libraryOrder) {
        const hit = byKey.get(k);
        if (hit && !seen.has(k)) { seen.add(k); out.push(hit); }
      }
      for (const t of tiles) { if (!seen.has(t.tileKey)) out.push(t); }
      return out;
    }
    return tiles;
  }
  @Builder private libraryLayoutMenu() {
    Menu() {
      MenuItem({ content: this.libraryViewMode === 'list' ? '切换为拼贴模式' : '切换为常规列表模式' })
        .onClick(() => { this.libraryLayoutMenuOpen = false; this.setLibraryViewMode(this.libraryViewMode === 'list' ? 'mosaic' : 'list'); })
      MenuItem({ content: 'DIY 排序与变形…' })
        .onClick(() => { this.libraryLayoutMenuOpen = false; setTimeout(() => { if (!this.disposed) this.libraryDiyOpen = true; }, 160); })
      MenuItem({ content: '随机排列' })
        .onClick(() => { this.libraryLayoutMenuOpen = false; this.refreshLibraryMosaic(); })
      MenuItem({ content: '恢复默认布局' })
        .onClick(() => { this.libraryLayoutMenuOpen = false; this.resetLibraryLayout(); })
    }
  }
  @Builder private libraryDiySheet() {
    LibraryDiySheet({
      initialTiles: this.buildLibraryTilesForDiy(),
      viewMode: this.libraryViewMode,
      shapesJson: this.libraryShapesJson,
      maxCols: Math.max(240, this.viewportWidth - (this.wide ? 64 : 40)) >= 620 ? 4 : 2,
      onOrderChange: (keys: string[]) => this.setLibraryOrder(keys),
      onAdjustShape: (tileKey: string, action: string, fallbackCode: string, maxCols: number) => {
        this.adjustLibraryTileShape(tileKey, action, fallbackCode, maxCols);
      },
      onToggleViewMode: () => this.setLibraryViewMode(this.libraryViewMode === 'list' ? 'mosaic' : 'list'),
      onShuffle: () => this.refreshLibraryMosaic(),
      onReset: () => this.resetLibraryLayout(),
      onDone: () => { this.libraryDiyOpen = false; }
    })
  }
  /** 每次进入一个新列表都清空列表工具状态，避免把上一个歌单的搜索/排序带到下一个。 */
  private resetListTools(): void {
    this.listSearchOpen = false;
    this.listQuery = '';
    this.listSortMode = 'added';
    this.manualOrder = [];
    this.orderOpen = false;
    this.orderSongs = [];
  }
  private listBaseSongs(): Song[] {
    if (this.openedPlaylist?.kind === 'local') return this.localTracks;
    return this.openedPlaylist?.songs ?? [];
  }
  /** 列表内搜索 + 排序（添加顺序/歌名/歌手/专辑/手动）。 */
  private arrangedSongs(songs: Song[], applyQuery: boolean = true): Song[] {
    const q = applyQuery ? this.listQuery : '';
    const mKey = this.listSortMode === 'manual' ? `${this.manualOrder.length}:${this.manualOrder[0] ?? ''}` : '';
    const key = `${this.listSortMode}|${q}|${mKey}|${songs.length}`;
    if (applyQuery) {
      if (this.arrangedMemoRef === songs && this.arrangedMemoKey === key) return this.arrangedMemoOut;
      const out = orderSongList(songs, this.listSortMode, this.manualOrder, q);
      this.arrangedMemoRef = songs;
      this.arrangedMemoKey = key;
      this.arrangedMemoOut = out;
      return out;
    }
    if (this.arrangedRawMemoRef === songs && this.arrangedRawMemoKey === key) return this.arrangedRawMemoOut;
    const out = orderSongList(songs, this.listSortMode, this.manualOrder, '');
    this.arrangedRawMemoRef = songs;
    this.arrangedRawMemoKey = key;
    this.arrangedRawMemoOut = out;
    return out;
  }
  private openManualOrder(): void {
    this.orderSongs = this.arrangedSongs(this.listBaseSongs());
    this.orderOpen = true;
  }
  private openManualOrderFor(songs: Song[]): void {
    this.orderSongs = this.arrangedSongs(songs);
    this.orderOpen = true;
  }
  private applyManualOrder(keys: string[]): void {
    const opened = this.openedPlaylist;
    if (opened && (this.canDeleteOpenedPlaylist() || opened.isFavorite)) {
      const updated = playlistReordered(opened, keys);
      this.playlists = this.playlists.map((item: MusicPlaylist) => item.id === updated.id ? updated : item);
      this.openedPlaylist = updated;
      this.manualOrder = [];
      this.listSortMode = 'added';
      this.orderOpen = false;
      this.save();
      this.triggerAutoSync();
      this.notify('已保存歌单自定义顺序', 1500);
      return;
    }
    this.manualOrder = keys;
    this.listSortMode = 'manual';
    this.orderOpen = false;
    this.notify('已按自定义顺序显示', 1500);
  }
  @Builder private listSearchBar() {
    Row({ space: 8 }) {
      Image($r('app.media.ic_search')).width(18).height(18).opacity(0.7)
      TextInput({ text: this.listQuery, placeholder: '搜索本列表' }).layoutWeight(1).height(40).fontSize(14)
        .fontColor(TEXT).placeholderColor(MUTED).backgroundColor(Color.Transparent).padding(0)
        .onChange((value: string) => { this.listQuery = value; })
      Text('取消').fontSize(13).fontColor(MUTED).padding({ left: 6, right: 2, top: 8, bottom: 8 })
        .onClick(() => { this.listSearchOpen = false; this.listQuery = ''; })
    }.width('100%').height(44).padding({ left: 14, right: 14 })
      .backgroundColor('#0DFFFFFF').borderRadius(16).border({ width: 1, color: '#14FFFFFF' })
  }
  private openLocalMusic(): void {
    this.resetListTools();
    try { this.libraryRestoreOffset = this.libraryScroller.currentOffset().yOffset; } catch (_) {}
    this.playlistReturnTab = '资料库'; this.playlistReturnFeed = ''; this.playlistReturnSearch = false;
    this.openedPlaylist = { id: 'local-hm', name: '本地音乐', kind: 'local', songs: this.localTracks,
      songIds: this.localTracks.map((song: Song) => songKey(song)), createdAt: 0, updatedAt: Date.now() };
    this.tab = '资料库'; this.discoveryCompact = false;
    setTimeout(() => { try { this.localScroller.scrollTo({ xOffset: 0, yOffset: 0 }); } catch (_) {} }, 0);
  }
  private async scanLocalMusic(): Promise<void> {
    if (this.localMusicBusy) return;
    this.localMusicBusy = true;
    try {
      const uris = await new picker.AudioViewPicker(getContext(this) as common.UIAbilityContext)
        .select({ maxSelectNumber: 500 });
      if (!uris.length) return;
      this.scanItems = uris.map((uri: string, index: number): LocalScanItem => {
        const name = decodeURIComponent(uri.substring(uri.lastIndexOf('/') + 1)) || `音频 ${index + 1}`;
        return { uri, name };
      });
      this.scanOpen = true;
    } catch (error) {
      this.error = `识别本地音频失败：${(error as Error).message}`;
    } finally {
      this.localMusicBusy = false;
    }
  }
  private async importLocalAudio(): Promise<void> {
    if (this.localMusicBusy) return;
    let uris: string[] = [];
    try {
      this.localMusicBusy = true;
      uris = await new picker.AudioViewPicker(getContext(this) as common.UIAbilityContext)
        .select({ maxSelectNumber: 500 });
    } catch (error) {
      this.error = `导入本地音频失败：${(error as Error).message}`;
    } finally {
      this.localMusicBusy = false;
    }
    if (uris.length) await this.addLocalUris(uris);
  }
  private closeScanDialog(): void {
    this.scanOpen = false;
    this.scanItems = [];
  }
  private confirmScan(uris: string[]): void {
    this.closeScanDialog();
    if (uris.length) this.addLocalUris(uris);
  }
  private async addLocalUris(uris: string[]): Promise<void> {
    if (this.localMusicBusy || !uris.length) return;
    this.localMusicBusy = true;
    this.notify(`正在添加 ${uris.length} 个音频…`, 2500);
    try {
      const added = await this.localMusic.addUris(uris);
      this.localTracks = this.localMusic.songs();
      if (this.openedPlaylist?.kind === 'local') {
        this.openedPlaylist = { id: this.openedPlaylist.id, name: this.openedPlaylist.name, kind: 'local',
          songs: this.localTracks, songIds: this.localTracks.map((song: Song) => songKey(song)),
          createdAt: this.openedPlaylist.createdAt, updatedAt: Date.now() };
      }
      this.notify(added > 0 ? `已添加 ${added} 首本地音乐` : '没有新增音频（可能已添加过）', 2500);
    } catch (error) {
      this.error = `添加本地音乐失败：${(error as Error).message}`;
    } finally {
      this.localMusicBusy = false;
    }
  }
  private isChartFeedItem(item: FeedPlaylist): boolean {
    if (item.kind === 'chart') return true;
    if (item.parts && item.parts.length > 0) return true;
    if (item.id === 'daily-30') return true;
    if ((this.homeFeed?.charts ?? []).some((c: FeedPlaylist) => c.id === item.id)) return true;
    if ((this.homeFeed?.bannerCharts ?? []).some((c: FeedPlaylist) => c.id === item.id)) return true;
    if (item.name && item.name.includes('榜')) return true;
    return false;
  }
  private async openFeedPlaylist(item: FeedPlaylist, autoplay: boolean = false, feedOffsetArg: number = -1, homeOffsetArg: number = -1): Promise<void> {
    this.resetListTools();
    this.playlistScroller = new Scroller();
    const returnTab = this.tab;
    const returnFeed = this.feedSection;
    const returnSearch = this.searchOpen;
    let feedOffset = feedOffsetArg;
    let homeOffset = homeOffsetArg;
    if (feedOffset < 0) { try { feedOffset = returnFeed ? this.feedScroller.currentOffset().yOffset : 0; } catch (_) { feedOffset = 0; } }
    if (homeOffset < 0) { try { homeOffset = returnFeed ? 0 : this.homeScroller.currentOffset().yOffset; } catch (_) { homeOffset = 0; } }
    if (item.id === 'daily-30') {
      // 每日三十首：进入详细列表（队列已在内存，秒开）；点卡片上的播放键则直接开播。
      const songs = this.homeFeed?.dailySongs ?? this.homeFeed?.newSongs.slice(0, 30) ?? [];
      if (!songs.length) { this.error = '每日推荐还没有内容'; return; }
      this.openedFeedLoading = false;
      const shell: MusicPlaylist = { id: 'daily-30', name: '每日三十首', kind: 'lx', songs, songIds: songs.map((song: Song) => songKey(song)), createdAt: Date.now(), updatedAt: Date.now(), preserveQueue: true };
      this.openedFeedSourceId = 'daily-30';
      this.playlistReturnTab = returnTab;
      this.playlistReturnFeed = returnFeed;
      this.playlistReturnSearch = returnSearch;
      this.playlistReturnFeedOffset = feedOffset;
      this.playlistReturnHomeOffset = homeOffset;
      this.openedPlaylist = shell;
      this.libraryRestoreOffset = 0;
      this.feedSection = '';
      this.tab = '资料库';
      this.discoveryCompact = false;
      if (autoplay) this.playSong(songs[0], songs);
      return;
    }
    if (item.request && !item.source) {
      // 分类入口：注入对应板块（按平台拉取该分类歌单），复用 feedSection 的加载与返回。
      const sectionId = 'category-' + item.id;
      const feed = this.homeFeed;
      if (feed && !(feed.sections ?? []).some((section: FeedSection) => section.id === sectionId)) {
        feed.sections = [...(feed.sections ?? []), { id: sectionId, title: item.name, kind: 'playlist', items: [], request: item.request }];
      }
      this.openFeedSection(sectionId);
      return;
    }
    // 先跳转出歌单壳（立即响应），歌曲在后台装载；失败退回来源页并报错。
    const isChart = this.isChartFeedItem(item);
    const shell: MusicPlaylist = { id: `feed-${item.id}`, name: item.name, kind: 'lx', songs: [], songIds: [], customCover: item.cover || '', createdAt: Date.now(), updatedAt: Date.now(), preserveQueue: isChart };
    this.openedFeedSourceId = item.id;
    this.playlistReturnTab = returnTab;
    this.playlistReturnFeed = returnFeed;
    this.playlistReturnSearch = returnSearch;
    this.playlistReturnFeedOffset = feedOffset;
    this.playlistReturnHomeOffset = homeOffset;
    this.openedPlaylist = shell;
    this.openedFeedLoading = true;
    this.libraryRestoreOffset = 0;
    this.feedSection = '';
    this.tab = '资料库';
    this.discoveryCompact = false;
    try {
      let songs: Song[] = [];
      if (item.parts && item.parts.length) {
        songs = await loadMergedChartSongs(this.host, item);
      } else if (item.source === 'hw' || item.source === 'huawei') {
        songs = await huaweiMusic.entityTracks(item.id, item.kind ?? 'album');
      } else if (item.source) {
        const result = await platformFeedSongs(this.host, item);
        if (result.warning) this.message = result.warning;
        songs = result.items;
      } else {
        songs = await loadFeedPlaylistSongs(item.id, (count: number) => { this.message = `${count} 首歌曲的平台资料暂不可获取，已显示其余全部歌曲`; });
      }
      if (!songs.length) { this.error = '歌单暂时没有可播放歌曲'; this.openedPlaylist = null; this.openedFeedSourceId = ''; this.openedFeedLoading = false; this.tab = returnTab; this.feedSection = returnFeed; return; }
      shell.songs = songs; shell.songIds = songs.map((song: Song) => songKey(song)); shell.updatedAt = Date.now();
      this.openedPlaylist = shell;
      this.openedFeedLoading = false;
      if (autoplay) this.playSong(songs[0], songs);
      // 卡片上的数量与实际歌曲数对齐（跨平台去重/截断后可能少于标称之和）。
      const feed = this.homeFeed;
      if (feed) {
        let touched = false;
        const patch = (list: FeedPlaylist[]): FeedPlaylist[] => list.map((entry: FeedPlaylist): FeedPlaylist => {
          if (entry.id !== item.id) return entry;
          touched = true;
          const patched: FeedPlaylist = { id: entry.id, name: entry.name, cover: entry.cover, count: songs.length, playCount: entry.playCount };
          if (entry.source !== undefined) patched.source = entry.source;
          if (entry.kind !== undefined) patched.kind = entry.kind;
          if (entry.period !== undefined) patched.period = entry.period;
          if (entry.parts !== undefined) patched.parts = entry.parts;
          if (entry.request !== undefined) patched.request = entry.request;
          return patched;
        });
        const nextCharts = patch(feed.charts ?? []);
        const nextSections = (feed.sections ?? []).map((section: FeedSection): FeedSection => ({ id: section.id, title: section.title, kind: section.kind, items: patch(section.items), error: section.error, request: section.request }));
        if (touched) this.homeFeed = { source: feed.source, sections: nextSections, playlists: nextSections.find((section: FeedSection) => section.id === 'playlists')?.items ?? feed.playlists, newSongs: feed.newSongs, charts: nextCharts, similar: feed.similar, daily: feed.daily, dailySongs: feed.dailySongs };
      }
    } catch (error) {
      this.error = `歌单加载失败：${(error as Error).message}`;
      this.openedPlaylist = null; this.openedFeedSourceId = ''; this.openedFeedLoading = false; this.tab = returnTab; this.feedSection = returnFeed;
    }
  }
  // A feed playlist is a library-looking detail, but Back must restore the page it
  // was opened from (home section or a chart list), not strand the user in 资料库.
  private rememberPlaylistContext(): void {
    this.playlistReturnTab = this.tab;
    this.playlistReturnFeed = this.feedSection;
    this.playlistReturnSearch = this.searchOpen;
    this.playlistReturnFeedOffset = 0;
    this.playlistReturnHomeOffset = 0;
    if (this.feedSection) {
      try { this.playlistReturnFeedOffset = this.feedScroller.currentOffset().yOffset; } catch (_) {}
    } else {
      try { this.playlistReturnHomeOffset = this.homeScroller.currentOffset().yOffset; } catch (_) {}
    }
  }
  private restoreSettings(): void {
    this.restoringSettings = true;
    let shouldSaveMosaic = false;
    try {
      const appearance = this.settings['lxmine_appearance'];
      this.appearance = typeof appearance === 'string' && ['dark', 'light', 'system'].includes(appearance) ? appearance : 'system';
      this.applyAppearance();
      this.lyricPrefs = lyricPreferences(JSON.stringify(this.settings['lxmine_lyrics'] ?? {}));
      this.updateStageTranslations();
      this.resumeOnStartup = this.settings['lxmine_resume_on_startup'] === true;
      this.downloadSyncLyrics = this.settings['lxmine_download_sync_lyrics'] === true;
      this.downloads.syncLyricsEnabled = this.downloadSyncLyrics;
      this.gripEnabled = this.gripSupported && this.settings['lxlia_grip_enabled'] === true;
      this.allowLandscapeLocked = this.settings['lxmine_allow_landscape_locked'] !== false
        && this.settings['lxmine_allow_landscape_when_locked'] !== false;
      this.mixWithOthers = this.settings['lxmine_mix_with_others'] === true;
      this.player.setMixWithOthers(this.mixWithOthers);
      this.refreshAlgoDoubleTap = this.settings['lxmine_refresh_algo_double_tap'] !== false;
      this.lanAutoSync = this.settings['lxmine_lan_auto_sync'] === true;
      this.lanHandoffEnabled = this.settings['lxmine_lan_handoff_island'] !== false;
      this.systemHandoff = !isHarmonyPc() && this.settings['lxmine_handoff_presentation'] === 'system';
      this.handoffNoticeBlocked = this.systemHandoff && !handoffNotificationsAllowed();
      const rawIslandPrefs = this.settings['lxmine_island_prefs'] as Record<string, Object> | undefined;
      if (rawIslandPrefs && typeof rawIslandPrefs === 'object') {
        const alignVal = String(rawIslandPrefs['align'] ?? 'auto');
        this.islandAlign = (alignVal === 'left' || alignVal === 'center' || alignVal === 'right') ? alignVal : 'auto';
        this.islandWidthDelta = Math.max(-40, Math.min(120, Math.round(Number(rawIslandPrefs['widthDelta'] ?? 0) || 0)));
        this.islandHeightDelta = Math.max(-8, Math.min(24, Math.round(Number(rawIslandPrefs['heightDelta'] ?? 0) || 0)));
        this.islandOffsetX = Math.max(-80, Math.min(80, Math.round(Number(rawIslandPrefs['offsetX'] ?? 0) || 0)));
        this.islandOffsetY = Math.max(-16, Math.min(40, Math.round(Number(rawIslandPrefs['offsetY'] ?? 0) || 0)));
      }
      this.syncServer.setAutoSync(this.lanAutoSync);
      this.discovery?.setAutoSync(this.lanAutoSync);
      this.refreshLanHandoffCandidate();
      this.applyOrientation(this.showPlayer);
      this.startupAnimation = false;
      this.intro = false;
      const history = this.settings['lxlia_search_history'];
      if (Array.isArray(history)) this.searchHistory = history.filter((term: Object) => typeof term === 'string').map((term: Object) => term as string).slice(0, 10);
      this.foregroundChanged();
      const quality = this.settings['lxlia_audio_quality'];
      if (typeof quality === 'string' && ['128k', '320k', 'flac', 'flac24bit'].includes(quality)) this.quality = quality;
      const rawQualityPrefs = this.settings['lxmine_quality_prefs'];
      const normalizedPrefs = normalizeQualityPrefsMap(
        rawQualityPrefs && typeof rawQualityPrefs === 'object' ? (rawQualityPrefs as Record<string, string>) : null,
        this.quality
      );
      this.qualityPrefs = normalizedPrefs;
      this.qualityPrefsJson = JSON.stringify(normalizedPrefs);
      const rawSmartCache = this.settings['lxmine_smart_stage_cache'];
      if (rawSmartCache && typeof rawSmartCache === 'object') {
        const parsedCache = rawSmartCache as SmartStageCache;
        if (typeof parsedCache.catalogSignature === 'string' && parsedCache.choices && typeof parsedCache.choices === 'object') {
          this.smartStageCache = parsedCache;
        }
      }
      const style = this.settings['lxlia_native_style'];
      if (typeof style === 'string' && MINE_RADIO_MODES.some((mode: MineRadioMode) => mode.id === style)) this.styleName = style;
      const rawFx = this.settings['lxmine_audio_fx'];
      if (rawFx && typeof rawFx === 'object') {
        this.audioFx = normalizeAudioFxConfig(rawFx as Partial<AudioFxConfig>);
        this.player.setAudioEffect(this.audioFx);
      }
      if (normalizedPrefs['hw'] === 'spatial' &&
        (this.audioFx.spatial || this.audioFx.spatialMode !== 'off' || !this.player.canUseHuaweiSpatial())) {
        normalizedPrefs['hw'] = 'flac';
        this.qualityPrefs = normalizedPrefs;
        this.qualityPrefsJson = JSON.stringify(normalizedPrefs);
        this.settings['lxmine_quality_prefs'] = normalizedPrefs;
      }
      this.autoMixEnabled = this.settings['lxmine_automix'] === true;
      this.playPauseFadeEnabled = this.settings['lxmine_play_pause_fade'] !== false;
      this.player.setPlayPauseFade(this.playPauseFadeEnabled);
      this.stageResetCameraOnSong = this.settings['lxmine_stage_reset_camera'] !== false;
      this.boostImmersive = !this.nativeExquisiteMaterial && this.settings['lxmine_boost_immersive'] === true;
      AppStorage.setOrCreate('lxmineBoostImmersive', this.boostImmersive);
      logMaterialCapabilities(this.boostImmersive);
      this.bluetoothCarLyricsEnabled = this.settings['lxmine_bt_car_lyrics'] === true;
      const rawBtMode = this.settings['lxmine_bt_car_lyrics_mode'];
      this.bluetoothCarLyricsMode = rawBtMode === 'artist' ? 'artist' : (rawBtMode === 'combined' ? 'combined' : 'title');
      this.player.setBluetoothCarLyrics(this.bluetoothCarLyricsEnabled, this.bluetoothCarLyricsMode);
      const rawDisliked = this.settings['lxmine_disliked_keys'];
      if (Array.isArray(rawDisliked)) {
        this.dislikedKeys = rawDisliked.filter((v: Object) => typeof v === 'string').map((v: Object) => v as string).slice(0, 600);
      }
      const rawBlocked = this.settings['lxmine_blocked_artists'];
      if (Array.isArray(rawBlocked)) {
        const list: string[] = [];
        const seenNorm = new Set<string>();
        for (const item of (rawBlocked as Object[])) {
          if (typeof item !== 'string') continue;
          const clean = (item as string).trim();
          const norm = normArtistToken(clean);
          if (clean && norm && !seenNorm.has(norm)) { seenNorm.add(norm); list.push(clean); }
        }
        this.blockedArtists = list.slice(0, 200);
      }
      const rawHabits = this.settings['lxmine_artist_habits'];
      if (typeof rawHabits === 'string' && rawHabits.length > 0) {
        importHabitState(rawHabits);
      }
      this.sleepFinishSong = this.settings['lxmine_sleep_finish_song'] === true;
      const savedVol = this.settings['lxmine_volume'];
      if (typeof savedVol === 'number' && Number.isFinite(savedVol)) {
        this.volume = Math.max(0, Math.min(1, savedVol));
        if (this.volume > 0.01) this.preMuteVolume = this.volume;
        this.player.setVolume(this.volume);
      }
      this.shortcutsEnabled = this.settings['lxmine_shortcuts_enabled'] !== false;
      const rawShortcuts = this.settings['lxmine_shortcuts'];
      if (rawShortcuts && typeof rawShortcuts === 'object') {
        this.shortcuts = normalizeShortcutBindings(rawShortcuts as Record<string, Object>);
      } else {
        this.shortcuts = defaultShortcutBindings();
      }
      const bgOp = this.settings['lxmine_stage_bg_opacity'];
      if (typeof bgOp === 'number' && Number.isFinite(bgOp)) this.stageBgOpacity = Math.max(0, Math.min(1, bgOp));
      const bgMd = this.settings['lxmine_stage_bg_mode'];
      if (typeof bgMd === 'string') this.stageBgMode = normalizeBgMode(bgMd);
      const bgBl = this.settings['lxmine_stage_bg_blur'];
      if (typeof bgBl === 'number' && Number.isFinite(bgBl)) this.stageBgBlur = Math.max(0, Math.min(24, Math.round(bgBl)));
      const bgSc = this.settings['lxmine_stage_bg_scale'];
      if (typeof bgSc === 'number' && Number.isFinite(bgSc)) this.stageBgScale = Math.max(1.0, Math.min(1.6, bgSc));
      const pageBgOp = this.settings['lxmine_page_bg_opacity'];
      if (typeof pageBgOp === 'number' && Number.isFinite(pageBgOp)) this.pageBgOpacity = Math.max(0.1, Math.min(0.85, pageBgOp));
      const pageBgMd = this.settings['lxmine_page_bg_mode'];
      if (typeof pageBgMd === 'string') this.pageBgMode = normalizeBgMode(pageBgMd);
      const pageBgBl = this.settings['lxmine_page_bg_blur'];
      if (typeof pageBgBl === 'number' && Number.isFinite(pageBgBl)) this.pageBgBlur = Math.max(0, Math.min(24, Math.round(pageBgBl)));
      const pageBgSc = this.settings['lxmine_page_bg_scale'];
      if (typeof pageBgSc === 'number' && Number.isFinite(pageBgSc)) this.pageBgScale = Math.max(1.0, Math.min(1.6, pageBgSc));
      this.loadCustomStageBgImage();
      this.loadCustomPageBgImage();
      const mode = this.settings['lxlia_play_mode'];
      const platform=this.settings['lxmine_home_platform'];if(typeof platform==='string'&&['wy','tx','kw','kg'].includes(platform))this.homePlatform=platform;
      if (typeof mode === 'string' && ['列表循环', '单曲循环', '随机播放', '顺序播放'].includes(mode)) this.mode = mode;
      const savedDlDir = this.settings['lxmine_download_dir_path'];
      if (typeof savedDlDir === 'string') this.downloadDirPath = savedDlDir;
      this.desktopLyrics = isHarmonyPc() && this.settings['lxmine_desktop_lyrics'] === true;
      this.desktopLyricsLocked = this.settings['lxmine_desktop_lyrics_locked'] === true;
      this.desktopLyricShowTranslation = this.settings['lxmine_desktop_lyric_show_translation'] !== false;
      this.desktopLyricShowRomaji = this.settings['lxmine_desktop_lyric_show_romaji'] !== false;
      this.mobileDesktopLyrics = !isHarmonyPc() && this.settings['lxmine_mobile_desktop_lyrics'] === true;
      this.mobileDesktopLyricsLocked = this.settings['lxmine_mobile_desktop_lyrics_locked'] === true;
      const dlSize = this.settings['lxmine_desktop_lyric_size'];
      if (typeof dlSize === 'number' && Number.isFinite(dlSize)) this.desktopLyricSize = Math.max(0.72, Math.min(1.55, dlSize));
      const dlLines = this.settings['lxmine_desktop_lyric_lines'];
      if (typeof dlLines === 'number' && [1, 2, 3, 5].includes(Math.round(dlLines))) this.desktopLyricLines = Math.round(dlLines);
      const dlColorMode = this.settings['lxmine_desktop_lyric_color_mode'];
      if (typeof dlColorMode === 'string' && ['cover-solid', 'cover-gradient', 'custom-solid', 'custom-gradient'].includes(dlColorMode)) {
        this.desktopLyricColorMode = dlColorMode;
      }
      const dlColor = this.settings['lxmine_desktop_lyric_color'];
      if (typeof dlColor === 'string' && /^#[0-9a-f]{6}$/i.test(dlColor)) this.desktopLyricColor = dlColor;
      const dlColor2 = this.settings['lxmine_desktop_lyric_color2'];
      if (typeof dlColor2 === 'string' && /^#[0-9a-f]{6}$/i.test(dlColor2)) this.desktopLyricColor2 = dlColor2;
      const rawBounds = this.settings['lxmine_desktop_lyric_bounds'];
      if (rawBounds && typeof rawBounds === 'object') {
        const b = rawBounds as DesktopLyricBounds;
        if (Number.isFinite(b.x) && Number.isFinite(b.y) && Number.isFinite(b.width) && Number.isFinite(b.height) && b.width >= 360 && b.height >= 112) {
          this.desktopLyricBounds = { x: b.x, y: b.y, width: b.width, height: b.height };
        }
      }
      const wpBgOp = this.settings['lxmine_wallpaper_bg_opacity'];
      if (typeof wpBgOp === 'number' && Number.isFinite(wpBgOp)) this.wallpaperBgOpacity = Math.max(0, Math.min(1, wpBgOp));
      const wpAllOp = this.settings['lxmine_wallpaper_overall_opacity'];
      if (typeof wpAllOp === 'number' && Number.isFinite(wpAllOp)) this.wallpaperOverallOpacity = Math.max(0.25, Math.min(1, wpAllOp));
      const lyricOffset = this.settings['lxlia_lyric_offset'];
      if (typeof lyricOffset === 'number') this.lyricOffset = Math.max(-10000, Math.min(10000, lyricOffset));
      // 曲库拼贴只随机一次：种子落设置，之后每次启动复用同一排列。
      const mosaicSeed = this.settings['lxmine_mosaic_seed'];
      if (typeof mosaicSeed === 'number' && mosaicSeed > 0) this.libraryMosaicSeed = mosaicSeed;
      else {
        this.libraryMosaicSeed = Math.floor(Math.random() * 0x7fffffff) + 1;
        this.settings['lxmine_mosaic_seed'] = this.libraryMosaicSeed;
        shouldSaveMosaic = true;
      }
      const viewModeV2 = this.settings['lxmine_library_view_mode_v2'];
      if (viewModeV2 === 'mosaic' || viewModeV2 === 'list') {
        this.libraryViewMode = viewModeV2 as string;
      } else {
        this.libraryViewMode = 'list';
        this.settings['lxmine_library_view_mode_v2'] = 'list';
        this.settings['lxmine_library_view_mode'] = 'list';
        shouldSaveMosaic = true;
      }
      const rawLibOrder = this.settings['lxmine_library_order'];
      if (Array.isArray(rawLibOrder)) {
        this.libraryOrder = rawLibOrder.filter((v: Object) => typeof v === 'string').map((v: Object) => v as string);
        this.libraryOrderJson = JSON.stringify(this.libraryOrder);
      }
      const rawHiddenHome = this.settings['lxmine_hidden_home_sections'];
      if (Array.isArray(rawHiddenHome)) {
        this.hiddenHomeSections = rawHiddenHome.filter((v: Object) => typeof v === 'string').map((v: Object) => v as string);
        this.hiddenHomeSectionsJson = JSON.stringify(this.hiddenHomeSections);
      }
      const rawLibShapes: Object | undefined = this.settings['lxmine_library_shapes'];
      if (typeof rawLibShapes === 'string') {
        const shapeStr = rawLibShapes as string;
        if (shapeStr.length > 0) {
          try {
            const parsed = JSON.parse(shapeStr) as Record<string, string>;
            if (parsed && typeof parsed === 'object') {
              this.libraryShapes = parsed;
              this.libraryShapesJson = JSON.stringify(parsed);
            }
          } catch (_) {}
        }
      } else if (rawLibShapes && typeof rawLibShapes === 'object') {
        const map: Record<string, string> = {};
        const obj = rawLibShapes as Record<string, Object>;
        for (const k of Object.keys(obj)) {
          if (typeof obj[k] === 'string' && (obj[k] as string).length > 0) map[k] = obj[k] as string;
        }
        this.libraryShapes = map;
        this.libraryShapesJson = JSON.stringify(map);
      }
    } finally {
      this.restoringSettings = false;
    }
    this.updateSmartStage(false);
    const eff = this.effectiveStyleName();
    this.previousStyle = eff;
    this.syncDynamicStageReady();
    if (this.showPlayer) this.mountPlaybackStage();
    this.syncTimelineStageDark();
    if (isHarmonyPc() && this.desktopLyrics) {
      this.pcWindow.setDesktopLyrics(true, this.desktopLyricsLocked, this.desktopLyricBounds, this.desktopLyricLines).catch(() => {});
      this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true);
    } else if (!isHarmonyPc() && this.mobileDesktopLyrics) {
      this.player.setSystemDesktopLyrics(true, this.mobileDesktopLyricsLocked).catch(() => {});
    }
    if (shouldSaveMosaic && this.storeReady) this.save();
  }
  private async persist(): Promise<void> {
    if (!this.storeReady || this.restoringSettings) return;
    if (this.persistRunning) {
      this.persistDirty = true;
      await new Promise<void>((resolve) => { this.persistWaiters.push(resolve); });
      return;
    }
    this.persistRunning = true;
    try {
      do {
        this.persistDirty = false;
        this.settings['lxmine_lyrics'] = this.lyricPrefs;
        this.settings['lxmine_resume_on_startup'] = this.resumeOnStartup;
        this.settings['lxmine_download_sync_lyrics'] = this.downloadSyncLyrics;
        this.settings['lxmine_allow_landscape_locked'] = this.allowLandscapeLocked;
        this.settings['lxmine_mix_with_others'] = this.mixWithOthers;
        this.settings['lxmine_refresh_algo_double_tap'] = this.refreshAlgoDoubleTap;
        this.settings['lxmine_lan_auto_sync'] = this.lanAutoSync;
        this.settings['lxmine_lan_handoff_island'] = this.lanHandoffEnabled;
        if (!isHarmonyPc()) this.settings['lxmine_handoff_presentation'] = this.systemHandoff ? 'system' : 'simulated';
        const islandPrefsObj: Record<string, Object> = {
          'align': this.islandAlign,
          'widthDelta': this.islandWidthDelta,
          'heightDelta': this.islandHeightDelta,
          'offsetX': this.islandOffsetX,
          'offsetY': this.islandOffsetY,
        };
        this.settings['lxmine_island_prefs'] = islandPrefsObj;
        this.settings['lxmine_home_platform']=this.homePlatform;
        this.settings['lxmine_appearance'] = this.appearance;
        this.settings['lxmine_boost_immersive'] = this.boostImmersive;
        this.settings['lxmine_bt_car_lyrics'] = this.bluetoothCarLyricsEnabled;
        this.settings['lxmine_bt_car_lyrics_mode'] = this.bluetoothCarLyricsMode;
        this.settings['lxlia_grip_enabled'] = this.gripEnabled;
        this.settings['lxlia_startup_animation'] = this.startupAnimation;
        this.settings['lxlia_audio_quality'] = this.quality;
        this.settings['lxmine_quality_prefs'] = this.qualityPrefs;
        this.settings['lxlia_native_style'] = this.styleName;
        this.settings['lxmine_audio_fx'] = this.audioFx;
        this.settings['lxmine_automix'] = this.autoMixEnabled;
        this.settings['lxmine_play_pause_fade'] = this.playPauseFadeEnabled;
        this.settings['lxmine_stage_reset_camera'] = this.stageResetCameraOnSong;
        this.settings['lxmine_disliked_keys'] = this.dislikedKeys;
        this.settings['lxmine_blocked_artists'] = this.blockedArtists;
        this.settings['lxmine_artist_habits'] = exportHabitState();
        this.settings['lxmine_sleep_finish_song'] = this.sleepFinishSong;
        this.settings['lxmine_shortcuts_enabled'] = this.shortcutsEnabled;
        this.settings['lxmine_shortcuts'] = this.shortcuts;
        this.settings['lxmine_smart_stage_cache'] = this.smartStageCache;
        this.settings['lxmine_stage_bg_opacity'] = this.stageBgOpacity;
        this.settings['lxmine_stage_bg_mode'] = this.stageBgMode;
        this.settings['lxmine_stage_bg_blur'] = this.stageBgBlur;
        this.settings['lxmine_stage_bg_scale'] = this.stageBgScale;
        this.settings['lxmine_page_bg_opacity'] = this.pageBgOpacity;
        this.settings['lxmine_page_bg_mode'] = this.pageBgMode;
        this.settings['lxmine_page_bg_blur'] = this.pageBgBlur;
        this.settings['lxmine_page_bg_scale'] = this.pageBgScale;
        this.settings['lxmine_download_dir_path'] = this.downloadDirPath;
        this.settings['lxmine_desktop_lyrics'] = this.desktopLyrics;
        this.settings['lxmine_desktop_lyrics_locked'] = this.desktopLyricsLocked;
        this.settings['lxmine_desktop_lyric_show_translation'] = this.desktopLyricShowTranslation;
        this.settings['lxmine_desktop_lyric_show_romaji'] = this.desktopLyricShowRomaji;
        this.settings['lxmine_mobile_desktop_lyrics'] = this.mobileDesktopLyrics;
        this.settings['lxmine_mobile_desktop_lyrics_locked'] = this.mobileDesktopLyricsLocked;
        this.settings['lxmine_desktop_lyric_size'] = this.desktopLyricSize;
        this.settings['lxmine_desktop_lyric_lines'] = this.desktopLyricLines;
        this.settings['lxmine_desktop_lyric_color_mode'] = this.desktopLyricColorMode;
        this.settings['lxmine_desktop_lyric_color'] = this.desktopLyricColor;
        this.settings['lxmine_desktop_lyric_color2'] = this.desktopLyricColor2;
        this.settings['lxmine_volume'] = this.volume;
        if (this.desktopLyricBounds) this.settings['lxmine_desktop_lyric_bounds'] = this.desktopLyricBounds;
        this.settings['lxmine_wallpaper_bg_opacity'] = this.wallpaperBgOpacity;
        this.settings['lxmine_wallpaper_overall_opacity'] = this.wallpaperOverallOpacity;
        this.settings['lxmine_library_view_mode'] = this.libraryViewMode;
        this.settings['lxmine_library_view_mode_v2'] = this.libraryViewMode;
        this.settings['lxmine_library_order'] = this.libraryOrder;
        this.settings['lxmine_hidden_home_sections'] = this.hiddenHomeSections;
        this.settings['lxmine_library_shapes'] = this.libraryShapes;
        this.settings['lxlia_play_mode'] = this.mode; this.settings['lxlia_lyric_offset'] = this.lyricOffset;
        const data: AppData = { sourceScript: this.sources.find((source: SyncSourcePayload) => source.id === this.activeId)?.script ?? '',
          sourcesJson: JSON.stringify(this.sources), activeSourceId: this.activeId, settingsJson: JSON.stringify(this.settings), playlistsJson: JSON.stringify(this.playlists) };
        await saveAppData(data);
      } while (this.persistDirty && !this.disposed);
    } finally {
      this.persistRunning = false;
      const waiters = this.persistWaiters.splice(0, this.persistWaiters.length);
      for (let i = 0; i < waiters.length; i += 1) waiters[i]();
    }
  }
  private stageBgFilePath(): string {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    return ctx ? `${ctx.filesDir}/custom_stage_bg.dataurl` : '';
  }
  private loadCustomStageBgImage(): void {
    const path = this.stageBgFilePath();
    if (!path) return;
    try {
      if (fileIo.accessSync(path)) {
        const text = fileIo.readTextSync(path);
        if (text && text.startsWith('data:image/')) this.stageBgImage = text;
      }
    } catch (_) {}
  }
  private async pickStageBgImage(): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (!ctx) return;
    let file: fileIo.File | null = null;
    try {
      const docPicker = new picker.DocumentViewPicker(ctx);
      const opts = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 1;
      opts.fileSuffixFilters = ['.jpg', '.jpeg', '.png', '.webp'];
      const uris = await docPicker.select(opts);
      if (!uris || !uris.length) return;
      const uri = uris[0];
      file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      const stat = fileIo.statSync(file.fd);
      if (stat.size <= 0 || stat.size > 12 * 1024 * 1024) {
        this.notify('图片不能超过 12MB');
        return;
      }
      const bytes = new ArrayBuffer(stat.size);
      fileIo.readSync(file.fd, bytes);
      const lower = uri.toLowerCase();
      const mime = lower.endsWith('.png') ? 'image/png' : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
      const dataUrl = `data:${mime};base64,${buffer.from(bytes).toString('base64')}`;
      const target = this.stageBgFilePath();
      if (target) {
        const out = fileIo.openSync(target, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY);
        try { fileIo.writeSync(out.fd, dataUrl); } finally { fileIo.closeSync(out.fd); }
      }
      this.stageBgImage = dataUrl;
      this.notify('已更新播放页自定义背景图');
    } catch (_) {
      this.notify('选择背景图失败');
    } finally {
      if (file) { try { fileIo.closeSync(file.fd); } catch (_) {} }
    }
  }
  private clearStageBgImage(): void {
    const path = this.stageBgFilePath();
    if (path) { try { if (fileIo.accessSync(path)) fileIo.unlinkSync(path); } catch (_) {} }
    this.stageBgImage = '';
    this.notify('已恢复默认专辑封面背景');
  }
  private pageBgFilePath(): string {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    return ctx ? `${ctx.filesDir}/custom_page_bg.dataurl` : '';
  }
  private loadCustomPageBgImage(): void {
    const path = this.pageBgFilePath();
    if (!path) return;
    try {
      if (fileIo.accessSync(path)) {
        const text = fileIo.readTextSync(path);
        if (text && text.startsWith('data:image/')) this.pageBgImage = text;
      }
    } catch (_) {}
  }
  private async pickPageBgImage(): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (!ctx) return;
    let file: fileIo.File | null = null;
    try {
      const docPicker = new picker.DocumentViewPicker(ctx);
      const opts = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 1;
      opts.fileSuffixFilters = ['.jpg', '.jpeg', '.png', '.webp'];
      const uris = await docPicker.select(opts);
      if (!uris || !uris.length) return;
      const uri = uris[0];
      file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      const stat = fileIo.statSync(file.fd);
      if (stat.size <= 0 || stat.size > 12 * 1024 * 1024) {
        this.notify('图片不能超过 12MB');
        return;
      }
      const bytes = new ArrayBuffer(stat.size);
      fileIo.readSync(file.fd, bytes);
      const lower = uri.toLowerCase();
      const mime = lower.endsWith('.png') ? 'image/png' : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
      const dataUrl = `data:${mime};base64,${buffer.from(bytes).toString('base64')}`;
      const target = this.pageBgFilePath();
      if (target) {
        const out = fileIo.openSync(target, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY);
        try { fileIo.writeSync(out.fd, dataUrl); } finally { fileIo.closeSync(out.fd); }
      }
      this.pageBgImage = dataUrl;
      this.notify('已更新非播放页自定义背景');
    } catch (_) {
      this.notify('选择背景图失败');
    } finally {
      if (file) { try { fileIo.closeSync(file.fd); } catch (_) {} }
    }
  }
  private clearPageBgImage(): void {
    const path = this.pageBgFilePath();
    if (path) { try { if (fileIo.accessSync(path)) fileIo.unlinkSync(path); } catch (_) {} }
    this.pageBgImage = '';
    this.notify('已恢复非播放页默认背景');
  }
  private saveDebounceTimer: number = -1;
  private save(): void {
    if (!this.storeReady || this.restoringSettings) return;
    // 合并高频连点产生的批量持久化，杜绝短时间内并发多次 MB 级 JSON.stringify + preferences.flush 卡死主线程。
    this.scheduleSave(180);
  }
  private scheduleSave(delayMs: number = 260): void {
    clearTimeout(this.saveDebounceTimer);
    this.saveDebounceTimer = setTimeout(() => {
      if (!this.disposed && this.storeReady && !this.restoringSettings) {
        this.persist().catch((error: Error) => { this.error = `保存失败：${error.message}`; });
      }
    }, delayMs);
  }
  private sourceFromScript(script: string): SyncSourcePayload {
    const name = script.match(/@name\s+([^\r\n*]+)/)?.[1]?.trim() || '自定义音源';
    return { id: `harmony-source-${Date.now()}-${Math.random().toString(36).slice(2, 10)}`, name, script, description: '', author: '', version: '', homepage: '', allowShowUpdateAlert: false, importedAt: Date.now() };
  }
  private restoreSource(): void {
    const active = this.sources.find((source: SyncSourcePayload) => source.id === this.activeId) ?? this.sources[0];
    if (this.hostReady && this.storeReady && active && !this.sourceReady && !this.sourceActivation) {
      this.activate(active, true);
    }
  }
  private sourceActivation: Promise<void> | null = null;
  private activationGeneration: number = 0;
  private activate(source: SyncSourcePayload, silent: boolean = false): Promise<void> {
    const activation = this.activateSource(source, ++this.activationGeneration, silent);
    this.sourceActivation = activation;
    activation.finally(() => { if (this.sourceActivation === activation) this.sourceActivation = null; });
    return activation;
  }
  private async activateSource(source: SyncSourcePayload, generation: number, silent: boolean = false): Promise<void> {
    this.sourceReady = false;
    const queue: SyncSourcePayload[] = silent
      ? [source].concat(this.sources.filter((item: SyncSourcePayload) => item.id !== source.id))
      : [source];
    for (const candidate of queue) {
      if (generation !== this.activationGeneration || this.disposed) return;
      try {
        await this.host.loadSource(candidate.script, { name: candidate.name, description: candidate.description, author: candidate.author, version: candidate.version, homepage: candidate.homepage });
        if (generation !== this.activationGeneration || this.disposed) return;
        this.activeId = candidate.id ?? '';
        this.sourceReady = true;
        this.save();
        if (!silent) this.message = `已启用「${candidate.name}」`;
        this.restorePlaybackIfReady();
        return;
      } catch (error) {
        console.warn(`[ActivateSource] ${candidate.name}: ${(error as Error).message}`);
      }
    }
  }
  private removeSearchHistory(words: string[]): void {
    if (!words.length) return;
    const drop = new Set<string>(words);
    const next = this.searchHistory.filter((term: string) => !drop.has(term));
    this.getUIContext().animateTo({ curve: curves.springMotion(0.38, 0.86) }, () => {
      this.searchHistory = next;
      this.searchHistorySelected = this.searchHistorySelected.filter((term: string) => !drop.has(term));
      if (!next.length) {
        this.searchHistoryManage = false;
        this.searchHistorySelected = [];
      }
    });
    this.settings['lxlia_search_history'] = next;
    this.save();
  }
  private toggleSearchHistorySelected(word: string): void {
    if (this.searchHistorySelected.includes(word)) {
      this.searchHistorySelected = this.searchHistorySelected.filter((term: string) => term !== word);
    } else {
      this.searchHistorySelected = [...this.searchHistorySelected, word];
    }
  }
  private setSearchHistoryManage(on: boolean, preselect: string[] = []): void {
    this.getUIContext().animateTo({ curve: curves.springMotion(0.38, 0.86) }, () => {
      this.searchHistoryManage = on;
      this.searchHistorySelected = on ? preselect : [];
    });
  }
  private async search(more: boolean = false): Promise<void> {
    try { this.getUIContext().getFocusController().clearFocus(); } catch (_) {}
    if (more) return;
    const query = more ? this.submitted : this.keyword.trim(); if (!query) return;
    if (!more) {
      this.searchHistory = [query, ...this.searchHistory.filter((term: string) => term !== query)].slice(0, 10);
      this.settings['lxlia_search_history'] = this.searchHistory;
      this.save();
    }
    const token = ++this.searchToken, platform = this.platform, page = more ? this.page + 1 : 1;
    this.searchOpen = true; this.openedEntity = null; this.loading = true; this.error = '';
    if (!more) { this.results = []; this.entities = []; this.searchProgressAt = 0; }
    try {
      if (this.searchKind !== 'music') {
        const response = await searchCatalogue(this.host, platform, this.searchKind, query, page,()=>token!==this.searchToken||this.disposed,(items: CatalogueEntity[], total: number) => {
          if (token !== this.searchToken || this.disposed) return;
          if (Date.now() - this.searchProgressAt < 600) return;
          this.searchProgressAt = Date.now();
          this.entities = items; this.submitted = query; this.message = `已获取 ${items.length} 条，正在自动获取其余结果…`;
        });
        if (token !== this.searchToken || this.disposed) return;
        this.entities = more ? this.entities.concat(response.items) : response.items;
        this.submitted = query; this.page = 1; this.hasMore = false;
        this.message = response.warning || ''; return;
      }
      const result = await searchAllLx(platform, query, (items:Song[],total:number)=>{
        if(token!==this.searchToken||this.disposed)return;
        if (Date.now() - this.searchProgressAt < 600) return;
        this.searchProgressAt = Date.now();
        this.results=items;this.submitted=query;this.message=`已获取 ${items.length} 条，正在自动获取其余结果…`;
      },()=>token!==this.searchToken||this.disposed);
      if (token !== this.searchToken || this.disposed) return;
      this.results = more ? this.results.concat(result.items) : result.items;
      this.submitted = query; this.page = 1; this.hasMore = false;
      this.message = result.warning || `共 ${result.items.length} 条结果`;
      if (!this.results.length) this.message = '没有找到歌曲，试试其他关键词或平台';
      if (this.hostReady && this.results.some((s: Song) => !s.coverUrl)) {
        hydrateSongCovers(this.host, this.results).then((covers: Map<string, string>) => {
          if (token !== this.searchToken || this.disposed || !covers.size) return;
          this.results = applyCoversToSongs(this.results, covers);
        }).catch(() => {});
      }
    } catch (error) { if (token === this.searchToken) this.error = `搜索失败：${(error as Error).message}`; }
    finally { if (token === this.searchToken) this.loading = false; }
  }
  private async openEntity(entity: CatalogueEntity): Promise<void> {
    try {
      if (entity.song) { await this.playSong(entity.song, [entity.song], 0, true, true, false); return; }
      this.loading = true;
      this.openedEntity = entity; this.entitySongs = [];
      if (entity.kind === 'songlist') {
        const lists = parsePlaylists(await this.host.importPlaylist(entity.id, entity.source), true);
        if (this.disposed || this.openedEntity?.id !== entity.id) return;
        const songs = lists[0]?.songs ?? [];
        this.entitySongs = songs;
        this.openedEntity = entity;
        this.message = songs.length ? `共 ${songs.length} 首歌曲` : '歌单暂时没有可播放歌曲';
        this.searchScroller.scrollTo({ xOffset: 0, yOffset: 0 });
        if (this.hostReady && songs.some((s: Song) => !s.coverUrl)) {
          hydrateSongCovers(this.host, songs.slice(0, 40)).then((covers: Map<string, string>) => {
            if (this.disposed || this.openedEntity?.id !== entity.id || !covers.size) return;
            this.entitySongs = applyCoversToSongs(this.entitySongs, covers);
          }).catch(() => {});
        }
        return;
      }
      const tracks = await catalogueTracks(this.host, entity, 1, (items: Song[], total: number) => {
        if (this.openedEntity?.id !== entity.id) return;
        this.entitySongs = items; this.message = `已获取 ${items.length} 首，正在自动获取其余歌曲…`;
      }, () => this.disposed || this.openedEntity?.id !== entity.id);
      if (this.disposed || this.openedEntity?.id !== entity.id) return;
      this.entitySongs = tracks.items; this.openedEntity = entity; this.message=tracks.warning||'';this.searchScroller.scrollTo({ xOffset: 0, yOffset: 0 });
    } catch (error) { this.error = (error as Error).message; }
    finally { this.loading = false; }
  }
  private async playSong(song: Song, queue: Song[], startMs: number = 0, autoPlay: boolean = true, fromSearch: boolean = false, playAllSearch: boolean = false, preserveQueue: boolean = false, fromAutoAdvance: boolean = false, preserveRoam: boolean = false, fromSoundfieldRemote: boolean = false, preferredBucket: string = '', bypassOffline: boolean = false, requestedSwitchQuality: string = ''): Promise<void> {
    if (!fromSoundfieldRemote && this.soundfieldState.mode === 'slave') {
      this.soundfield.sendRemotePlaySong(song);
      return;
    }
    if (!fromAutoAdvance) {
      this.consecutiveAutoSkipCount = 0;
      this.consecutiveMismatchSkips = 0;
    }
    if (!preserveRoam && this.roamMode) {
      if (this.selected) {
        const curDur = this.duration || this.selected.durationMs || 0;
        const curPos = Math.max(0, Math.floor(this.livePositionMs));
        this.roamLastSong = this.selected;
        this.roamLastPositionMs = (curDur > 5000 && curPos >= curDur - 2500) ? 0 : curPos;
        this.roamLastReasonText = this.roamReasonText;
      }
      this.roamMode = false;
      this.roamReasonText = '';
    } else if (preserveRoam) {
      this.roamLastSong = song;
      this.roamLastPositionMs = Math.max(0, Math.floor(startMs));
      this.roamLastReasonText = this.roamReasonText;
    }
    if (this.selected && songKey(this.selected) !== songKey(song) && this.listenAccumMs > 1500) {
      const dur = this.duration || this.selected.durationMs;
      const listened = this.listenAccumMs;
      const ratio = dur > 0 ? listened / dur : 0;
      const isEarlySkip = listened >= 1500 && listened < 20000 && dur > 45000 && ratio < 0.22;
      recordListenHabit(this.selected, listened, dur, false);
      this.reportListenScrobble(this.selected, listened, dur, false);
      if (isEarlySkip) this.pruneRoamPoolForArtist(this.selected.singer);
      this.habitDirtyEvents += 1;
      this.scheduleSave(1200);
      if (this.habitDirtyEvents >= 3) this.maybeRefreshHomeLive();
    }
    this.listenAccumMs = 0;
    this.listenLastTickAt = 0;
    this.listenTrackScrobbled = false;
    clearTimeout(this.assetRetryTimer);
    this.pendingPlayback = null;
    let local = (song.source === 'local' ? this.localMusic.pathFor(song) : '') || (bypassOffline ? '' : this.downloads.offline(song));
    if (!local && song.source === 'local') {
      const targetName = (song.name || '').trim().toLowerCase();
      const targetSinger = (song.singer || '').trim().toLowerCase();
      const matchedLocal = this.localMusic.songs().find((item: Song) => {
        const n = (item.name || '').trim().toLowerCase();
        if (!n || n !== targetName) return false;
        if (!targetSinger) return true;
        const s = (item.singer || '').trim().toLowerCase();
        return !s || s === targetSinger || s.includes(targetSinger) || targetSinger.includes(s);
      });
      if (matchedLocal) {
        local = this.localMusic.pathFor(matchedLocal);
      }
    }
    if (!local && this.sources.length === 0 && !platformAccounts.hasAnyPlaybackAccount()) { this.tab = '设置'; return; }
    let resolvedQueue = preserveRoam ? [song] : queue;
    let resolvedFromSearch = preserveRoam ? false : fromSearch;
    const shouldPreserve = !preserveRoam && ((fromSearch && !playAllSearch) || preserveQueue);
    if (shouldPreserve) {
      const targetKey = songKey(song);
      const mappedPlaylistId = (fromSearch && !playAllSearch) ? this.searchAddedPlaylistMap.get(targetKey) : undefined;
      let switchedToTarget = false;
      if (mappedPlaylistId) {
        const targetList = this.playlists.find((p: MusicPlaylist) => p.id === mappedPlaylistId);
        if (targetList && (targetList.songs ?? []).some((s: Song) => songKey(s) === targetKey)) {
          resolvedQueue = (targetList.songs ?? []).slice();
          resolvedFromSearch = false;
          switchedToTarget = true;
        }
      }
      if (!switchedToTarget) {
        if (this.queue.length > 0) {
          const existingIdx = this.queue.findIndex((s: Song) => songKey(s) === targetKey);
          if (existingIdx >= 0) {
            resolvedQueue = this.queue.slice();
          } else {
            const curKey = this.selected ? songKey(this.selected) : '';
            const curIdx = curKey ? this.queue.findIndex((s: Song) => songKey(s) === curKey) : -1;
            const insertAt = curIdx >= 0 ? curIdx + 1 : 0;
            const merged = this.queue.slice();
            merged.splice(insertAt, 0, song);
            resolvedQueue = merged;
          }
        } else {
          resolvedQueue = [song];
        }
      }
    }
    this.playingFromSearch = resolvedFromSearch;
    const nextSongKey = songKey(song);
    if (resolvedQueue !== this.queue) {
      const queueSet = new Set<string>(resolvedQueue.map((item: Song) => songKey(item)));
      this.upNextKeys = this.upNextKeys.filter((k: string) => k !== nextSongKey && queueSet.has(k));
    } else {
      this.upNextKeys = this.upNextKeys.filter((k: string) => k !== nextSongKey);
    }
    this.syncShuffleForQueue(resolvedQueue, nextSongKey);
    const token = ++this.playToken;
    const sameSongQualitySwitch = Boolean(preferredBucket && this.selected && songKey(this.selected) === nextSongKey);
    const intentId = this.player.beginSwitch(autoPlay, song);
    this.selected = song; this.matchedFromKey = ''; this.shareService.setSong(song);
    if (!sameSongQualitySwitch) {
      this.coverColors = EMPTY_COVER_COLORS;
    }
    this.autoMixPlan = null; this.autoMixNextSong = null; this.autoMixPreloadedSourceId = ''; this.autoMixPreloadedSourceName = ''; this.autoMixPreloadedQuality = ''; this.autoMixPreloadToken++; this.autoMixPreloadInFlight = false; this.autoMixPreloadAttempts = 0; this.autoMixPreloadingKey = ''; this.autoMixTriggeredFor = '';
    if (!sameSongQualitySwitch) {
      this.coverPalette.colors(song.coverUrl).then((colors: CoverColors) => {
        if (token === this.playToken && !this.disposed) {
          this.coverColors = colors;
          this.updateSmartStage(true);
          if (isHarmonyPc()) {
            this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true);
            this.syncHarmonyPcWallpaperState();
          }
        }
      });
    }
    this.queue = resolvedQueue; this.positionMs = Math.max(0, startMs); this.livePositionMs = this.positionMs; this.playbackClock.positionMs = this.positionMs; this.stageClockMs = this.positionMs; this.lastStageSyncAt = Date.now(); this.lastStageSyncPos = this.positionMs; this.lastPositionUiAt = 0; this.duration = song.durationMs;
    this.previewRetryKey = ''; this.previewRetryCount = 0; this.previewBadUrls = []; this.previewBadSourceIds = [];
    if (!preferredBucket) {
      this.currentResolvedSourceId = '';
      this.currentResolvedSourceName = '';
      this.currentActualQuality = '';
    }
    this.previewRecovering = false;
    if (!sameSongQualitySwitch) {
      this.lyrics = []; this.translatedLyrics = []; this.romajiLyrics = []; this.stageTranslations = [];
      this.player.clearLyricsQuietly(this.lyricOffset);
    }
    this.resolving = true; this.error = '';
    if (!sameSongQualitySwitch) {
      this.updateSmartStage(false);
    }
    this.refreshAutoMixPlan();
    if (isHarmonyPc()) {
      this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true);
      this.syncHarmonyPcWallpaperState();
    }
    this.playbackUrl = '';
    let info = this.songInfo(song);
    // 歌词与音频地址并行加载，消除切歌后歌词慢一拍与进度未归零的问题。
    if (!sameSongQualitySwitch || !this.lyrics.length) {
      this.loadLyrics(info, song, token);
    }
    try {
      await this.player.pauseForSwitch();
      if (token !== this.playToken || this.disposed) return;
      await this.setLanKeepAlive(false);
      if (token !== this.playToken || this.disposed) return;
      if (!local) {
        if (this.sources.length === 0 && !platformAccounts.hasAnyPlaybackAccount()) return;
        if (this.sourceActivation && this.sources.length > 0) {
          await Promise.race([
            this.sourceActivation.catch(() => {}),
            new Promise<void>((resolve) => setTimeout(resolve, 6500)),
          ]);
          if (token !== this.playToken || this.disposed) return;
        }
        const skipDirectIdentity = song.source === 'qishui' || song.source === 'mg' || song.source === 'hw' || song.source === 'huawei' || song.source === 'local' || song.id.startsWith('sf-');
        if (!skipDirectIdentity) {
          try { info = await this.resolveSongInfo(song); } catch (_) { info = this.songInfo(song); }
        }
      }
      if (token !== this.playToken || this.disposed) return;
      this.previewRetryKey = '';
      if (local) {
        await this.player.playFile(local, song, startMs, autoPlay, intentId);
        if (token === this.playToken) {
          this.playbackUrl = `file://${local}`;
          this.consecutiveAutoSkipCount = 0;
        }
        return;
      }
      // 注意：hw 为正式官方接入平台，绝不设为 preferCrossPlatform（否则 PlaybackRacer 会跳过原生华为会员播放通道！）
      const needsAutoPlatform = song.source === 'qishui' || song.source === 'mg' || song.source === 'local' || song.id.startsWith('sf-');
      const resolveStartedAt = Date.now();
      let hit: RaceUrlResult;
      try {
        hit = await this.raceAllSourcesForSong(song, [], true, Boolean(preferredBucket), needsAutoPlatform, [], preferredBucket);
        if (!hit.url) throw new Error('暂未找到可用完整音源');
      } catch (firstErr) {
        if (token !== this.playToken || this.disposed) return;
        if (!fromAutoAdvance && (Date.now() - resolveStartedAt) < 4500) {
          await new Promise<void>((resolve) => setTimeout(resolve, 360));
          if (token !== this.playToken || this.disposed) return;
          hit = await this.raceAllSourcesForSong(song, [], true, true, !preferredBucket && needsAutoPlatform, [], preferredBucket);
        } else {
          throw firstErr as Error;
        }
      }
      if (token !== this.playToken || this.disposed) return;
      const url = hit.url ?? '';
      if (!url) throw new Error('暂未找到可用完整音源');
      if (hit.sourceId && !hit.sourceId.startsWith('account:') && hit.sourceId !== this.activeId) {
        this.activeId = hit.sourceId;
        this.save();
      }
      // 自动跨平台匹配成功后，仅针对 qishui/mg 虚拟平台记住最佳播放平台；不覆写 hw 等正式平台曲目身份。
      if ((song.source === 'qishui' || song.source === 'mg') && hit.matchedSong && hit.matchedSong.id && hit.matchedSong.source) {
        this.persistAutoMatchedSong(song, hit.matchedSong);
      }
      try {
        this.playbackUrl = url;
        this.currentResolvedSourceId = hit.sourceId ?? '';
        this.currentResolvedSourceName = hit.sourceName ?? '';
        this.currentActualQuality = hit.type ?? '';
        await this.player.playUrl(url, song, startMs, autoPlay, intentId);
      } catch (playErr) {
        if (token !== this.playToken || this.disposed) return;
        const excl = hit.sourceId && (hit.sourceId.startsWith('account:') || this.sources.length > 1) ? [hit.sourceId] : [];
        const retryHit = await this.raceAllSourcesForSong(song, excl, true, true, !preferredBucket, [url], preferredBucket);
        if (token !== this.playToken || this.disposed) return;
        const retryUrl = retryHit.url ?? '';
        if (!retryUrl) throw playErr as Error;
        hit = retryHit;
        if (retryHit.sourceId && !retryHit.sourceId.startsWith('account:') && retryHit.sourceId !== this.activeId) {
          this.activeId = retryHit.sourceId;
          this.save();
        }
        this.playbackUrl = retryUrl;
        this.currentResolvedSourceId = retryHit.sourceId ?? '';
        this.currentResolvedSourceName = retryHit.sourceName ?? '';
        this.currentActualQuality = retryHit.type ?? '';
        await this.player.playUrl(retryUrl, song, startMs, autoPlay, intentId);
      }
      if (token === this.playToken) {
        this.playbackUrl = hit.url ?? url;
        this.error = '';
        this.consecutiveAutoSkipCount = 0;
        if (requestedSwitchQuality) {
          const deliveredBucket = normalizeQualityBucket(
            (hit.sourceId && hit.sourceId.startsWith('account:')) ? hit.sourceId : 'lx'
          );
          const reqNorm = normalizeQualityForBucket(deliveredBucket, requestedSwitchQuality, '128k');
          const actNorm = normalizeQualityForBucket(deliveredBucket, hit.type || reqNorm, reqNorm);
          const actLabel = qualityLabelForBucket(deliveredBucket, actNorm);
          if (actNorm !== reqNorm) {
            this.notify(deliveredBucket === 'hw' && reqNorm === 'ultrahd'
              ? '华为返回 ' + actLabel + '，未启用华为原版的 AI 超高清增强'
              : '本次实际播放 ' + actLabel, 3200);
          } else {
            this.notify(`已切换至 ${qualityBucketLabel(deliveredBucket)} · ${actLabel}`, 1800);
          }
        } else if (hit.switched && hit.sourceName) {
          this.notify(`已自动切换至「${hit.sourceName}」`, 2200);
        }
        if (!this.lyrics.length && this.lyricActiveToken !== token) this.loadLyrics(info, song, token);
      }
    } catch (error) {
      const message = (error as Error).message;
      console.warn(`[PlaySong] suppressed source error: ${message}`);
      if (token === this.playToken) {
        this.error = '';
        if (fromAutoAdvance && autoPlay && this.queue.length > 1 && this.consecutiveAutoSkipCount < 2) {
          this.consecutiveAutoSkipCount++;
          setTimeout(() => { if (token === this.playToken && !this.disposed) this.advance(1, false, true); }, 220);
        } else {
          this.player.endSwitchFailed();
          if (!fromAutoAdvance) {
            this.notify(this.friendlyPlayError(message), 2400);
          }
        }
      }
    }
    finally {
      if (token === this.playToken) {
        this.resolving = false;
        this.desiredPlayDuringSwitch = false;
      }
    }
  }
  private preResolveTimer: number = -1;
  private preResolveNextTrack(): void {
    const next = this.nextQueueSong();
    if (!next || next.source === 'local' || !this.sourceReady || !this.hostReady || this.disposed) return;
    if (this.downloads.offline(next)) return;
    const nk = songKey(next);
    if (this.preResolveKey === nk) return;
    this.preResolveKey = nk;
    clearTimeout(this.preResolveTimer);
    const token = this.playToken;
    // 延迟 4.5s 再后台静默预解析下一首，避免切歌瞬间与动效/歌词争抢资源。
    this.preResolveTimer = setTimeout(() => {
      if (this.disposed || token !== this.playToken) return;
      this.raceAllSourcesForSong(next, [], true).catch(() => {});
    }, 4500);
  }
  private friendlyPlayError(raw: string): string {
    const msg = (raw ?? '').trim();
    if (!msg) return '暂未找到可用完整音源，请稍后重试';
    if (/^[\x00-\x7F]+$/.test(msg) || /ECONN|ETIMEDOUT|ENOTFOUND|fetch failed|socket|HTTP \d{3}|timeout|status code/i.test(msg)) {
      return '当前歌曲暂无法获取完整音源，请检查网络或导入更多音源';
    }
    return msg;
  }
  private async raceAllSourcesForSong(
    song: Song,
    excludeSourceIds: string[] = [],
    raceAll: boolean = false,
    forceResolve: boolean = false,
    preferCrossPlatform: boolean = false,
    excludeUrls: string[] = [],
    preferredBucket: string = '',
    qualityOverride: string = ''
  ): Promise<RaceUrlResult> {
    const effPrefs: Record<string, string> = {};
    const prefKeys = Object.keys(this.qualityPrefs);
    for (let i = 0; i < prefKeys.length; i += 1) {
      const k = prefKeys[i];
      effPrefs[k] = clampQualityForTier(k, this.qualityPrefs[k], this.entitlementTierForBucket(k), '128k');
    }
    if (qualityOverride) {
      const allBuckets = ['hw', 'tx', 'wy', 'kg', 'kw', 'lx'];
      for (let i = 0; i < allBuckets.length; i += 1) {
        const bk = allBuckets[i];
        effPrefs[bk] = clampQualityForTier(bk, qualityOverride, this.entitlementTierForBucket(bk), '128k');
      }
    }
    const accountResolver = platformAccounts.createResolver(async (targetSong: Song, platforms: string[]): Promise<Song[]> => {
      try {
        const raw = await this.host.catalogue('platform-candidates', JSON.stringify({ song: targetSong, sources: platforms }));
        const parsed = JSON.parse(raw) as Song[];
        return Array.isArray(parsed) ? parsed : [];
      } catch (_) {
        return [];
      }
    }, effPrefs);
    const lxResolver: LxPlaybackResolver = {
      hasSources: (): boolean => this.sources.length > 0,
      resolve: async (
        s: Song,
        q: string,
        exIds: string[],
        exUrls: string[],
        rAll: boolean,
        fRes: boolean,
        pCross: boolean
      ): Promise<RacePlaybackHit | null> => {
        if (!this.sources.length) return null;
        const lxPreferCross = pCross || s.source === 'hw' || s.source === 'huawei' || s.source === 'qishui' || s.source === 'mg';
        const payload = JSON.stringify({
          sources: this.sources,
          activeId: this.activeId,
          song: s,
          quality: q,
          excludeSourceIds: exIds,
          excludeUrls: exUrls,
          raceAll: rAll,
          forceResolve: fRes,
          preferCrossPlatform: lxPreferCross,
        });
        const raw = await this.host.catalogue('race-music-url', payload);
        const parsed = JSON.parse(raw) as RaceUrlResult;
        if (!parsed || !parsed.url) return null;
        return {
          url: parsed.url,
          origin: 'lx',
          sourceId: parsed.sourceId ?? '',
          sourceName: parsed.sourceName ?? '',
          actualQuality: parsed.type ?? '',
          switched: parsed.switched === true,
          switchedPlatform: parsed.switchedPlatform,
          matchedSong: parsed.matchedSong,
        };
      }
    };
    const hit = await raceAccountAndLx({
      song,
      quality: qualityOverride || this.effectiveQualityForSong(song),
      qualityPrefs: effPrefs,
      preferredBucket,
      preferredPlatform: this.accountsStatus.settings.preferredPlayPlatform ?? '',
      excludeSourceIds,
      excludeUrls,
      raceAll,
      forceResolve,
      preferCrossPlatform,
      accountVipPriority: this.accountsStatus.settings.accountVipPriority,
      accountResolver,
      lxResolver,
    });
    return {
      url: hit.url,
      sourceId: hit.sourceId,
      sourceName: hit.sourceName,
      type: hit.actualQuality || qualityOverride || this.effectiveQualityForSong(song),
      switched: hit.switched,
      switchedPlatform: hit.switchedPlatform,
      matchedSong: hit.matchedSong,
    };
  }
  private songInfo(song: Song): LxSongInfo {
    const hashes: Record<string, LxHash> = {};
    const sourceHashes = song.hashes ?? {};
    for (const quality of Object.keys(sourceHashes)) hashes[quality] = { hash: sourceHashes[quality] } as LxHash;
    const source = song.source ?? 'kw';
    return { source, songmid: song.id, hash: song.hash, _types: hashes, strMediaMid: song.strMediaMid, songId: song.songId, name: song.name, singer: song.singer,
      albumName: song.albumName, albumId: song.albumId, interval: Math.round(song.durationMs / 1000), type: this.host.quality(source, this.quality) };
  }
  private async resolveSongInfo(song: Song): Promise<LxSongInfo> {
    if (song.source !== 'qishui' && song.source !== 'hw' && song.source !== 'huawei') return this.songInfo(song);
    const input = JSON.parse(JSON.stringify(song)) as SongMatchInput;
    const supported = this.host.supportedSources('musicUrl');
    input.matchSources = supported.length ? supported : ['wy', 'tx', 'kg', 'kw'];
    const matched = JSON.parse(await this.host.catalogue('match-song', JSON.stringify(input))) as Song;
    return this.songInfo(matched);
  }
  private isDownloadDirWritable(dirPath: string): boolean {
    if (!dirPath) return false;
    try {
      if (!fileIo.accessSync(dirPath)) return false;
      const clean = dirPath.endsWith('/') ? dirPath.slice(0, -1) : dirPath;
      const probe = `${clean}/.lxmine_write_probe_${Date.now()}`;
      const f = fileIo.openSync(probe, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      fileIo.closeSync(f);
      fileIo.unlinkSync(probe);
      return true;
    } catch (_) {
      return false;
    }
  }
  private async ensureDownloadDir(ctx: common.UIAbilityContext): Promise<string> {
    if (this.isDownloadDirWritable(this.downloadDirPath)) {
      return this.downloadDirPath;
    }
    const docPicker = new picker.DocumentViewPicker(ctx);
    const opts = new picker.DocumentSaveOptions();
    opts.pickerMode = picker.DocumentPickerMode.DOWNLOAD;
    const dirUris = await docPicker.save(opts);
    if (!dirUris || !dirUris.length) return '';
    const resolved = new fileUri.FileUri(dirUris[0]).path;
    if (resolved) {
      this.downloadDirPath = resolved;
      this.save();
    }
    return resolved;
  }
  private downloadSummaryDetail(): string {
    let active = 0;
    let queued = 0;
    let paused = 0;
    let done = 0;
    let speed = 0;
    for (const item of this.downloadItems) {
      if (item.state === 'downloading') { active += 1; speed += (item.speedBytesPerSec ?? 0); }
      else if (item.state === 'queued') queued += 1;
      else if (item.state === 'paused' || item.state === 'interrupted') paused += 1;
      else if (item.state === 'complete') done += 1;
    }
    if (active > 0 || queued > 0) {
      const spdText = speed >= 1048576 ? ` · ${(speed / 1048576).toFixed(1)} MB/s`
        : (speed > 0 ? ` · ${Math.max(1, Math.round(speed / 1024))} KB/s` : '');
      return `下载中 ${active} 首${queued > 0 ? ` · 排队 ${queued} 首` : ''}${spdText}`;
    }
    if (paused > 0) return `已暂停 ${paused} 首 · ${done} 首已完成`;
    return `${done} 首已完成`;
  }
  private async downloadSong(song: Song): Promise<void> {
    if (!this.sources.length && !platformAccounts.hasAnyPlaybackAccount()) { this.tab = '设置'; return; }
    if (this.downloads.offline(song)) {
      this.notify(`「${song.name}」已下载完成`, 2000);
      return;
    }
    try {
      const ctx = (this.getUIContext().getHostContext() as common.UIAbilityContext | undefined) ?? (getContext(this) as common.UIAbilityContext);
      const songQ = this.effectiveQualityForSong(song);
      const extension = isLosslessQualityValue(songQ) ? 'flac' : 'mp3';
      const name = `${song.singer} - ${song.name}`.replace(/[\\/:*?"<>|\x00-\x1f]/g, '_').replace(/^\s*-\s*/, '').slice(0, 160) || song.name || 'song';
      const fileName = `${name}.${extension}`;
      let targetDirPath = '';
      let fallbackUri = '';
      try {
        targetDirPath = await this.ensureDownloadDir(ctx);
        if (!targetDirPath) return;
      } catch (_) {
        const uris = await new picker.DocumentViewPicker(ctx).save({ newFileNames: [fileName] });
        if (!uris || !uris.length) return;
        fallbackUri = uris[0];
      }
      const added = this.downloads.enqueueBatch([{
        song,
        quality: songQ,
        url: '',
        exportUri: fallbackUri,
        exportDirPath: targetDirPath,
        exportFileName: fileName
      }]);
      this.message = added > 0 ? `已加入下载队列「${song.name}」，可在曲库下载页精准管理` : `「${song.name}」已在下载队列中`;
      this.notify(this.message, 2400);
    } catch (error) { this.notify(`下载失败：${(error as Error).message}`, 2600); }
  }
  private openBatchDownloadPicker(songs: Song[]): void {
    if (!this.sources.length && !platformAccounts.hasAnyPlaybackAccount()) { this.tab = '设置'; return; }
    const online = songs.filter((s: Song) => s && s.source !== 'local');
    if (!online.length) {
      this.notify('当前列表没有可下载的在线歌曲', 2200);
      return;
    }
    this.batchDownloadSongs = online;
    this.batchDownloadOpen = true;
  }
  private async downloadBatch(songs: Song[]): Promise<void> {
    if (!this.sourceReady && !platformAccounts.hasAnyPlaybackAccount()) { this.error = '先启用音源或登录音乐平台账号再批量下载'; this.notify(this.error); this.tab = '设置'; return; }
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (!ctx) return;
    const seen = new Set<string>();
    const targets: Song[] = [];
    let skippedLocal = 0;
    for (const song of songs) {
      const key = songKey(song);
      if (seen.has(key)) continue;
      seen.add(key);
      if (song.source === 'local') { skippedLocal += 1; continue; }
      targets.push(song);
    }
    if (!targets.length) {
      this.notify(skippedLocal > 0 ? '所选歌曲均为本地音频' : '没有可下载的歌曲', 2200);
      return;
    }
    const usedNames = new Set<string>();
    const targetQualities: string[] = targets.map((s: Song) => this.effectiveQualityForSong(s));
    const fileNames: string[] = targets.map((s: Song, i: number) => {
      const ext = isLosslessQualityValue(targetQualities[i]) ? 'flac' : 'mp3';
      const base = `${s.singer} - ${s.name}`.replace(/[\\/:*?"<>|\x00-\x1f]/g, '_').replace(/^\s*-\s*/, '').trim().slice(0, 100) || `track_${i + 1}`;
      let candidate = `${base}.${ext}`;
      let suffix = 2;
      while (usedNames.has(candidate.toLowerCase())) {
        candidate = `${base}_${suffix++}.${ext}`;
      }
      usedNames.add(candidate.toLowerCase());
      return candidate;
    });
    // 优先直接写入系统授权的 Download/<应用目录>，一次授权长期有效且支持在下载管理中真实删除源文件
    let targetUris: string[] = [];
    let targetDirPath: string = '';
    try {
      targetDirPath = await this.ensureDownloadDir(ctx);
      if (!targetDirPath) return;
    } catch (dirErr) {
      try {
        const docPicker = new picker.DocumentViewPicker(ctx);
        const opts = new picker.DocumentSaveOptions();
        opts.newFileNames = fileNames.slice(0, 40);
        targetUris = await docPicker.save(opts);
        if (!targetUris || !targetUris.length) return;
      } catch (fallbackErr) {
        const msg = (fallbackErr as Error).message || (dirErr as Error).message || '';
        if (!msg.toLowerCase().includes('cancel')) {
          this.error = `未能打开保存目录选择器：${msg}`;
          this.notify(this.error, 3000);
        }
        return;
      }
    }
    const specs: DownloadEnqueueSpec[] = [];
    let exportedCached = 0;
    for (let i = 0; i < targets.length; i += 1) {
      const song = targets[i];
      const uri = targetUris[i] ?? '';
      const name = fileNames[i] ?? '';
      if (this.downloads.offline(song)) {
        try {
          const ok = await this.downloads.exportOfflineSong(song, uri, targetDirPath, name);
          if (ok) { exportedCached += 1; continue; }
        } catch (_) {}
      }
      specs.push({
        song,
        quality: targetQualities[i] || this.effectiveQualityForSong(song),
        url: '',
        exportUri: uri,
        exportDirPath: targetDirPath,
        exportFileName: name
      });
    }
    const queued = specs.length > 0 ? this.downloads.enqueueBatch(specs) : 0;
    const parts: string[] = [];
    if (queued > 0) parts.push(`已加入下载队列 ${queued} 首（限流 2 线程，可在曲库下载页管理）`);
    if (exportedCached > 0) parts.push(`直接导出已缓存 ${exportedCached} 首`);
    this.message = parts.length ? parts.join('，') : '所选歌曲已在下载队列中';
    this.notify(this.message, 3200);
  }
  private async exportDownload(item: MusicDownload): Promise<void> {
    try {
      const extension = item.path.split('.').pop() ?? 'mp3';
      const name = `${item.song.singer} - ${item.song.name}`.replace(/[\\/:*?"<>|\x00-\x1f]/g, '_').slice(0, 160);
      const uris = await new picker.DocumentViewPicker(getContext(this) as common.UIAbilityContext).save({ newFileNames: [`${name}.${extension}`] });
      if (!uris.length) return;
      await this.downloads.exportFile(item.id, uris[0]);
      this.notify('已保存到系统所选位置');
    } catch (error) { this.notify(`保存失败：${(error as Error).message}`); }
  }
  private async exportDownloadsBatch(items: MusicDownload[]): Promise<void> {
    const completed = items.filter((item: MusicDownload) => item.state === 'complete');
    if (!completed.length) return;
    if (completed.length === 1) {
      await this.exportDownload(completed[0]);
      return;
    }
    const ctx = getContext(this) as common.UIAbilityContext;
    const usedNames = new Set<string>();
    const fileNames: string[] = completed.map((item: MusicDownload): string => {
      const ext = item.path.toLowerCase().endsWith('.flac') ? 'flac' : 'mp3';
      const base = `${item.song.singer} - ${item.song.name}`.replace(/[\\/:*?"<>|\x00-\x1f]/g, '_').trim().slice(0, 120) || item.id;
      let candidate = `${base}.${ext}`;
      let seq = 2;
      while (usedNames.has(candidate.toLowerCase())) {
        candidate = `${base} (${seq++}).${ext}`;
      }
      usedNames.add(candidate.toLowerCase());
      return candidate;
    });
    let targetUris: string[] = [];
    let targetDirPath = '';
    try {
      const docPicker = new picker.DocumentViewPicker(ctx);
      if (completed.length <= 20) {
        const opts = new picker.DocumentSaveOptions();
        opts.newFileNames = fileNames;
        targetUris = await docPicker.save(opts);
        if (!targetUris || !targetUris.length) return;
      } else {
        const opts = new picker.DocumentSaveOptions();
        opts.pickerMode = picker.DocumentPickerMode.DOWNLOAD;
        const dirUris = await docPicker.save(opts);
        if (!dirUris || !dirUris.length) return;
        targetDirPath = new fileUri.FileUri(dirUris[0]).path;
      }
    } catch (_) {
      try {
        const docPicker = new picker.DocumentViewPicker(ctx);
        const opts = new picker.DocumentSaveOptions();
        opts.pickerMode = picker.DocumentPickerMode.DOWNLOAD;
        const dirUris = await docPicker.save(opts);
        if (!dirUris || !dirUris.length) return;
        targetDirPath = new fileUri.FileUri(dirUris[0]).path;
      } catch (err) {
        const msg = (err as Error).message || '';
        if (!msg.toLowerCase().includes('cancel')) this.notify(`打开保存位置失败：${msg}`);
        return;
      }
    }
    let okCount = 0;
    for (let i = 0; i < completed.length; i++) {
      const item = completed[i];
      try {
        if (targetUris[i]) {
          await this.downloads.exportFile(item.id, targetUris[i]);
          okCount += 1;
        } else if (targetDirPath) {
          await this.downloads.exportToDir(item.id, targetDirPath, fileNames[i]);
          okCount += 1;
        }
      } catch (_) {}
    }
    this.notify(okCount > 0 ? `已批量另存 ${okCount} 首歌曲` : '批量另存失败');
  }
  private async deleteDownloads(ids: string[], deleteSourceFile: boolean): Promise<void> {
    if (!ids.length) return;
    try {
      if (deleteSourceFile && this.selected && this.playing) {
        const targets = this.downloads.findByIds(ids);
        const curKey = songKey(this.selected);
        if (targets.some((item: MusicDownload) => songKey(item.song) === curKey)) {
          try { await this.player.pause(); } catch (_) {}
        }
      }
      const res = await this.downloads.removeBatch(ids, deleteSourceFile);
      if (deleteSourceFile && (res.removedPaths.length > 0 || res.removedSongKeys.length > 0)) {
        this.localMusic.removeAdoptedPaths(res.removedPaths, res.removedSongKeys);
        this.localTracks = this.localMusic.songs();
      }
      const label = ids.length > 1 ? `${ids.length} 项下载` : '下载任务';
      if (!deleteSourceFile) {
        this.notify(`已移除${label}记录`);
      } else if (res.failedExportFiles.length > 0) {
        this.notify(`已清理应用内音频，另有 ${res.failedExportFiles.length} 个旧版外部另存文件受系统权限限制，请在文件管理中手动删除`, 3600);
      } else {
        this.notify(`已删除${label}及本地源文件`);
      }
    } catch (error) {
      this.error = (error as Error).message;
    }
  }
  private isRawLyricConsistent(raw: string, song: Song): boolean {
    if (!raw) return false;
    const norm = (s: string): string => s.toLowerCase().replace(/[\s\-_()（）【】[\]·.,!?'"`]+/g, '');
    const tiMatch = raw.match(/\[ti\s*:\s*([^\]]+)\]/i);
    const arMatch = raw.match(/\[ar\s*:\s*([^\]]+)\]/i);
    const origSingerTokens = (song.singer || '').split(/[、,&/;，/|]+/).map(norm).filter((t: string) => t.length >= 2 && t !== '未知歌手' && t !== '群星');
    if (arMatch && origSingerTokens.length > 0) {
      const lrcSingerTokens = arMatch[1].split(/[、,&/;，/|]+/).map(norm).filter((t: string) => t.length >= 2 && t !== '未知歌手' && t !== '群星');
      if (lrcSingerTokens.length > 0) {
        const overlap = origSingerTokens.some((a: string) => lrcSingerTokens.some((b: string) => a === b || a.includes(b) || b.includes(a)));
        if (!overlap) return false;
      }
    }
    const origTitle = norm((song.name || '').replace(/\((?:live|现场|原版|正式版|国语|粤语)[^)]*\)/gi, ''));
    if (tiMatch && origTitle.length >= 2) {
      const parts = tiMatch[1].split(/\s*-\s*/).map(norm).filter((p: string) => p.length > 0);
      if (parts.length > 0 && !parts.some((p: string) => p === origTitle || (Math.min(p.length, origTitle.length) >= 3 && (p.includes(origTitle) || origTitle.includes(p))))) {
        return false;
      }
    }
    return true;
  }
  private lyricsLinesMatch(refLines: LyricLine[], candLines: LyricLine[]): boolean {
    if (!refLines.length || !candLines.length) return false;
    const norm = (s: string): string => s.toLowerCase().replace(/[\s\-_()（）【】[\]·.,!?'"`:：]+/g, '');
    const refSet = new Set<string>(refLines.map((l: LyricLine) => norm(l.text)).filter((s: string) => s.length >= 2));
    if (refSet.size === 0) return true;
    const refArr = Array.from(refSet);
    let hits = 0;
    const sample = Math.min(candLines.length, 14);
    for (let i = 0; i < sample; i++) {
      const b = norm(candLines[Math.floor((i * candLines.length) / sample)].text);
      if (b && (refSet.has(b) || refArr.some((r: string) => r.includes(b) || b.includes(r)))) hits++;
    }
    return hits >= Math.max(2, Math.ceil(sample * 0.5));
  }
  private async loadLyrics(info: LxSongInfo, song: Song, token: number, retryCount: number = 0): Promise<void> {
    clearTimeout(this.assetRetryTimer);
    this.lyricActiveToken = token;
    let lines: LyricLine[] = retryCount > 0 ? this.lyrics : [], translation: LyricLine[] = retryCount > 0 ? this.translatedLyrics : [], romaji: LyricLine[] = retryCount > 0 ? this.romajiLyrics : [];
    let lockedExactMatch = false;
    let cover = song.coverUrl;
    let lastPublishedSig = '';
    const publish = (): void => {
      if (token !== this.playToken || this.disposed || !this.selected) return;
      const curKey = songKey(this.selected);
      const reqKey = songKey(song);
      if (curKey !== reqKey && this.matchedFromKey !== reqKey) return;
      let wordTimedCount = 0;
      for (let i = 0; i < lines.length; i += 1) {
        if ((lines[i].words?.length ?? 0) > 1) wordTimedCount += 1;
      }
      const lastLine = lines.length ? lines[lines.length - 1].text : '';
      const lastTr = translation.length ? translation[translation.length - 1].text : '';
      const lastRo = romaji.length ? romaji[romaji.length - 1].text : '';
      const sig = `${cover ?? ''}|${lines.length}:${wordTimedCount}:${lines[0]?.text ?? ''}:${lastLine}|${translation.length}:${translation[0]?.text ?? ''}:${lastTr}|${romaji.length}:${romaji[0]?.text ?? ''}:${lastRo}`;
      if (sig === lastPublishedSig) return;
      lastPublishedSig = sig;
      if (cover && cover !== this.selected?.coverUrl) {
        const updated = JSON.parse(JSON.stringify(this.selected)) as Song;
        updated.coverUrl = cover;
        this.selected = updated;
        const singleMap = new Map<string, string>();
        singleMap.set(songKey(this.selected), cover);
        this.queue = applyCoversToSongs(this.queue, singleMap);
        this.results = applyCoversToSongs(this.results, singleMap);
        const nextRecent = applyCoversToSongs(this.recentSongs, singleMap);
        if (nextRecent !== this.recentSongs) {
          this.recentSongs = nextRecent;
          saveRecentSongs(JSON.stringify(this.recentSongs)).catch(() => {});
        }
        let plChanged = false;
        this.playlists = this.playlists.map((list: MusicPlaylist): MusicPlaylist => {
          const patched = playlistCoversPatched(list, singleMap);
          if (patched !== list) plChanged = true;
          return patched;
        });
        if (this.openedPlaylist) {
          this.openedPlaylist = playlistCoversPatched(this.openedPlaylist, singleMap);
        }
        if (plChanged) this.save();
        this.shareService.setSong(updated); this.player.setArtwork(updated);
        this.coverPalette.colors(updated.coverUrl).then((colors: CoverColors) => {
          if (token === this.playToken && !this.disposed) {
            this.coverColors = colors;
            if (isHarmonyPc()) {
              this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true);
              this.syncHarmonyPcWallpaperState();
            }
          }
        });
      }
      this.lyrics = lines; this.translatedLyrics = translation; this.romajiLyrics = romaji; this.updateStageTranslations();
      this.pushSessionLyrics();
      this.updateSmartStage(true);
      this.refreshAutoMixPlan();
      if (isHarmonyPc()) {
        this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true);
        this.syncHarmonyPcWallpaperState();
      }
    };
    if (song.source === 'local') {
      lines = parseLrc(this.localMusic.lyricFor(song));
      publish();
      if (!lines.length && this.hostReady && song.name && song.name !== '未知歌曲') {
        try {
          const json = await this.host.catalogue('song-assets', JSON.stringify(song));
          const full = JSON.parse(json) as SongAssets;
          const fallbackLines = parseLrc(full.lyric);
          if (fallbackLines.length) {
            lines = fallbackLines;
            translation = parseLrc(full.tlyric);
            romaji = parseLrc(full.romalrc);
            publish();
          }
        } catch (_) {}
      }
      return;
    }
    // 原生直连快车道：无论 Web 运行时是否就绪，均与 song-assets 并发起跑，约 150-350ms 即可首屏秒出歌词；
    // 随后 song-assets 返回精确逐字（YRC/QRC/KRC）、官方翻译/罗马音与缺失封面时原地无感升级。
    let appliedPriority = 0; // 0=none, 1=fastSearch, 2=custom, 3=verifiedSongAssets, 4=exactIdMatch
    const directPending = publicLyricBundle(song).then((direct) => {
      if (token !== this.playToken || this.disposed) return;
      if (direct.lines.length > 0 && !lockedExactMatch) {
        const directExact = song.source === 'wy' || song.source === 'tx' || song.source === 'kw';
        const prio = directExact ? 4 : 1;
        const curHasWords = lines.some((l: LyricLine) => (l.words?.length ?? 0) > 1);
        const dirHasWords = direct.lines.some((l: LyricLine) => (l.words?.length ?? 0) > 1);
        if (lines.length === 0 || prio > appliedPriority || (prio === appliedPriority && dirHasWords && !curHasWords)) {
          lines = direct.lines;
          appliedPriority = prio;
          if (directExact) lockedExactMatch = true;
          translation = direct.translation;
          romaji = direct.romaji;
        } else {
          if (direct.translation.length && !translation.length) translation = direct.translation;
          if (direct.romaji.length && !romaji.length) romaji = direct.romaji;
        }
        publish();
      }
    }).catch(() => {});
    if (!this.hostReady) {
      await directPending;
      if (this.lyricActiveToken === token) this.lyricActiveToken = 0;
      if (retryCount < 3 && token === this.playToken && !this.disposed) {
        const waitMs = retryCount === 0 ? 700 : 1600;
        this.assetRetryTimer = setTimeout(() => {
          if (token === this.playToken && !this.disposed && this.selected) this.loadLyrics(info, this.selected, token, retryCount + 1);
        }, waitMs);
      }
      return;
    }
    const publicPending = this.host.catalogue('song-assets', JSON.stringify(song)).then((json: string) => {
      const full = JSON.parse(json) as SongAssets;
      const publicLines = parseLrc(full.lyric);
      const isExact = Boolean(full.exactIdMatch && publicLines.length > 0);
      const prio = isExact ? 4 : 3;
      const pubTrans = parseLrc(full.tlyric);
      const pubRoma = parseLrc(full.romalrc);
      if (isExact) {
        const curHasWords = lines.some((l: LyricLine) => (l.words?.length ?? 0) > 1);
        const pubHasWords = publicLines.some((l: LyricLine) => (l.words?.length ?? 0) > 1);
        const same = this.lyricsLinesMatch(publicLines, lines);
        if (!(curHasWords && !pubHasWords && same)) {
          lines = publicLines;
        }
        lockedExactMatch = true;
        appliedPriority = 4;
        translation = pubTrans.length ? pubTrans : (same ? translation : []);
        romaji = pubRoma.length ? pubRoma : (same ? romaji : []);
      } else if (publicLines.length > 0 && !lockedExactMatch && (prio > appliedPriority || publicLines.length > lines.length)) {
        const same = this.lyricsLinesMatch(publicLines, lines);
        lines = publicLines;
        appliedPriority = prio;
        translation = pubTrans.length ? pubTrans : (same ? translation : []);
        romaji = pubRoma.length ? pubRoma : (same ? romaji : []);
      } else {
        if (!translation.length && pubTrans.length) translation = pubTrans;
        if (!romaji.length && pubRoma.length) romaji = pubRoma;
      }
      cover = full.coverUrl || cover;
      publish();
    }).catch(() => {});
    try {
      const bundle = await Promise.race([
        this.host.requestLyricBundle(info),
        new Promise<never>((_, reject) => setTimeout(() => reject(new Error('lyric timeout')), 2600))
      ]);
      const rawProvided = bundle.lxlyric || bundle.lyric || '';
      if (this.isRawLyricConsistent(rawProvided, song)) {
        const provided = parseLrc(rawProvided);
        if (provided.length > 0) {
          if (lockedExactMatch) {
            const curHasWords = lines.some((l: LyricLine) => (l.words?.length ?? 0) > 1);
            const provHasWords = provided.some((l: LyricLine) => (l.words?.length ?? 0) > 1);
            if (provHasWords && !curHasWords && this.lyricsLinesMatch(lines, provided)) {
              lines = provided;
            }
          } else if (provided.length >= lines.length) {
            lines = provided;
          }
        }
        const providedTranslation = parseLrc(bundle.tlyric || '');
        const providedRomaji = parseLrc(bundle.romalrc || bundle.rlyric || '');
        if (providedTranslation.length && (!lockedExactMatch || !translation.length)) translation = providedTranslation;
        if (providedRomaji.length && (!lockedExactMatch || !romaji.length)) romaji = providedRomaji;
        publish();
      }
    } catch (_) {}
    await Promise.all([directPending, publicPending]);
    if (!cover && this.host.supports(info.source, 'pic')) {
      try {
        const picture = (await this.host.request('pic', info, 6000)).trim();
        const url = picture.startsWith('{') ? (JSON.parse(picture) as SongPicture).url : picture;
        if (/^https?:\/\//i.test(url)) cover = url.replace(/^http:/i, 'https:');
        publish();
      } catch (_) {}
    }
    if (this.lyricActiveToken === token) this.lyricActiveToken = 0;
    if (retryCount < 2 && token === this.playToken && !this.disposed && (!lines.length || !cover)) {
      const delay = retryCount === 0 ? 1200 : 3200;
      this.assetRetryTimer = setTimeout(() => {
        if (token === this.playToken && !this.disposed && this.selected) this.loadLyrics(info, this.selected, token, retryCount + 1);
      }, delay);
    }
  }
  private toggle(): void {
    if (this.soundfieldState.mode === 'slave') {
      this.soundfield.sendRemotePlayback('toggle', 0);
      return;
    }
    if (this.resolving) return;
    this.setLanKeepAlive(false).catch(() => {});
    if (this.playing) this.player.pause().catch((error: Error) => { this.error = error.message; });
    else this.player.resume(this.selected ? songKey(this.selected) : undefined).then((resumed: boolean) => {
      if (!resumed && this.selected) {
        const rawPos = Math.max(this.livePositionMs, this.positionMs, this.pendingPlayback?.positionMs ?? 0);
        const dur = this.duration || this.selected.durationMs || 0;
        const resumePos = (dur > 5000 && rawPos >= dur - 2500) ? 0 : rawPos;
        this.playSong(this.selected, this.queue, resumePos, true, this.playingFromSearch);
      }
    }).catch((error: Error) => { this.error = error.message; });
  }
  private resolveUpNextIndex(excludeKey: string, consume: boolean): number {
    if (!this.upNextKeys.length || !this.queue.length) return -1;
    // 先剔除已经正在播放或已不在队列中的插播记录，彻底杜绝自动过渡切歌后重复回跳该曲
    const cleaned: string[] = [];
    let foundIdx = -1;
    for (let i = 0; i < this.upNextKeys.length; i += 1) {
      const key = this.upNextKeys[i];
      if (!key || key === excludeKey) continue;
      const idx = this.queue.findIndex((item: Song) => songKey(item) === key);
      if (idx >= 0) {
        if (foundIdx < 0) foundIdx = idx;
        cleaned.push(key);
      }
    }
    if (consume && foundIdx >= 0) {
      const chosenKey = songKey(this.queue[foundIdx]);
      this.upNextKeys = cleaned.filter((k: string) => k !== chosenKey);
    } else {
      this.upNextKeys = cleaned;
    }
    return foundIdx;
  }
  private playNext(song: Song): void {
    const targetKey = songKey(song);
    if (!this.selected || !this.queue.length) {
      this.playSong(song, [song]).catch(() => {});
      return;
    }
    const curKey = songKey(this.selected);
    if (curKey === targetKey) {
      this.notify('当前正在播放这首歌曲', 1600);
      return;
    }
    const nextQueue = this.queue.filter((item: Song) => songKey(item) !== targetKey);
    const curIdx = nextQueue.findIndex((item: Song) => songKey(item) === curKey);
    const insertAt = curIdx >= 0 ? curIdx + 1 : 0;
    nextQueue.splice(insertAt, 0, song);
    this.queue = nextQueue;
    this.upNextKeys = [targetKey].concat(this.upNextKeys.filter((k: string) => k !== targetKey));
    this.autoMixShuffleForKey = '';
    this.autoMixShuffleCandidate = null;
    this.autoMixPreloadToken++;
    this.autoMixPreloadInFlight = false;
    this.autoMixPreloadAttempts = 0;
    this.autoMixPreloadingKey = '';
    this.autoMixPreloadRetryAt = 0;
    this.autoMixTriggeredFor = '';
    this.player.cancelAutoMix();
    this.refreshAutoMixPlan();
    this.savePlayback(true);
    this.notify(`已将「${song.name}」设为下一首播放`, 1600);
  }
  private computeShuffleQueueSig(list: Song[]): string {
    if (!list.length) return '';
    const mid = list[Math.floor(list.length / 2)];
    let hash = list.length;
    for (let i = 0; i < list.length; i += 1) {
      const k = songKey(list[i]);
      for (let j = 0; j < k.length; j += 1) {
        hash = ((hash << 5) - hash + k.charCodeAt(j)) | 0;
      }
    }
    return `${list.length}:${songKey(list[0])}:${songKey(mid)}:${songKey(list[list.length - 1])}:${hash}`;
  }
  private resetShuffleState(curKey?: string): void {
    this.shuffleBagKeys = [];
    this.shufflePlayedKeys.clear();
    this.shuffleHistoryKeys = [];
    this.shuffleQueueSig = this.computeShuffleQueueSig(this.queue);
    if (curKey) this.shufflePlayedKeys.add(curKey);
  }
  private syncShuffleForQueue(list: Song[], curKey: string): void {
    const sig = this.computeShuffleQueueSig(list);
    if (sig !== this.shuffleQueueSig) {
      this.shuffleBagKeys = [];
      this.shufflePlayedKeys.clear();
      this.shuffleHistoryKeys = [];
      this.shuffleQueueSig = sig;
    }
    if (curKey) this.markShufflePlayed(curKey);
  }
  private markShufflePlayed(key: string): void {
    if (!key) return;
    this.shufflePlayedKeys.add(key);
    if (this.shuffleBagKeys.length) {
      this.shuffleBagKeys = this.shuffleBagKeys.filter((k: string) => k !== key);
    }
  }
  private ensureShuffleBag(curKey: string): void {
    const sig = this.computeShuffleQueueSig(this.queue);
    if (sig !== this.shuffleQueueSig) {
      this.shuffleBagKeys = [];
      this.shufflePlayedKeys.clear();
      this.shuffleHistoryKeys = [];
      this.shuffleQueueSig = sig;
    }
    if (curKey) this.shufflePlayedKeys.add(curKey);
    const valid = new Set<string>(this.queue.map((s: Song) => songKey(s)));
    this.shuffleBagKeys = this.shuffleBagKeys.filter((k: string) => valid.has(k) && k !== curKey && !this.shufflePlayedKeys.has(k));
    if (this.shuffleBagKeys.length > 0) return;
    // 当前轮次剩余未播列表为空：先检查歌单内是否还有未播曲目（例如新增进队列的歌），全部播完再开启新一轮洗牌。
    const unplayed: string[] = [];
    const seen = new Set<string>();
    for (let i = 0; i < this.queue.length; i += 1) {
      const k = songKey(this.queue[i]);
      if (k === curKey || seen.has(k) || this.shufflePlayedKeys.has(k)) continue;
      seen.add(k);
      unplayed.push(k);
    }
    let pool = unplayed;
    if (pool.length === 0) {
      this.shufflePlayedKeys.clear();
      if (curKey) this.shufflePlayedKeys.add(curKey);
      const nextRound: string[] = [];
      const seen2 = new Set<string>();
      for (let i = 0; i < this.queue.length; i += 1) {
        const k = songKey(this.queue[i]);
        if (k === curKey || seen2.has(k)) continue;
        seen2.add(k);
        nextRound.push(k);
      }
      pool = nextRound;
    }
    for (let i = pool.length - 1; i > 0; i -= 1) {
      const j = Math.floor(Math.random() * (i + 1));
      const tmp = pool[i];
      pool[i] = pool[j];
      pool[j] = tmp;
    }
    this.shuffleBagKeys = pool;
  }
  private peekShuffleNextIndex(curKey: string): number {
    if (this.queue.length <= 1) return -1;
    this.ensureShuffleBag(curKey);
    const key = this.shuffleBagKeys[0];
    if (!key) return -1;
    return this.queue.findIndex((s: Song) => songKey(s) === key);
  }
  private popShuffleIndex(curKey: string, step: number): number {
    if (this.queue.length <= 1) return 0;
    if (step < 0) {
      while (this.shuffleHistoryKeys.length > 0) {
        const prevKey = this.shuffleHistoryKeys.pop()!;
        if (prevKey === curKey) continue;
        const prevIdx = this.queue.findIndex((s: Song) => songKey(s) === prevKey);
        if (prevIdx >= 0) {
          if (curKey) {
            this.shufflePlayedKeys.delete(curKey);
            this.shuffleBagKeys = [curKey, ...this.shuffleBagKeys.filter((k: string) => k !== curKey)];
          }
          return prevIdx;
        }
      }
    }
    this.ensureShuffleBag(curKey);
    if (curKey) {
      this.shuffleHistoryKeys.push(curKey);
      if (this.shuffleHistoryKeys.length > 200) {
        this.shuffleHistoryKeys = this.shuffleHistoryKeys.slice(this.shuffleHistoryKeys.length - 200);
      }
    }
    const nextKey = this.shuffleBagKeys.shift();
    if (nextKey) {
      this.shufflePlayedKeys.add(nextKey);
      const nextIdx = this.queue.findIndex((s: Song) => songKey(s) === nextKey);
      if (nextIdx >= 0) return nextIdx;
    }
    return (Math.max(0, this.queue.findIndex((s: Song) => songKey(s) === curKey)) + 1) % this.queue.length;
  }
  private advance(step: number, completed: boolean = false, fromAutoAdvance: boolean = false): void {
    if (this.soundfieldState.mode === 'slave') {
      this.soundfield.sendRemotePlayback(step < 0 ? 'prev' : 'next', 0);
      return;
    }
    if (!completed && !fromAutoAdvance) {
      const now = Date.now();
      if (now - this.lastAdvanceAt < 180) return;
      this.lastAdvanceAt = now;
    }
    if (completed && this.selected) {
      recordListenHabit(this.selected, this.duration || this.selected.durationMs, this.duration || this.selected.durationMs, true);
      this.scheduleSave(1200);
    }
    if (this.roamMode && !(completed && this.mode === '单曲循环')) {
      this.player.keepPlayingDuringSwitch();
      this.advanceRoam(step, completed || fromAutoAdvance).catch(() => { this.player.endSwitchFailed(); });
      return;
    }
    if (!this.queue.length || !this.selected) return;
    const curKey = songKey(this.selected);
    const index = this.queue.findIndex((song: Song) => songKey(song) === curKey);
    let next = -1;
    if (step > 0 && !(completed && this.mode === '单曲循环')) {
      next = this.resolveUpNextIndex(curKey, true);
    }
    if (next < 0) {
      if (completed && this.mode === '顺序播放' && index >= this.queue.length - 1) return;
      next = (index + step + this.queue.length) % this.queue.length;
      if (completed && this.mode === '单曲循环') next = Math.max(0, index);
      else if (this.mode === '随机播放' && this.queue.length > 1) {
        next = this.popShuffleIndex(curKey, step);
      }
    }
    this.autoMixShuffleForKey = '';
    this.autoMixShuffleCandidate = null;
    this.playSong(this.queue[next], this.queue, 0, true, false, false, false, completed || fromAutoAdvance);
  }
  private removeFromQueue(song: Song): void {
    const targetKey = songKey(song);
    const idx = this.queue.findIndex((item: Song) => songKey(item) === targetKey);
    if (idx < 0) return;
    const wasCurrent = !!this.selected && songKey(this.selected) === targetKey;
    const nextQueue = this.queue.filter((_item: Song, i: number) => i !== idx);
    this.queue = nextQueue;
    this.upNextKeys = this.upNextKeys.filter((k: string) => k !== targetKey);
    this.autoMixShuffleForKey = '';
    this.autoMixShuffleCandidate = null;
    this.autoMixPreloadToken++;
    this.autoMixPreloadInFlight = false;
    this.autoMixPreloadAttempts = 0;
    this.autoMixPreloadingKey = '';
    this.autoMixPreloadRetryAt = 0;
    this.autoMixTriggeredFor = '';
    this.player.cancelAutoMix();
    if (!nextQueue.length) {
      this.player.pause().catch(() => {});
      this.selected = null;
      this.playing = false;
      this.positionMs = 0;
      this.livePositionMs = 0;
      this.playbackClock.positionMs = 0;
      this.stageClockMs = 0;
      this.duration = 0;
    } else if (wasCurrent) {
      const nextIdx = Math.min(idx, nextQueue.length - 1);
      this.playSong(nextQueue[nextIdx], nextQueue, 0, this.playing).catch(() => {});
    } else {
      this.refreshAutoMixPlan();
      this.savePlayback(true);
    }
    this.notify(`已从播放队列移除「${song.name}」`, 1600);
  }
  private applyQueueOrder(keys: string[]): void {
    this.queueOrderOpen = false;
    this.maybeReturnToParentSheet();
    if (this.queue.length <= 1 || !keys.length) return;
    const rank = new Map<string, number>();
    for (let i = 0; i < keys.length; i += 1) {
      if (!rank.has(keys[i])) rank.set(keys[i], i);
    }
    const sorted = this.queue.slice().sort((a: Song, b: Song) => {
      const ra = rank.has(songKey(a)) ? rank.get(songKey(a))! : 999999;
      const rb = rank.has(songKey(b)) ? rank.get(songKey(b))! : 999999;
      return ra - rb;
    });
    this.queue = sorted;
    this.autoMixShuffleForKey = '';
    this.autoMixShuffleCandidate = null;
    this.autoMixPreloadToken++;
    this.autoMixPreloadInFlight = false;
    this.autoMixPreloadAttempts = 0;
    this.autoMixPreloadingKey = '';
    this.autoMixPreloadRetryAt = 0;
    this.autoMixTriggeredFor = '';
    this.player.cancelAutoMix();
    this.refreshAutoMixPlan();
    this.savePlayback(true);
    this.notify('已更新播放队列顺序', 1600);
  }
  private activeSearchPlatforms(): PlatformOption[] {
    if (this.huaweiStatus.digestConfigured) {
      return [this.platforms[0], { id: 'hw', label: '华为音乐' }, ...this.platforms.slice(1)];
    }
    return this.platforms;
  }

  private toggleLibraryFloatSearch(): void {
    if (this.librarySearchOpen) {
      this.closePageFloatSearch();
      return;
    }
    this.listSearchOpen = false;
    this.librarySearchOpen = true;
    this.getUIContext().animateTo({ curve: curves.springMotion(0.44, 0.83) }, () => {
      this.pageFloatExpand = 1;
    });
  }

  private toggleListFloatSearch(): void {
    if (this.listSearchOpen) {
      this.closePageFloatSearch();
      return;
    }
    this.librarySearchOpen = false;
    this.listSearchOpen = true;
    this.getUIContext().animateTo({ curve: curves.springMotion(0.44, 0.83) }, () => {
      this.pageFloatExpand = 1;
    });
  }

  private closePageFloatSearch(): void {
    this.getUIContext().animateTo({ curve: curves.springMotion(0.44, 0.83) }, () => {
      this.pageFloatExpand = 0;
    });
    setTimeout(() => {
      if (this.pageFloatExpand <= 0.05) {
        this.librarySearchOpen = false;
        this.libraryQuery = '';
        this.listSearchOpen = false;
        this.listQuery = '';
      }
    }, 240);
  }

  private refreshHuaweiState(): void {
    const snap = huaweiMusic.status();
    this.huaweiStatus = snap;
    this.huaweiFavoriteTracks = huaweiMusic.effectiveFavorites();
    this.huaweiRecentTracks = huaweiMusic.effectiveRecent();
    if (this.platform === 'hw' && !snap.digestConfigured) {
      this.platform = 'all';
    }
    this.syncLikedKeysStorage();
  }

  private huaweiSummaryDetail(): string {
    const st = this.huaweiStatus;
    if (!st.loggedIn) {
      return '此版本未安装华为音乐接入模块';
    }
    const vip = st.membership && st.membership.summaryText ? st.membership.summaryText : '已登录华为账号';
    const stats = st.syncStats;
    if (stats && stats.lastSyncAt > 0) {
      return `${vip} · 已同步 ${stats.syncedLists} 个歌单（${stats.syncedTracks} 首）`;
    }
    return `${vip} · 点击同步歌单与收藏`;
  }

  private refreshAccountsState(): void {
    this.accountsStatus = platformAccounts.status();
    this.accountFavoriteTracks = platformAccounts.allLoggedInFavorites();
    this.accountRecentTracks = platformAccounts.allLoggedInRecent();
    this.syncLikedKeysStorage();
  }

  private accountRecordById(p: string): PlatformAccountRecord {
    if (p === 'tx') return this.accountsStatus.tx;
    if (p === 'kg') return this.accountsStatus.kg;
    if (p === 'kw') return this.accountsStatus.kw;
    return this.accountsStatus.wy;
  }

  private accountsSummaryDetail(): string {
    const tags: string[] = [];
    const tx = this.accountsStatus.tx;
    const wy = this.accountsStatus.wy;
    const kg = this.accountsStatus.kg;
    const kw = this.accountsStatus.kw;
    if (this.huaweiStatus.loggedIn) {
      const m = this.huaweiStatus.membership;
      const hwTag = (m && (m.isSuperDiamond || (m.tier ?? 0) >= 3)) ? '超钻'
        : ((m && (m.isSvip || (m.tier ?? 0) >= 2)) ? '超级会员' : (m && m.isVip ? 'VIP' : '已登录'));
      tags.push(`华为(${hwTag})`);
    }
    if (tx.loggedIn) tags.push(`QQ音乐(${tx.isSvip ? 'SVIP' : (tx.isVip ? 'VIP' : '普通')})`);
    if (wy.loggedIn) tags.push(`网易云(${wy.isSvip ? 'SVIP' : (wy.isVip ? 'VIP' : '普通')})`);
    if (kg.loggedIn) tags.push(`酷狗(${kg.isSvip ? 'SVIP' : (kg.isVip ? 'VIP' : '普通')})`);
    if (kw.loggedIn) tags.push(`酷我(${kw.isSvip ? 'SVIP' : (kw.isVip ? 'VIP' : '普通')})`);
    if (tags.length > 0) {
      return `已登录 ${tags.join(' · ')}${this.accountsStatus.settings.accountVipPriority ? ' · 会员优先竞速' : ''}`;
    }
    return '未登录 · 支持QQ、网易云、酷狗、酷我账号同步歌单与会员优先播放';
  }

  private isMergedPlatformFavorites(): boolean {
    return this.accountsStatus.settings.mergeFavorites || this.huaweiStatus.config.mergeFavorites;
  }

  private isMergedPlatformRecent(): boolean {
    return this.accountsStatus.settings.mergeRecent || this.huaweiStatus.config.mergeRecent;
  }

  private loggedInAccountPlatforms(): string[] {
    const out: string[] = [];
    if (this.huaweiStatus.loggedIn) out.push('hw');
    if (this.accountsStatus.tx.loggedIn) out.push('tx');
    if (this.accountsStatus.wy.loggedIn) out.push('wy');
    if (this.accountsStatus.kg.loggedIn) out.push('kg');
    if (this.accountsStatus.kw.loggedIn) out.push('kw');
    return out;
  }

  private platformIconFor(p: string): Resource {
    if (p === 'hw') return $r('app.media.ic_src_hw');
    if (p === 'tx') return $r('app.media.ic_src_tx');
    if (p === 'kg') return $r('app.media.ic_src_kg');
    if (p === 'kw') return $r('app.media.ic_src_kw');
    return $r('app.media.ic_src_wy');
  }

  private platformFavLabel(p: string): string {
    if (p === 'hw') return '华为音乐 · 收藏';
    if (p === 'tx') return 'QQ 音乐 · 我喜欢';
    if (p === 'wy') return '网易云音乐 · 我喜欢的音乐';
    if (p === 'kg') return '酷狗音乐 · 我喜欢';
    if (p === 'kw') return '酷我音乐 · 我喜欢';
    return '我的收藏';
  }

  private platformFavSongsForTab(tab: string): Song[] {
    if (tab === 'hw') return this.huaweiFavoriteTracks;
    if (tab === 'tx' || tab === 'wy' || tab === 'kg' || tab === 'kw') {
      return platformAccounts.cachedFavoritesFor(tab);
    }
    return [];
  }

  private platformRecSongsForTab(tab: string): Song[] {
    const cloud: Song[] = tab === 'hw'
      ? this.huaweiRecentTracks
      : ((tab === 'tx' || tab === 'wy' || tab === 'kg' || tab === 'kw') ? platformAccounts.cachedRecentFor(tab) : []);
    const out: Song[] = [];
    const seen = new Set<string>();
    const append = (list: Song[]): void => {
      for (let i = 0; i < list.length; i += 1) {
        const s = list[i];
        const k = songKey(s);
        if (seen.has(k)) continue;
        seen.add(k);
        out.push(s);
      }
    };
    const localPlatform: Song[] = [];
    for (let i = 0; i < this.recentSongs.length; i += 1) {
      const s = this.recentSongs[i];
      const src = (s.source || '').toLowerCase();
      if (tab === 'hw' ? (src === 'hw' || src === 'huawei') : normalizeAccountPlatform(src) === tab) {
        localPlatform.push(s);
      }
    }
    append(localPlatform);
    append(cloud);
    return out;
  }

  private isSongLikedOnPlatform(song: Song, p: string): boolean {
    const k = songKey(song);
    if (p === 'hw') return this.huaweiFavoriteTracks.some((item: Song) => songKey(item) === k);
    return platformAccounts.cachedFavoritesFor(p).some((item: Song) => songKey(item) === k);
  }

  private async updateAccountVipPriorityAction(value: boolean): Promise<void> {
    this.accountsStatus = platformAccounts.updateSettings(value, undefined, undefined);
    this.notify(value ? '已开启会员账号优先并发竞速' : '已切换为第三方音源优先', 1800);
  }

  private async updateAccountMergeFavoritesAction(value: boolean): Promise<void> {
    this.accountsStatus = platformAccounts.updateSettings(undefined, value, undefined);
    if (this.huaweiStatus.config.mergeFavorites !== value) {
      const cfg = this.huaweiStatus.config;
      await huaweiMusic.saveConfig({
        syncFavorites: cfg.syncFavorites, syncPlaylists: cfg.syncPlaylists,
        syncRecent: cfg.syncRecent, autoSyncOnLogin: cfg.autoSyncOnLogin, mergeFavorites: value, mergeRecent: cfg.mergeRecent,
      });
      this.refreshHuaweiState();
    }
    this.refreshAccountsState();
    this.reconcileHuaweiLibrary();
    this.reconcilePlatformAccountPlaylists();
    this.notify(value ? '已实时合并各平台收藏到「我的收藏」' : '已拆分为独立平台收藏歌单，点击爱心可自由选择收藏位置', 2000);
  }

  private reportListenScrobble(song: Song, playedMs: number, totalMs: number, completed: boolean): void {
    if (this.listenTrackScrobbled) return;
    if (!((completed && playedMs >= 15000) || playedMs >= 30000)) return;
    this.listenTrackScrobbled = true;
    platformAccounts.reportPlayback(song, playedMs, totalMs, completed).catch(() => {});
  }

  private removeLocalSong(song: Song): void {
    const removed = this.localMusic.removeSongs([songKey(song)]);
    if (removed > 0) {
      this.notify(`已从本地音乐移除「${song.name}」`, 1600);
    }
  }

  private clearLocalMusicConfirm(): void {
    if (!this.localTracks.length) return;
    this.getUIContext().showAlertDialog({
      title: '清空本地音乐列表',
      message: `将移除全部 ${this.localTracks.length} 首本地歌曲记录，不会删除手机原始音频文件。`,
      systemMaterial: musicMenuMaterial(),
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '清空',
        action: () => {
          const removed = this.localMusic.clear();
          if (removed > 0) this.notify(`已清空本地音乐列表（共 ${removed} 首）`, 1800);
        }
      }
    });
  }

  private async updateAccountMergeRecentAction(value: boolean): Promise<void> {
    this.accountsStatus = platformAccounts.updateSettings(undefined, undefined, value);
    if (this.huaweiStatus.config.mergeRecent !== value) {
      const cfg = this.huaweiStatus.config;
      await huaweiMusic.saveConfig({
        syncFavorites: cfg.syncFavorites, syncPlaylists: cfg.syncPlaylists,
        syncRecent: cfg.syncRecent, autoSyncOnLogin: cfg.autoSyncOnLogin, mergeFavorites: cfg.mergeFavorites, mergeRecent: value,
      });
      this.refreshHuaweiState();
    }
    this.refreshAccountsState();
    this.reconcileHuaweiLibrary();
    this.reconcilePlatformAccountPlaylists();
    this.notify(value ? '已实时合并各平台「最近播放」' : '已拆分为各平台独立「最近播放」歌单', 1800);
  }

  private updateAccountSyncOptionAction(platform: string, key: string, value: boolean): void {
    this.accountsStatus = platformAccounts.updateSyncOptions(
      platform,
      key === 'syncFavorites' ? value : undefined,
      key === 'syncPlaylists' ? value : undefined,
      key === 'syncRecent' ? value : undefined,
      key === 'autoSyncOnLogin' ? value : undefined
    );
    this.refreshAccountsState();
  }

  private reconcilePlatformAccountPlaylists(syncedLists: AccountSyncedPlaylist[] = []): void {
    const merged = this.isMergedPlatformFavorites();
    const mergedRecent = this.isMergedPlatformRecent();
    const now = Date.now();
    const next: MusicPlaylist[] = this.playlists.slice();
    const upsertList = (id: string, name: string, cover: string, tracks: Song[]): void => {
      const ck = canonicalCloudPlaylistKey(id);
      const idx = next.findIndex((p: MusicPlaylist) => !p.isFavorite && (p.id === id || (ck.length > 0 && canonicalCloudPlaylistKey(p.id) === ck)));
      if (idx >= 0) {
        const old = next[idx];
        next[idx] = {
          id, name, kind: 'lx', songs: tracks, songIds: tracks.map((s: Song) => songKey(s)),
          customCover: old.customCover || cover, createdAt: old.createdAt, updatedAt: now, isFavorite: false,
        };
      } else {
        next.push({
          id, name, kind: 'lx', songs: tracks, songIds: tracks.map((s: Song) => songKey(s)),
          customCover: cover, createdAt: now, updatedAt: now, isFavorite: false,
        });
      }
    };
    for (let i = 0; i < syncedLists.length; i++) {
      const pl = syncedLists[i];
      if (pl.tracks.length > 0 || pl.portableId.indexOf(':owned:') >= 0) {
        upsertList(pl.portableId, pl.name, pl.coverUrl, pl.tracks);
      }
    }
    for (let i = 0; i < ACCOUNT_PLATFORMS.length; i++) {
      const p = ACCOUNT_PLATFORMS[i];
      const rec = this.accountRecordById(p);
      const favId = `${p}:fav`;
      const favs = platformAccounts.cachedFavoritesFor(p);
      if (!rec.loggedIn || merged || !favs.length) {
        for (let j = next.length - 1; j >= 0; j--) {
          if (!next[j].isFavorite && next[j].id === favId) next.splice(j, 1);
        }
      } else {
        const firstCover = favs.find((s: Song) => Boolean(s.coverUrl))?.coverUrl ?? '';
        upsertList(favId, this.platformFavLabel(p), firstCover, favs);
      }
      const recId = `${p}:recent`;
      const recents = platformAccounts.cachedRecentFor(p);
      if (!rec.loggedIn || mergedRecent || !recents.length) {
        for (let j = next.length - 1; j >= 0; j--) {
          if (!next[j].isFavorite && next[j].id === recId) next.splice(j, 1);
        }
      } else {
        const firstCover = recents.find((s: Song) => Boolean(s.coverUrl))?.coverUrl ?? '';
        upsertList(recId, `${platformDisplayName(p)} · 最近播放`, firstCover, recents);
      }
    }
    this.playlists = deduplicateCloudPlaylists(next);
    this.syncLikedKeysStorage();
    this.save();
  }

  private async loginPlatformAccountCookieAction(platform: string, rawCookie: string): Promise<void> {
    const label = platformDisplayName(platform);
    try {
      const rec = await platformAccounts.loginWithCookie(platform, rawCookie);
      this.refreshAccountsState();
      this.notify(`${label}登录成功（${rec.vipLabel}）`, 2200);
      if (rec.loggedIn && rec.syncOptions.autoSyncOnLogin) {
        this.syncPlatformAccountAction(platform).catch(() => {});
      }
    } catch (e) {
      this.notify(`${label}登录失败：${(e as Error).message}`, 2600);
    }
  }

  private async refreshPlatformAccountAction(platform: string): Promise<void> {
    const label = platformDisplayName(platform);
    try {
      const rec = await platformAccounts.refreshAccount(platform);
      this.refreshAccountsState();
      if (rec.lastError || !rec.membershipVerified) {
        this.notify('会员权益未能核实，请检查登录状态和网络后重试');
        return;
      }
      const plan = rec.expiresAt > 0 && rec.expiresAt <= Date.now() ? '会员已过期' : rec.vipLabel;
      this.notify(`${label}会员状态已刷新：${plan}`, 2200);
    } catch (e) {
      this.notify(`刷新失败：${(e as Error).message}`, 2400);
    }
  }

  private async syncPlatformAccountAction(platform: string): Promise<void> {
    if (this.accountSyncingPlatform) return;
    const label = platformDisplayName(platform);
    this.accountSyncingPlatform = platform;
    try {
      const res = await platformAccounts.syncAccount(platform);
      this.refreshAccountsState();
      this.reconcilePlatformAccountPlaylists(res.playlists);
      this.triggerAutoSync();
      this.notify(`已同步 ${res.account.syncedLists} 个${label}歌单（共 ${res.account.syncedTracks} 首）`, 2400);
    } catch (e) {
      this.notify(`同步失败：${(e as Error).message}`, 2600);
    } finally {
      if (this.accountSyncingPlatform === platform) this.accountSyncingPlatform = '';
    }
  }

  private logoutPlatformAccountAction(platform: string): void {
    const label = platformDisplayName(platform);
    this.accountsStatus = platformAccounts.logout(platform);
    this.refreshAccountsState();
    this.playlists = this.playlists.filter((p: MusicPlaylist) => p.isFavorite || !p.id.startsWith(`${platform}:`));
    this.reconcilePlatformAccountPlaylists();
    this.notify(`已退出${label}登录`, 1800);
  }

  private stopAccountLoginTimers(): void {
    if (this.accountWebPollTimer >= 0) { clearInterval(this.accountWebPollTimer); this.accountWebPollTimer = -1; }
  }

  private accountWebLoginEntryUrl(): string {
    if (this.accountTargetPlatform === 'hw') return 'about:blank';
    if (this.accountTargetPlatform === 'tx') return 'https://y.qq.com/n/ryqq/profile';
    if (this.accountTargetPlatform === 'kg') return 'https://www.kugou.com/';
    if (this.accountTargetPlatform === 'kw') return 'https://www.kuwo.cn/';
    return 'https://music.163.com/#/login';
  }

  private closeAccountWebLoginSheet(): void {
    this.accountWebLoginOpenSeq += 1;
    if (this.accountWebLoginOpenTimer >= 0) {
      clearTimeout(this.accountWebLoginOpenTimer);
      this.accountWebLoginOpenTimer = -1;
    }
    this.hwLoginStarting = false;
    this.stopAccountLoginTimers();
    this.accountWebLoginOpen = false;
  }

  private openAccountWebLoginSheet(platform: string): void {
    if (platform === 'hw') { this.notify('此版本未安装华为音乐接入模块', 2200); return; }
    if (this.accountWebLoginOpen && this.accountTargetPlatform === platform) return;
    this.stopAccountLoginTimers();
    const seq = ++this.accountWebLoginOpenSeq;
    if (this.accountWebLoginOpenTimer >= 0) {
      clearTimeout(this.accountWebLoginOpenTimer);
      this.accountWebLoginOpenTimer = -1;
    }
    const hadOtherSheet = this.showSheet || this.scanOpen || this.orderOpen || this.editPlaylistOpen || this.addToPlaylistOpen || this.platformSwitchOpen;
    if (this.showSheet) {
      this.showSheet = false;
    }
    const alreadyLoggedIn: boolean = platform === 'hw'
      ? this.huaweiStatus.loggedIn
      : this.loggedInAccountPlatforms().indexOf(platform) >= 0;
    this.accountTargetPlatform = platform;
    this.accountWebCaptured = false;
    this.accountWebLoginRelogin = alreadyLoggedIn;
    this.accountWebLoginUrl = this.accountWebLoginEntryUrl();
    this.accountWebLoginSessionId += 1;
    // 若同时存在其它 bindSheet 正在收起，等待 260ms 让系统 SheetManager 完成退场后再拉起新 Sheet，防止双 Sheet 并发切换死锁卡死。
    if (hadOtherSheet) {
      this.accountWebLoginOpenTimer = setTimeout(() => {
        this.accountWebLoginOpenTimer = -1;
        if (!this.disposed && seq === this.accountWebLoginOpenSeq) {
          this.accountWebLoginOpen = true;
        }
      }, 260);
    } else {
      this.accountWebLoginOpen = true;
    }
  }

  @Builder private accountWebLoginSheetBuilder() {
    PlatformWebLoginSheet({
      platform: this.accountTargetPlatform,
      sessionId: this.accountWebLoginSessionId,
      entryUrl: this.accountWebLoginUrl,
      relogin: this.accountWebLoginRelogin,
      onCookieCaptured: (plat: string, header: string) => {
        this.closeAccountWebLoginSheet();
        this.loginPlatformAccountCookieAction(plat, header).catch(() => {});
      },
      onNotify: (msg: string) => {
        this.notify(msg, 2200);
      },
      onClose: () => {
        this.closeAccountWebLoginSheet();
      }
    })
  }

  private isHuaweiMergeFavorites(): boolean {
    return this.huaweiStatus.loggedIn && this.isMergedPlatformFavorites();
  }

  private isHuaweiMergeRecent(): boolean {
    return this.huaweiStatus.loggedIn && this.isMergedPlatformRecent();
  }

  private mergeSongsUnique(primary: Song[], secondary: Song[]): Song[] {
    if (!secondary.length) return primary.slice();
    if (!primary.length) return secondary.slice();
    const seen = new Set<string>();
    const out: Song[] = [];
    for (const s of primary) {
      const k = songKey(s);
      if (!seen.has(k)) { seen.add(k); out.push(s); }
    }
    for (const s of secondary) {
      const k = songKey(s);
      if (!seen.has(k)) { seen.add(k); out.push(s); }
    }
    return out;
  }

  private allVipAccountPlatforms(): string[] {
    const out: string[] = [];
    if (this.huaweiStatus.loggedIn && this.huaweiStatus.membership?.isVip) out.push('hw');
    const vips = this.accountsStatus.vipPlatforms ?? [];
    for (let i = 0; i < vips.length; i += 1) out.push(vips[i]);
    return out;
  }

  private displayFavoriteSongs(): Song[] {
    const fav = this.playlists.find((list: MusicPlaylist) => list.isFavorite);
    const localFav = fav?.songs ?? [];
    const merged = this.isMergedPlatformFavorites();
    const dedupeOn = this.accountsStatus.settings.mergeDuplicateSongs !== false;
    const prefPlat = this.accountsStatus.settings.preferredPlayPlatform ?? '';
    const memoKey = `${merged ? 1 : 0}|${dedupeOn ? 1 : 0}|${prefPlat}|${fav?.updatedAt ?? 0}|${localFav.length}|${this.huaweiStatus.loggedIn ? this.huaweiFavoriteTracks.length : -1}|${this.accountFavoriteTracks.length}|${this.likedStorageRev}`;
    if (this.displayFavMemoKey === memoKey) return this.displayFavMemoOut;
    let out: Song[];
    if (!merged) {
      out = localFav;
    } else {
      const extra = this.huaweiStatus.loggedIn
        ? this.mergeSongsUnique(this.huaweiFavoriteTracks, this.accountFavoriteTracks)
        : this.accountFavoriteTracks;
      const combined = this.mergeSongsUnique(localFav, extra);
      out = dedupeOn
        ? dedupeMergedSongs(combined, prefPlat, this.loggedInAccountPlatforms(), this.allVipAccountPlatforms())
        : combined;
    }
    this.displayFavMemoKey = memoKey;
    this.displayFavMemoOut = out;
    return out;
  }

  private displayRecentSongs(): Song[] {
    if (!this.isMergedPlatformRecent()) return this.recentSongs;
    const extra = this.huaweiStatus.loggedIn
      ? this.mergeSongsUnique(this.huaweiRecentTracks, this.accountRecentTracks)
      : this.accountRecentTracks;
    const combined = this.mergeSongsUnique(this.recentSongs, extra);
    if (this.accountsStatus.settings.mergeDuplicateSongs === false) return combined;
    return dedupeMergedSongs(
      combined,
      this.accountsStatus.settings.preferredPlayPlatform ?? '',
      this.loggedInAccountPlatforms(),
      this.allVipAccountPlatforms()
    );
  }

  private displayPlaylistsForLibrary(): MusicPlaylist[] {
    if (!this.isMergedPlatformFavorites()) return this.playlists;
    const mergedFav = this.displayFavoriteSongs();
    const memoKey = `${this.playlists.length}|${this.displayFavMemoKey}|${this.playlists.map((p: MusicPlaylist) => `${p.id}:${p.updatedAt}:${p.songs?.length ?? 0}`).join(',')}`;
    if (this.displayPlaylistsMemoKey === memoKey) return this.displayPlaylistsMemoOut;
    const out = this.playlists.map((pl: MusicPlaylist): MusicPlaylist => {
      if (!pl.isFavorite) return pl;
      return {
        id: pl.id,
        name: pl.name,
        kind: pl.kind,
        songs: mergedFav,
        songIds: mergedFav.map((s: Song) => songKey(s)),
        pcTracks: pl.pcTracks,
        customCover: pl.customCover,
        createdAt: pl.createdAt,
        updatedAt: pl.updatedAt,
        isFavorite: true,
        warning: pl.warning,
        preserveQueue: pl.preserveQueue,
      };
    });
    this.displayPlaylistsMemoKey = memoKey;
    this.displayPlaylistsMemoOut = out;
    return out;
  }

  private isLocalLiked(song: Song): boolean {
    return this.playlists.some((list: MusicPlaylist) => list.isFavorite && (list.songs ?? []).some((item: Song) => songKey(item) === songKey(song)));
  }

  private isHuaweiLiked(song: Song): boolean {
    return this.huaweiFavoriteTracks.some((item: Song) => songKey(item) === songKey(song));
  }

  private reconcileHuaweiLibrary(syncedPlaylists: HuaweiSyncedPlaylistData[] = []): void {
    const cfg = this.huaweiStatus.config;
    const now = Date.now();
    const next: MusicPlaylist[] = this.playlists.slice();

    const upsertList = (id: string, name: string, cover: string, tracks: Song[]): void => {
      const ck = canonicalCloudPlaylistKey(id);
      const idx = next.findIndex((p: MusicPlaylist) => !p.isFavorite && (p.id === id || (ck.length > 0 && canonicalCloudPlaylistKey(p.id) === ck)));
      if (idx >= 0) {
        const old = next[idx];
        next[idx] = {
          id,
          name,
          kind: 'lx',
          songs: tracks,
          songIds: tracks.map((s: Song) => songKey(s)),
          customCover: old.customCover || cover,
          createdAt: old.createdAt,
          updatedAt: now,
          isFavorite: false,
        };
      } else {
        next.push({
          id,
          name,
          kind: 'lx',
          songs: tracks,
          songIds: tracks.map((s: Song) => songKey(s)),
          customCover: cover,
          createdAt: now,
          updatedAt: now,
          isFavorite: false,
        });
      }
    };

    for (const pl of syncedPlaylists) {
      if (!pl.tracks.length && pl.hwKind !== 'owned-playlist') continue;
      upsertList(pl.portableId, pl.name, pl.coverUrl, pl.tracks);
    }

    const favs = huaweiMusic.effectiveFavorites();
    if (!this.huaweiStatus.loggedIn || cfg.mergeFavorites || !favs.length) {
      for (let i = next.length - 1; i >= 0; i -= 1) {
        if (!next[i].isFavorite && next[i].id === 'huawei-favorites') next.splice(i, 1);
      }
    } else {
      const cov = favs.find((s: Song) => s.coverUrl.length > 0)?.coverUrl ?? '';
      upsertList('huawei-favorites', '华为音乐 · 收藏', cov, favs);
    }

    const rec = huaweiMusic.effectiveRecent();
    if (!this.huaweiStatus.loggedIn || cfg.mergeRecent || !rec.length) {
      for (let i = next.length - 1; i >= 0; i -= 1) {
        if (!next[i].isFavorite && next[i].id === 'huawei-recent') next.splice(i, 1);
      }
    } else {
      const cov = rec.find((s: Song) => s.coverUrl.length > 0)?.coverUrl ?? '';
      upsertList('huawei-recent', '华为音乐 · 最近播放', cov, rec);
    }

    this.playlists = deduplicateCloudPlaylists(next);
    if (this.openedPlaylist) {
      if (this.openedPlaylist.isFavorite) {
        const merged = this.displayFavoriteSongs();
        this.openedPlaylist = {
          id: this.openedPlaylist.id, name: this.openedPlaylist.name, kind: this.openedPlaylist.kind,
          songs: merged, songIds: merged.map((s: Song) => songKey(s)), customCover: this.openedPlaylist.customCover,
          createdAt: this.openedPlaylist.createdAt, updatedAt: now, isFavorite: true,
        };
      } else if (this.openedPlaylist.kind === 'recent') {
        const merged = this.displayRecentSongs();
        this.openedPlaylist = {
          id: this.openedPlaylist.id, name: this.openedPlaylist.name, kind: 'recent',
          songs: merged, songIds: merged.map((s: Song) => songKey(s)), createdAt: 0, updatedAt: now,
        };
      } else {
        const matched = next.find((p: MusicPlaylist) => p.id === this.openedPlaylist?.id);
        if (matched) this.openedPlaylist = matched;
      }
    }
    this.syncLikedKeysStorage();
    this.save();
  }

  private async saveHuaweiConfigAction(next: HuaweiMusicConfig, toast: string): Promise<void> {
    const prevDigest = this.huaweiStatus.digestConfigured;
    const prevMergeFav = this.huaweiStatus.config.mergeFavorites;
    const prevMergeRec = this.huaweiStatus.config.mergeRecent;
    await huaweiMusic.saveConfig(next);
    if (prevMergeFav !== next.mergeFavorites) {
      this.accountsStatus = platformAccounts.updateSettings(undefined, next.mergeFavorites);
    }
    this.refreshHuaweiState();
    this.refreshAccountsState();
    if (prevMergeFav !== next.mergeFavorites || prevMergeRec !== next.mergeRecent) {
      this.reconcileHuaweiLibrary();
      this.reconcilePlatformAccountPlaylists();
    }
    if (prevDigest !== this.huaweiStatus.digestConfigured) {
      this.refreshHomeFeed(true, true).catch(() => {});
    }
    if (toast) this.notify(toast, 1800);
  }

  private async startHuaweiBrowserLoginAction(): Promise<void> { this.notify('此版本未安装华为音乐接入模块', 2200); }
  private async refreshHuaweiMembershipAction(): Promise<void> {
    try {
      const m = await huaweiMusic.refreshMembership();
      this.refreshHuaweiState();
      this.notify(`会员信息已刷新：${m.summaryText}`, 2200);
    } catch (error) {
      this.notify('会员刷新失败，请检查登录状态和网络后重试', 2400);
    }
  }

  private async syncHuaweiLibraryAction(silent: boolean = false): Promise<void> {
    if (this.huaweiStatus.syncing) return;
    this.huaweiStatus = {
      configured: this.huaweiStatus.configured, digestConfigured: this.huaweiStatus.digestConfigured,
      loggedIn: this.huaweiStatus.loggedIn, authPending: this.huaweiStatus.authPending, syncing: true,
      config: this.huaweiStatus.config, snsUserId: this.huaweiStatus.snsUserId, displayName: this.huaweiStatus.displayName,
      membership: this.huaweiStatus.membership, syncStats: this.huaweiStatus.syncStats,
      favoriteCount: this.huaweiStatus.favoriteCount, recentCount: this.huaweiStatus.recentCount,
      hasSavedCredential: this.huaweiStatus.hasSavedCredential, savedAccountMasked: this.huaweiStatus.savedAccountMasked,
      autoReloginEnabled: this.huaweiStatus.autoReloginEnabled, sessionUpdatedAt: this.huaweiStatus.sessionUpdatedAt,
      lastError: this.huaweiStatus.lastError,
    };
    try {
      const res = await huaweiMusic.syncLibrary();
      this.refreshHuaweiState();
      this.reconcileHuaweiLibrary(res.playlists);
      this.refreshHomeFeed(true, true).catch(() => {});
      this.triggerAutoSync();
      if (!silent) {
        const s = this.huaweiStatus.syncStats;
        const warn = s && s.warnings.length ? `\n${s.warnings[0]}` : '';
        this.notify(`已同步 ${s?.syncedLists ?? 0} 个歌单（共 ${s?.syncedTracks ?? 0} 首）${warn}`, 2600);
      }
    } catch (error) {
      this.refreshHuaweiState();
      if (!silent) this.notify(`华为音乐同步失败：${(error as Error).message}`, 2800);
    }
  }

  private async logoutHuaweiAccountAction(): Promise<void> {
    await huaweiMusic.logout(true);
    clearPlatformWebSessionAsync('hw').catch(() => {});
    this.refreshHuaweiState();
    this.reconcileHuaweiLibrary();
    this.refreshHomeFeed(true, true).catch(() => {});
    this.notify('已退出华为账号登录', 1800);
  }

  private async togglePlatformFavoriteBidirectionalAction(
    platform: string,
    song: Song,
    forceWant?: boolean,
    silent: boolean = false
  ): Promise<boolean> {
    const p = platform.toLowerCase();
    const label = this.platformFavLabel(p);
    if (p === 'hw') {
      const res = await huaweiMusic.toggleFavoriteBidirectional(song, forceWant);
      this.refreshHuaweiState();
      this.reconcileHuaweiLibrary();
      if (!silent) {
        const suffix = res.cloudSynced ? '（已同步云端）' : (res.note ? `（${res.note}）` : '');
        this.notify((res.added ? `已添加到「${label}」` : `已从「${label}」移出`) + suffix, 2000);
      }
      return res.added;
    }
    const res = await platformAccounts.togglePlatformFavoriteBidirectional(p, song, forceWant);
    this.refreshAccountsState();
    this.reconcilePlatformAccountPlaylists();
    if (!silent) {
      const suffix = res.cloudSynced ? '（已同步云端）' : (res.note ? `（${res.note}）` : '');
      this.notify((res.added ? `已添加到「${label}」` : `已从「${label}」移出`) + suffix, 2000);
    }
    return res.added;
  }

  private parseCloudPlaylistRef(playlistId: string): CloudPlaylistRef | null {
    const id = (playlistId || '').trim();
    if (!id) return null;
    if (id.startsWith('huawei-owned-')) {
      return { platform: 'hw', remoteId: id.slice('huawei-owned-'.length) };
    }
    const prefixes: string[] = ['tx', 'wy', 'kg', 'kw'];
    for (let i = 0; i < prefixes.length; i += 1) {
      const p = prefixes[i];
      if (id.startsWith(`${p}:owned:`)) return { platform: p, remoteId: id.slice(`${p}:owned:`.length) };
      if (id.startsWith(`${p}:pl:`)) return { platform: p, remoteId: id.slice(`${p}:pl:`.length) };
    }
    return null;
  }

  private syncCloudPlaylistSongMutation(playlistId: string, song: Song, add: boolean): void {
    const id = (playlistId || '').trim();
    if (!id) return;
    if (id === 'huawei-favorites') {
      this.togglePlatformFavoriteBidirectionalAction('hw', song, add, true).catch(() => {});
      return;
    }
    if (id === 'tx:fav' || id === 'wy:fav' || id === 'kg:fav' || id === 'kw:fav') {
      this.togglePlatformFavoriteBidirectionalAction(id.slice(0, 2), song, add, true).catch(() => {});
      return;
    }
    const ref = this.parseCloudPlaylistRef(id);
    if (!ref || !ref.remoteId) return;
    if (ref.platform === 'hw') {
      huaweiMusic.changeOwnedPlaylistSong(ref.remoteId, song, add).catch(() => {});
    } else {
      platformAccounts.changePlatformPlaylistSongBidirectional(ref.platform, ref.remoteId, song, add).catch(() => {});
    }
  }

  private syncCloudPlaylistDeleteMutation(playlistId: string): void {
    const ref = this.parseCloudPlaylistRef(playlistId);
    if (!ref || !ref.remoteId) return;
    if (ref.platform === 'hw') {
      huaweiMusic.deleteOwnedPlaylist(ref.remoteId).catch(() => {});
    } else {
      platformAccounts.deletePlatformPlaylistBidirectional(ref.platform, ref.remoteId).catch(() => {});
    }
  }

  private syncLikedKeysStorage(): void {
    const fav = this.playlists.find((list: MusicPlaylist) => list.isFavorite);
    const localKeys = (fav?.songs ?? []).map((item: Song) => songKey(item));
    let keys = this.huaweiStatus.loggedIn
      ? localKeys.concat(this.huaweiFavoriteTracks.map((item: Song) => songKey(item)))
      : localKeys;
    if (this.accountFavoriteTracks.length > 0) {
      keys = keys.concat(this.accountFavoriteTracks.map((item: Song) => songKey(item)));
    }
    setGlobalLikedKeys(keys);
    this.likedStorageRev += 1;
    AppStorage.setOrCreate('lxmine_liked_rev', this.likedStorageRev);
  }
  private likedSignature(): string {
    const fav = this.playlists.find((list: MusicPlaylist) => list.isFavorite);
    const hwPart = this.huaweiStatus.loggedIn ? `:hw${this.huaweiFavoriteTracks.length}` : '';
    const accPart = this.accountFavoriteTracks.length > 0 ? `:acc${this.accountFavoriteTracks.length}` : '';
    return (fav ? `${fav.updatedAt}:${fav.songIds?.length ?? fav.songs?.length ?? 0}` : '0') + hwPart + accPart;
  }
  private liked(song: Song): boolean {
    if (this.likedStorageRev > 0) return isGlobalLikedKey(songKey(song));
    if (this.isLocalLiked(song)) return true;
    if (this.huaweiStatus.loggedIn && this.isHuaweiLiked(song)) return true;
    return this.accountFavoriteTracks.some((item: Song) => songKey(item) === songKey(song));
  }
  private switchSearchQueueToPlaylist(song: Song, target: MusicPlaylist): boolean {
    const k = songKey(song);
    if (this.searchOpen) this.searchAddedPlaylistMap.set(k, target.id);
    if (this.playingFromSearch && this.selected && songKey(this.selected) === k && (target.songs ?? []).length > 0) {
      this.queue = (target.songs ?? []).slice();
      this.playingFromSearch = false;
      this.refreshAutoMixPlan();
      this.savePlayback(true);
      return true;
    }
    return false;
  }
  private likeLocalDirect(song: Song, silent: boolean = false, forceWant?: boolean): boolean {
    let favorite = this.playlists.find((list: MusicPlaylist) => list.isFavorite);
    if (!favorite) { favorite = createPlaylist('我的收藏', true); this.playlists = this.playlists.concat(favorite); }
    const wasLiked = (favorite.songs ?? []).some((item: Song) => songKey(item) === songKey(song));
    const want = forceWant !== undefined ? forceWant : !wasLiked;
    if (want === wasLiked) return want;
    const next = playlistWithSong(favorite, song, !want);
    this.playlists = this.playlists.map((list: MusicPlaylist) => list.id === next.id ? next : list);
    if (this.openedPlaylist?.id === next.id) {
      const merged = this.displayFavoriteSongs();
      this.openedPlaylist = {
        id: next.id, name: next.name, kind: next.kind, songs: merged,
        songIds: merged.map((s: Song) => songKey(s)), customCover: next.customCover,
        createdAt: next.createdAt, updatedAt: next.updatedAt, isFavorite: true,
      };
    }
    this.syncLikedKeysStorage();
    if (want && this.switchSearchQueueToPlaylist(song, next)) {
      if (!silent) this.notify('已收藏，后续播放已切换为「我的收藏」', 2200);
    } else if (!silent) {
      this.notify(!want ? '已取消收藏' : '已添加到「我的收藏」', 1600);
    }
    this.save();
    this.triggerAutoSync();
    return want;
  }

  private like(song: Song): void {
    const platforms = this.loggedInAccountPlatforms();
    if (!this.isMergedPlatformFavorites() && platforms.length > 0) {
      this.huaweiFavoritePickerSong = song;
      this.huaweiCloudFavoriteHint = '';
      this.openSheet('选择收藏位置');
      if (this.huaweiStatus.loggedIn && (song.source === 'hw' || song.source === 'huawei')) {
        huaweiMusic.favoriteExists(song.id).then((res) => {
          if (res.checked && this.huaweiFavoritePickerSong && songKey(this.huaweiFavoritePickerSong) === songKey(song)) {
            this.huaweiCloudFavoriteHint = res.exist ? '华为云端已收藏' : '华为云端未收藏';
          }
        }).catch(() => {});
      }
      return;
    }
    if (this.isMergedPlatformFavorites() && platforms.length > 0) {
      const want = !this.liked(song);
      const mergedCopies: Song[] = [song].concat(song.altSongs ?? []);
      if (!want) {
        for (let i = 0; i < mergedCopies.length; i += 1) {
          if (this.isLocalLiked(mergedCopies[i])) this.likeLocalDirect(mergedCopies[i], false, false);
        }
      } else {
        this.likeLocalDirect(song, false, true);
      }
      const src = normalizeAccountPlatform(song.source ?? '');
      const prefPlat = this.accountsStatus.settings.preferredPlayPlatform ?? '';
      const targetPlatforms: string[] = [];
      const targetSongs: Song[] = [];
      if (!want) {
        for (let i = 0; i < platforms.length; i += 1) {
          const p = platforms[i];
          const matchCopy = mergedCopies.find((c: Song) => this.isSongLikedOnPlatform(c, p));
          if (matchCopy) {
            targetPlatforms.push(p);
            targetSongs.push(matchCopy);
          }
        }
      } else if (prefPlat.length > 0 && platforms.indexOf(prefPlat) >= 0) {
        const matchCopy = mergedCopies.find((c: Song) => normalizeAccountPlatform(c.source ?? '') === prefPlat) ?? song;
        targetPlatforms.push(prefPlat);
        targetSongs.push(matchCopy);
      } else {
        for (let i = 0; i < platforms.length; i += 1) {
          const p = platforms[i];
          if (p === src || p === 'hw') {
            targetPlatforms.push(p);
            targetSongs.push(song);
          }
        }
        if (targetPlatforms.length === 0) {
          targetPlatforms.push(platforms[0]);
          targetSongs.push(song);
        }
      }
      for (let i = 0; i < targetPlatforms.length; i += 1) {
        this.togglePlatformFavoriteBidirectionalAction(targetPlatforms[i], targetSongs[i], want, true).catch(() => {});
      }
      return;
    }
    this.likeLocalDirect(song, false);
  }
  private openBatchCollectPicker(songs: Song[], title: string = '批量收藏歌曲'): void {
    const valid = songs.filter((item: Song) => Boolean(item && songKey(item)));
    if (!valid.length) {
      this.notify('当前列表没有可收藏的歌曲', 1800);
      return;
    }
    this.batchCollectTitle = title;
    this.batchCollectSongs = valid;
    this.batchCollectOpen = true;
  }
  private collectSongsToPlaylist(songs: Song[], targetPlaylistId: string, newPlaylistName: string): void {
    const valid = songs.filter((item: Song) => Boolean(item && songKey(item)));
    if (!valid.length) return;
    let target: MusicPlaylist | undefined;
    let createdNew = false;
    if (targetPlaylistId === '__new__') {
      const cleanName = newPlaylistName.trim() || `歌单 ${this.playlists.length + 1}`;
      const created = createPlaylist(cleanName, false);
      const res = playlistWithSongs(created, valid);
      target = res.playlist;
      this.playlists = this.playlists.concat([target]);
      createdNew = true;
      this.syncLikedKeysStorage();
      this.save();
      this.triggerAutoSync();
      this.notify(`已新建「${target.name}」并收藏 ${res.added} 首歌曲`, 2200);
      return;
    }
    if (targetPlaylistId === '__favorite__') {
      target = this.playlists.find((list: MusicPlaylist) => list.isFavorite);
      if (!target) {
        target = createPlaylist('我的收藏', true);
        this.playlists = [target].concat(this.playlists);
      }
    } else {
      target = this.playlists.find((list: MusicPlaylist) => list.id === targetPlaylistId);
    }
    if (!target) {
      this.notify('未找到目标歌单', 1800);
      return;
    }
    const res = playlistWithSongs(target, valid);
    if (res.added <= 0 && !createdNew) {
      this.notify(`所选歌曲均已在「${target.isFavorite ? '我的收藏' : target.name}」中`, 2000);
      return;
    }
    this.playlists = this.playlists.map((list: MusicPlaylist) => list.id === res.playlist.id ? res.playlist : list);
    if (this.openedPlaylist?.id === res.playlist.id) this.openedPlaylist = res.playlist;
    if (!res.playlist.isFavorite) {
      const existingKeys = new Set<string>((target.songs ?? []).map((s: Song) => songKey(s)));
      for (let i = 0; i < valid.length; i += 1) {
        if (!existingKeys.has(songKey(valid[i]))) {
          this.syncCloudPlaylistSongMutation(res.playlist.id, valid[i], true);
        }
      }
    }
    this.syncLikedKeysStorage();
    this.save();
    this.triggerAutoSync();
    const skipped = valid.length - res.added;
    const targetName = res.playlist.isFavorite ? '我的收藏' : res.playlist.name;
    this.notify(
      skipped > 0
        ? `已向「${targetName}」收藏 ${res.added} 首（跳过 ${skipped} 首重复）`
        : `已向「${targetName}」收藏 ${res.added} 首歌曲`,
      2200,
    );
  }
  private collectSongsBatch(songs: Song[]): void {
    this.collectSongsToPlaylist(songs, '__favorite__', '');
  }
  private addToPlaylist(song: Song): void {
    this.addToPlaylistTarget = song;
    this.addToPlaylistPlatform = '';
    this.addToPlaylistOpen = true;
  }

  private commitAddToPlaylist(list: MusicPlaylist): void {
    const song = this.addToPlaylistTarget;
    if (!song) {
      this.closeAddToPlaylist(false);
      return;
    }
    const next = playlistWithSong(list, song);
    this.playlists = this.playlists.map((item: MusicPlaylist) => item.id === next.id ? next : item);
    if (this.openedPlaylist?.id === next.id) this.openedPlaylist = next;
    const switched = this.switchSearchQueueToPlaylist(song, next);
    if (!list.isFavorite) this.syncCloudPlaylistSongMutation(list.id, song, true);
    this.save();
    this.triggerAutoSync();
    this.message = switched ? `已添加到「${list.name}」，后续播放已切换为该歌单` : `已添加到「${list.name}」`;
    this.notify(this.message, switched ? 2200 : 1800);
    this.returnSheetAfterSub = '';
    this.closeAddToPlaylist(false);
  }
  private isCollectionSavedToLibrary(name: string, songs: Song[]): boolean {
    const clean = (name || '').trim();
    if (!clean) return false;
    return this.playlists.some((p: MusicPlaylist) => !p.isFavorite && p.kind === 'lx' && p.name.trim() === clean && (p.songs?.length ?? 0) === songs.length);
  }
  private canCollectOpenedPlaylist(): boolean {
    const list = this.openedPlaylist;
    if (!list || !(list.songs?.length)) return false;
    if (list.kind === 'local' || list.kind === 'recent') return false;
    return !this.playlists.some((p: MusicPlaylist) => p.id === list.id);
  }
  private collectToLibrary(name: string, songs: Song[], cover: string = ''): void {
    const valid = songs.filter((s: Song) => !!s && !!s.id);
    if (!valid.length) { this.notify('当前列表暂无可收藏的歌曲'); return; }
    const cleanName = (name || '收藏歌单').trim();
    if (this.isCollectionSavedToLibrary(cleanName, valid)) {
      this.notify(`「${cleanName}」已在你的曲库中`, 1800);
      return;
    }
    const created = createPlaylist(cleanName, false);
    const firstCover = (cover || '').trim() || (valid.find((s: Song) => !!(s.coverUrl || '').trim())?.coverUrl ?? '');
    created.songs = valid.slice();
    created.songIds = valid.map(songKey);
    created.customCover = firstCover;
    created.updatedAt = Date.now();
    this.playlists = this.playlists.concat([created]);
    this.save();
    this.triggerAutoSync();
    this.notify(`已收藏「${cleanName}」（${valid.length} 首）到曲库`, 2200);
  }
  private canSwitchInOpenedPlaylist(): boolean {
    const opened = this.openedPlaylist;
    if (!opened || opened.kind === 'local') return false;
    return this.canDeleteOpenedPlaylist() || !!opened.isFavorite || opened.kind === 'recent';
  }
  private openSwitchPlatform(song: Song, scope: string): void {
    if (song.source === 'local') return;
    this.switchTargetSong = song;
    this.switchTargetScope = scope;
    this.platformSwitchOpen = true;
  }
  private applyPlatformSwitch(replacement: Song): void {
    const target = this.switchTargetSong;
    const scope = this.switchTargetScope;
    this.platformSwitchOpen = false;
    if (!target) return;
    const targetKey = songKey(target);
    const replaceInArray = (arr: Song[]): Song[] => {
      const out: Song[] = [];
      const seen = new Set<string>();
      for (const item of arr) {
        const cur = songKey(item) === targetKey ? replacement : item;
        const k = songKey(cur);
        if (seen.has(k)) continue;
        seen.add(k);
        out.push(cur);
      }
      return out;
    };
    const wasSelected = this.selected ? songKey(this.selected) === targetKey : false;
    if (scope === 'playlist' && this.openedPlaylist) {
      const opened = this.openedPlaylist;
      if (opened.kind === 'recent') {
        this.recentSongs = replaceInArray(this.recentSongs);
        this.openedPlaylist = { id: opened.id, name: opened.name, kind: 'recent', songs: this.recentSongs, createdAt: 0, updatedAt: Date.now() };
        saveRecentSongs(JSON.stringify(this.recentSongs)).catch(() => {});
      } else {
        const updated = playlistSongReplaced(opened, targetKey, replacement);
        this.playlists = this.playlists.map((item: MusicPlaylist) => item.id === updated.id ? updated : item);
        this.openedPlaylist = updated;
        this.save();
        this.triggerAutoSync();
      }
    }
    if (scope === 'queue' || scope === 'player' || this.queue.some((item: Song) => songKey(item) === targetKey)) {
      this.queue = replaceInArray(this.queue);
      // 同步回写到包含该曲目的自建/导入歌单，避免下次重新打开还要手动切平台。
      if (scope !== 'playlist') {
        let plChanged = false;
        this.playlists = this.playlists.map((item: MusicPlaylist) => {
          if (item.kind !== 'lx' || !(item.songs ?? []).some((s: Song) => songKey(s) === targetKey)) return item;
          plChanged = true;
          return playlistSongReplaced(item, targetKey, replacement);
        });
        if (plChanged) {
          if (this.openedPlaylist) {
            const refreshed = this.playlists.find((p: MusicPlaylist) => p.id === this.openedPlaylist?.id);
            if (refreshed) this.openedPlaylist = refreshed;
          }
          this.save();
          this.triggerAutoSync();
        }
      }
    }
    if (wasSelected || scope === 'player') {
      this.playSong(replacement, this.queue.length ? this.queue : [replacement], 0, true);
    }
    this.notify(`已切换至 ${platformName(replacement.source ?? '')} 版本`, 1800);
  }
  private persistAutoMatchedSong(original: Song, matched: Song): void {
    const oldKey = songKey(original);
    const merged: Song = {
      source: matched.source,
      id: matched.id,
      name: matched.name || original.name,
      singer: matched.singer || original.singer,
      albumName: matched.albumName || original.albumName,
      albumId: matched.albumId || original.albumId,
      durationMs: matched.durationMs || original.durationMs,
      qualitys: matched.qualitys?.length ? matched.qualitys : original.qualitys,
      coverUrl: matched.coverUrl || original.coverUrl,
      hash: matched.hash,
      hashes: matched.hashes,
      strMediaMid: matched.strMediaMid,
      songId: matched.songId,
    };
    let changed = false;
    this.playlists = this.playlists.map((item: MusicPlaylist) => {
      if (item.kind !== 'lx' || !(item.songs ?? []).some((s: Song) => songKey(s) === oldKey)) return item;
      changed = true;
      return playlistSongReplaced(item, oldKey, merged);
    });
    if (changed) {
      if (this.openedPlaylist) {
        const refreshed = this.playlists.find((p: MusicPlaylist) => p.id === this.openedPlaylist?.id);
        if (refreshed) this.openedPlaylist = refreshed;
      }
      this.save();
    }
    if (this.selected && songKey(this.selected) === oldKey) {
      this.matchedFromKey = oldKey;
    }
  }
  private canRemoveFromOpenedPlaylist(): boolean {
    const opened = this.openedPlaylist;
    if (!opened) return false;
    return this.canDeleteOpenedPlaylist() || !!opened.isFavorite || opened.kind === 'recent';
  }
  private removeSongFromOpenedPlaylist(song: Song): void {
    const opened = this.openedPlaylist;
    if (!opened || !this.canRemoveFromOpenedPlaylist()) return;
    if (opened.kind === 'recent') {
      const target = songKey(song);
      this.recentSongs = this.recentSongs.filter((item: Song) => songKey(item) !== target);
      this.openedPlaylist = { id: opened.id, name: opened.name, kind: 'recent', songs: this.recentSongs, createdAt: 0, updatedAt: Date.now() };
      saveRecentSongs(JSON.stringify(this.recentSongs)).catch(() => {});
      this.notify(`已从最近播放移除「${song.name}」`, 1600);
      return;
    }
    if (opened.isFavorite) {
      this.like(song);
      this.notify(`已取消收藏「${song.name}」`, 1600);
      return;
    }
    const updated = playlistWithoutSongs(opened, new Set<string>([songKey(song)]));
    this.playlists = this.playlists.map((item: MusicPlaylist) => item.id === updated.id ? updated : item);
    this.openedPlaylist = updated;
    this.syncCloudPlaylistSongMutation(opened.id, song, false);
    this.save();
    this.triggerAutoSync();
    this.notify(`已从歌单移除「${song.name}」`, 1600);
  }
  private clearRecentSongs(): void {
    if (!this.recentSongs.length) return;
    this.getUIContext().showAlertDialog({
      title: '清空最近播放',
      message: `确定清空全部 ${this.recentSongs.length} 条最近播放记录？`,
      systemMaterial: musicMenuMaterial(),
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '清空',
        action: () => {
          this.recentSongs = [];
          if (this.openedPlaylist?.kind === 'recent') {
            this.openedPlaylist = { id: this.openedPlaylist.id, name: this.openedPlaylist.name, kind: 'recent', songs: [], createdAt: 0, updatedAt: Date.now() };
          }
          saveRecentSongs('[]').catch(() => {});
          this.notify('已清空最近播放', 1800);
        }
      }
    });
  }
  private isSongInUserLibrary(song: Song | null): boolean {
    if (!song) return true;
    if (song.source === 'local') return true;
    if (this.downloads.offline(song)) return true;
    if (this.liked(song)) return true;
    const key = songKey(song);
    for (const pl of this.playlists) {
      if ((pl.songs ?? []).some((item: Song) => songKey(item) === key)) return true;
    }
    return false;
  }
  @Builder private blockedArtistsSheet() {
    Stack({ alignContent: Alignment.TopStart }) {
      Scroll() {
        Column({ space: 8 }) {
          if (!this.blockedArtists.length) {
            Text('暂无已屏蔽的歌手').fontSize(14).fontColor(MUTED).width('100%').textAlign(TextAlign.Center).padding({ top: 36, bottom: 24 })
          } else {
            ForEach(this.blockedArtists, (artist: string) => {
              Row({ space: 10 }) {
                Text(artist).fontSize(15).fontWeight(FontWeight.Medium).fontColor(TEXT).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                Button('取消屏蔽')
                  .attributeModifier(musicButtonPress)
                  .height(32).padding({ left: 12, right: 12 })
                  .fontSize(12).fontColor(ACCENT).backgroundColor('#2064D2FF').borderRadius(16)
                  .onClick(() => this.unblockArtist(artist))
              }.width('100%').padding({ left: 16, right: 14, top: 12, bottom: 12 })
                .backgroundColor($r('app.color.card_surface')).borderRadius(16)
            }, (artist: string, idx: number) => `${artist}#${idx}`)
          }
        }.width('100%').padding({ left: 20, right: 20, top: 72, bottom: 28 })
      }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring).fadingEdge(false)
        .linearGradientBlur(24, { fractionStops: [[1.0, 0.0], [0.84, 0.06], [0.24, 0.12], [0.0, 0.17]], direction: GradientDirection.Bottom })
      Row({ space: 8 }) {
        Text(`已屏蔽歌手（${this.blockedArtists.length}）`).fontSize(18).fontWeight(FontWeight.Bold).fontColor(TEXT).layoutWeight(1)
        if (this.blockedArtists.length > 0) {
          Button('清空全部').attributeModifier(musicButtonPress).height(34).padding({ left: 12, right: 12 })
            .fontSize(13).fontColor('#FF6B6B').backgroundColor(Color.Transparent)
            .onClick(() => this.clearBlockedArtists())
        }
        Button('完成').attributeModifier(musicButtonPress).height(34).padding({ left: 12, right: 12 })
          .fontSize(14).fontWeight(FontWeight.Medium).fontColor(ACCENT).backgroundColor(Color.Transparent)
          .onClick(() => { this.blockedArtistsOpen = false; })
      }.width('100%').padding({ left: 24, right: 16, top: 18, bottom: 12 })
    }.width('100%').height('100%')
  }
  @Builder private pickBlockArtistSheet() {
    Column({ space: 12 }) {
      Text('选择要屏蔽的歌手').fontSize(18).fontWeight(FontWeight.Bold).fontColor(TEXT).width('100%')
      Text('屏蔽后，首页推荐与随心听将不再出现该歌手的作品；可随时在设置中取消屏蔽。').fontSize(12).fontColor(MUTED).width('100%')
      Column({ space: 6 }) {
        ForEach(this.pendingBlockArtists, (artist: string) => {
          Row({ space: 10 }) {
            Text(artist).fontSize(15).fontWeight(FontWeight.Medium).fontColor(TEXT).layoutWeight(1)
            Text('屏蔽').fontSize(13).fontWeight(FontWeight.Medium).fontColor('#FF6B6B')
          }.width('100%').padding({ left: 16, right: 16, top: 13, bottom: 13 })
            .backgroundColor($r('app.color.card_surface')).borderRadius(14)
            .onClick(() => {
              this.pendingBlockArtistOpen = false;
              this.blockArtist(artist);
            })
        }, (artist: string, idx: number) => `${artist}#${idx}`)
      }.width('100%')
      Row({ space: 12 }) {
        Blank()
        Button('取消').attributeModifier(musicButtonPress).height(36).padding({ left: 14, right: 14 })
          .fontSize(14).fontColor(MUTED).backgroundColor(Color.Transparent)
          .onClick(() => { this.pendingBlockArtistOpen = false; })
        if (this.pendingBlockArtists.length > 1) {
          Button('全部屏蔽').attributeModifier(musicButtonPress).height(36).padding({ left: 14, right: 14 })
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor('#FF6B6B').backgroundColor('#22FF453A').borderRadius(18)
            .onClick(() => {
              const all = this.pendingBlockArtists.slice();
              this.pendingBlockArtistOpen = false;
              for (const a of all) this.blockArtist(a);
            })
        }
      }.width('100%')
    }.width('100%').padding({ left: 24, right: 24, top: 22, bottom: 28 })
  }
  private purgeHiddenFromFeedsAndRecent(): void {
    const dislikedSet = new Set<string>(this.dislikedKeys);
    const blockedNorms = new Set<string>(this.blockedArtists.map((a: string) => normArtistToken(a)).filter((n: string) => n.length > 0));
    const keep = (s: Song): boolean => !isSongHidden(s, dislikedSet, blockedNorms);
    const nextRecent = this.recentSongs.filter(keep);
    if (nextRecent.length !== this.recentSongs.length) {
      this.recentSongs = nextRecent;
      saveRecentSongs(JSON.stringify(nextRecent)).catch(() => {});
      if (this.openedPlaylist?.kind === 'recent') {
        this.openedPlaylist = {
          id: this.openedPlaylist.id, name: this.openedPlaylist.name, kind: this.openedPlaylist.kind,
          songs: nextRecent, createdAt: this.openedPlaylist.createdAt, updatedAt: Date.now(),
          isFavorite: this.openedPlaylist.isFavorite, customCover: this.openedPlaylist.customCover
        };
      }
    }
    if (this.homeFeed) {
      const filtered = filterHomeFeed(this.homeFeed, this.dislikedKeys, this.blockedArtists);
      this.homeFeed = filtered;
      this.homeFeedCache.set('all', filtered);
      saveHomeCache('all', JSON.stringify(filtered)).catch(() => {});
    }
    if (this.pendingHomeFeed) {
      this.pendingHomeFeed = filterHomeFeed(this.pendingHomeFeed, this.dislikedKeys, this.blockedArtists);
    }
    if (this.openedPlaylist && (this.openedPlaylist.id === 'daily-30' || this.openedPlaylist.kind === 'similar')) {
      const kept = (this.openedPlaylist.songs ?? []).filter(keep);
      if (kept.length !== (this.openedPlaylist.songs ?? []).length) {
        this.openedPlaylist = {
          id: this.openedPlaylist.id, name: this.openedPlaylist.name, kind: this.openedPlaylist.kind,
          songs: kept, createdAt: this.openedPlaylist.createdAt, updatedAt: Date.now(),
          preserveQueue: this.openedPlaylist.preserveQueue
        };
      }
    }
  }
  private dislikeSong(song: Song, closeSheet: boolean = false): void {
    const key = songKey(song);
    const canonical = canonicalSongKey(song);
    const nextList: string[] = [];
    const seen = new Set<string>();
    const addEntry = (entry: string): void => {
      if (entry && !seen.has(entry)) { seen.add(entry); nextList.push(entry); }
    };
    addEntry(key);
    if (canonical.length > 2) addEntry(canonical);
    for (const old of this.dislikedKeys) addEntry(old);
    this.dislikedKeys = nextList.slice(0, 600);
    recordDislikeHabit(song);
    this.save();
    this.purgeHiddenFromFeedsAndRecent();
    this.roamPool = this.roamPool.filter((s: Song) => songKey(s) !== key && canonicalSongKey(s) !== canonical);
    if (this.roamLastSong && (songKey(this.roamLastSong) === key || canonicalSongKey(this.roamLastSong) === canonical)) {
      this.roamLastSong = null; this.roamLastPositionMs = 0; this.roamLastReasonText = '';
    }
    if (closeSheet) this.showSheet = false;
    this.notify(`已屏蔽「${song.name}」，将不再向你推荐`, 1800);
    const cur = this.selected;
    const isCurrent = cur !== null && (songKey(cur) === key || canonicalSongKey(cur) === canonical);
    if (isCurrent) {
      if (this.roamMode) {
        this.advanceRoam(1, false, true).catch(() => {});
        return;
      }
      const nextQueue = this.queue.filter((s: Song) => songKey(s) !== key && canonicalSongKey(s) !== canonical);
      const curIdx = this.queue.findIndex((s: Song) => songKey(s) === songKey(cur!));
      if (nextQueue.length > 0) {
        const nextIdx = curIdx >= 0 ? (curIdx % nextQueue.length) : 0;
        this.queue = nextQueue;
        this.playSong(nextQueue[nextIdx], nextQueue, 0, true).catch(() => {});
      } else {
        this.queue = [];
        this.player.pause().catch(() => {});
      }
    }
  }
  private dislikeCurrentSong(): void {
    if (!this.selected) return;
    this.dislikeSong(this.selected, true);
  }
  private requestBlockArtistForSong(song: Song, closeSheet: boolean = false): void {
    if (closeSheet) this.showSheet = false;
    const artists = splitArtists(song.singer);
    if (!artists.length) {
      this.notify('当前歌曲没有可屏蔽的歌手信息', 1800);
      return;
    }
    if (artists.length === 1) {
      this.blockArtist(artists[0]);
      return;
    }
    this.pendingBlockArtists = artists;
    setTimeout(() => {
      if (!this.disposed) this.pendingBlockArtistOpen = true;
    }, closeSheet ? 220 : 0);
  }
  private blockArtist(artistName: string): void {
    const clean = artistName.trim();
    const norm = normArtistToken(clean);
    if (!clean || !norm) return;
    const exists = this.blockedArtists.some((a: string) => normArtistToken(a) === norm);
    if (!exists) {
      this.blockedArtists = [clean, ...this.blockedArtists].slice(0, 200);
    }
    recordDislikeHabit({ source: 'wy', id: '', name: '', singer: clean, albumName: '', albumId: '', durationMs: 0, qualitys: [], coverUrl: '' });
    this.save();
    this.purgeHiddenFromFeedsAndRecent();
    const blockedSet = new Set<string>([norm]);
    this.roamPool = this.roamPool.filter((s: Song) => !isArtistBlocked(s.singer, blockedSet));
    if (this.roamLastSong && isArtistBlocked(this.roamLastSong.singer, blockedSet)) {
      this.roamLastSong = null; this.roamLastPositionMs = 0; this.roamLastReasonText = '';
    }
    const cur = this.selected;
    if (cur && isArtistBlocked(cur.singer, blockedSet)) {
      if (this.roamMode) {
        this.notify(`已屏蔽歌手「${clean}」，将不再向你推荐`, 2200);
        this.advanceRoam(1, false, true).catch(() => {});
        return;
      }
      const nextQueue = this.queue.filter((s: Song) => !isArtistBlocked(s.singer, blockedSet));
      const curIdx = this.queue.findIndex((s: Song) => songKey(s) === songKey(cur));
      if (nextQueue.length > 0) {
        const nextIdx = curIdx >= 0 ? (curIdx % nextQueue.length) : 0;
        this.queue = nextQueue;
        this.playSong(nextQueue[nextIdx], nextQueue, 0, true).catch(() => {});
      } else {
        this.queue = [];
        this.player.pause().catch(() => {});
      }
    }
    this.notify(`已屏蔽歌手「${clean}」，将不再向你推荐`, 2200);
  }
  private unblockArtist(artistName: string): void {
    const norm = normArtistToken(artistName);
    this.blockedArtists = this.blockedArtists.filter((a: string) => normArtistToken(a) !== norm);
    this.save();
    if (!this.blockedArtists.length) this.blockedArtistsOpen = false;
    this.notify(`已取消屏蔽「${artistName}」`, 1800);
  }
  private clearBlockedArtists(): void {
    this.blockedArtists = [];
    this.blockedArtistsOpen = false;
    this.save();
    this.notify('已清空屏蔽歌手列表', 1800);
  }
  private buildRoamSeedSongs(): Song[] {
    const dislikedSet = new Set<string>(this.dislikedKeys);
    const blockedSet = new Set<string>(this.blockedArtists.map((a: string) => normArtistToken(a)).filter((n: string) => n.length > 0));
    const out: Song[] = [];
    const seen = new Set<string>();
    const addIfValid = (song: Song): void => {
      if (!song || !song.name || song.source === 'local') return;
      if (isSongHidden(song, dislikedSet, blockedSet)) return;
      const ck = canonicalSongKey(song) || songKey(song);
      if (seen.has(ck)) return;
      seen.add(ck);
      out.push(song);
    };
    // 1. 当前歌曲 + 最近真实听歌优先（实时响应当下听歌心情）
    if (this.selected) addIfValid(this.selected);
    for (const s of this.recentSongs.slice(0, 4)) addIfValid(s);
    // 2. 收藏歌单按天 + 批次动态轮换采样，避免每天锁死前 6 首老收藏
    const fav = this.playlists.find((p: MusicPlaylist) => Boolean(p.isFavorite));
    const cleanFavs = (fav?.songs ?? []).filter((s: Song) => Boolean(s) && s.source !== 'local' && !isSongHidden(s, dislikedSet, blockedSet));
    if (cleanFavs.length > 0) {
      const daySlot = Math.floor(Date.now() / 86400000);
      const shift = Math.abs(daySlot * 3 + this.roamBatchSeed * 5) % cleanFavs.length;
      for (let i = 0; i < Math.min(6, cleanFavs.length); i += 1) {
        addIfValid(cleanFavs[(shift + i * 2) % cleanFavs.length]);
      }
    }
    // 3. 补充其余最近播放，拓宽探索池
    for (const s of this.recentSongs.slice(4, 10)) addIfValid(s);
    return out.slice(0, 12);
  }
  private roamFallbackSongs(excludeSet: Set<string>, dislikedSet: Set<string>, blockedSet: Set<string>): Song[] {
    const collect = (useExclude: boolean): Song[] => {
      const out: Song[] = [];
      const seen = new Set<string>(useExclude ? excludeSet : []);
      if (!useExclude && this.selected) {
        seen.add(songKey(this.selected));
        const ck = canonicalSongKey(this.selected);
        if (ck) seen.add(ck);
      }
      const pushList = (list: Song[] | undefined, reason: string): void => {
        if (!list) return;
        for (const s of list) {
          if (!s || !s.name || isSongHidden(s, dislikedSet, blockedSet)) continue;
          const k = songKey(s);
          const ck = canonicalSongKey(s);
          if (seen.has(k) || (ck.length > 0 && seen.has(ck))) continue;
          seen.add(k);
          if (ck.length > 0) seen.add(ck);
          if (!this.roamReasons.has(k)) this.roamReasons.set(k, reason);
          out.push(s);
        }
      };
      pushList(this.homeFeed?.forYou, '猜你喜欢');
      pushList(this.homeFeed?.dailySongs, '每日推荐');
      pushList(this.homeFeed?.newSongs, '新歌探索');
      const fav = this.playlists.find((p: MusicPlaylist) => Boolean(p.isFavorite));
      pushList(fav?.songs, '常听收藏');
      pushList(this.recentSongs, '最近常听');
      pushList(this.queue, '当前队列');
      return out;
    };
    const strict = collect(true);
    return strict.length > 0 ? strict : collect(false);
  }
  private async waitHostReadyForRoam(maxWaitMs: number = 3500): Promise<boolean> {
    if (this.hostReady) return true;
    const deadline = Date.now() + maxWaitMs;
    while (!this.hostReady && !this.disposed && Date.now() < deadline) {
      await new Promise<void>((resolve) => setTimeout(resolve, 100));
    }
    return this.hostReady && !this.disposed;
  }
  private async fetchRoamPool(resetSeen: boolean): Promise<void> {
    // 若已有随心听推荐请求在途，直接复用并等待该 Promise 完成，绝不直接 return 空池误报「请检查网络后重试」
    if (this.roamFetchPromise) {
      await this.roamFetchPromise;
      return;
    }
    this.roamLoading = true;
    const token = ++this.roamToken;
    const task = (async (): Promise<void> => {
      try {
        if (resetSeen) {
          this.roamSeenKeys = [];
          if (this.selected) {
            const ck = canonicalSongKey(this.selected);
            if (ck) this.roamSeenKeys.push(ck);
            this.roamSeenKeys.push(songKey(this.selected));
          }
        }
        const dislikedSet = new Set<string>(this.dislikedKeys);
        const blockedSet = new Set<string>(this.blockedArtists.map((a: string) => normArtistToken(a)).filter((n: string) => n.length > 0));
        const excludeSet = new Set<string>(this.loadPersistedRoamSeen().concat(this.roamSeenKeys));
        for (const s of this.roamPool) {
          excludeSet.add(songKey(s));
          const ck = canonicalSongKey(s);
          if (ck) excludeSet.add(ck);
        }
        if (this.selected) {
          excludeSet.add(songKey(this.selected));
          const ck = canonicalSongKey(this.selected);
          if (ck) excludeSet.add(ck);
        }
        const seeds = this.buildRoamSeedSongs();
        const liveBatchSeed = (++this.roamBatchSeed) + (Math.floor(Date.now() / 3600000) & 0xFFFF);
        let items: Song[] = [];
        const ready = await this.waitHostReadyForRoam(3500);
        if (token !== this.roamToken || this.disposed) return;
        if (ready) {
          const res = await fetchRoamBatch(
            this.host,
            seeds,
            Array.from(excludeSet).slice(0, 400),
            this.dislikedKeys,
            this.blockedArtists,
            getHabitArtistScores(),
            liveBatchSeed,
            20
          );
          if (token !== this.roamToken || this.disposed) return;
          res.reasons.forEach((v: string, k: string) => { this.roamReasons.set(k, v); });
          items = res.items;
        }
        if (!items.length) {
          items = this.roamFallbackSongs(excludeSet, dislikedSet, blockedSet);
        }
        const localSeen = new Set<string>(excludeSet);
        const additions: Song[] = [];
        for (const s of items) {
          if (isSongHidden(s, dislikedSet, blockedSet)) continue;
          const k = songKey(s);
          const ck = canonicalSongKey(s);
          if (localSeen.has(k) || (ck.length > 0 && localSeen.has(ck))) continue;
          localSeen.add(k);
          if (ck.length > 0) localSeen.add(ck);
          additions.push(s);
        }
        if (!additions.length && items.length) {
          const curK = this.selected ? songKey(this.selected) : '';
          for (const s of items) {
            if (isSongHidden(s, dislikedSet, blockedSet)) continue;
            if (curK && songKey(s) === curK) continue;
            additions.push(s);
          }
        }
        if (additions.length) {
          this.persistRoamSeenSongs(additions);
          this.roamPool = this.roamPool.concat(additions).slice(0, 60);
          if (this.hostReady) {
            hydrateSongCovers(this.host, additions.slice(0, 12)).then((covers: Map<string, string>) => {
              if (this.disposed || !covers.size) return;
              this.roamPool = applyCoversToSongs(this.roamPool, covers);
            }).catch(() => {});
          }
        }
      } finally {
        if (token === this.roamToken) {
          this.roamLoading = false;
          this.roamFetchPromise = null;
        }
      }
    })();
    this.roamFetchPromise = task;
    await task;
  }
  private ensureRoamPool(): void {
    if (!this.roamMode || this.roamLoading || this.roamPool.length >= 8) return;
    this.fetchRoamPool(false).catch(() => {});
  }
  private async advanceRoam(step: number, fromAutoAdvance: boolean = false, skipHistory: boolean = false): Promise<void> {
    const seq = ++this.roamAdvanceSeq;
    if (step < 0) {
      if (!this.roamHistory.length) {
        this.notify('已经是随心听第一首了', 1600);
        return;
      }
      const prev = this.roamHistory.pop()!;
      if (this.selected) this.roamPool.unshift(this.selected);
      this.roamReasonText = this.roamReasons.get(songKey(prev)) ?? '随心听模式 · 无限推荐';
      await this.playSong(prev, [prev], 0, true, false, false, false, fromAutoAdvance, true);
      return;
    }
    const dislikedSet = new Set<string>(this.dislikedKeys);
    const blockedSet = new Set<string>(this.blockedArtists.map((a: string) => normArtistToken(a)).filter((n: string) => n.length > 0));
    const popValid = (): Song | null => {
      while (this.roamPool.length > 0) {
        const cand = this.roamPool.shift()!;
        if (!isSongHidden(cand, dislikedSet, blockedSet)) return cand;
      }
      return null;
    };
    let next = popValid();
    if (!next) {
      await this.fetchRoamPool(false);
      if (seq !== this.roamAdvanceSeq || this.disposed) return;
      next = popValid();
    }
    if (!next) {
      await this.fetchRoamPool(true);
      if (seq !== this.roamAdvanceSeq || this.disposed) return;
      next = popValid();
    }
    if (!next) {
      this.notify('暂时没有获取到新的随心听推荐，请检查网络后重试', 2200);
      return;
    }
    if (this.selected && !skipHistory) {
      this.roamHistory.push(this.selected);
      if (this.roamHistory.length > 80) this.roamHistory.shift();
    }
    const k = songKey(next);
    const ck = canonicalSongKey(next);
    if (ck && !this.roamSeenKeys.includes(ck)) this.roamSeenKeys.push(ck);
    if (!this.roamSeenKeys.includes(k)) this.roamSeenKeys.push(k);
    if (this.roamSeenKeys.length > 400) this.roamSeenKeys = this.roamSeenKeys.slice(-300);
    this.roamReasonText = this.roamReasons.get(k) ?? '随心听模式 · 无限推荐';
    await this.playSong(next, [next], 0, true, false, false, false, fromAutoAdvance, true);
    this.ensureRoamPool();
  }
  private async startRoamMode(forceNext: boolean = false): Promise<void> {
    const wasRoam = this.roamMode;
    this.roamMode = true;
    if (wasRoam && this.selected && !forceNext) {
      if (!this.playing && !this.resolving) this.toggle();
      this.ensureRoamPool();
      return;
    }
    if (!forceNext && this.roamLastSong) {
      const dislikedSet = new Set<string>(this.dislikedKeys);
      const blockedSet = new Set<string>(this.blockedArtists.map((a: string) => normArtistToken(a)).filter((n: string) => n.length > 0));
      if (!isSongHidden(this.roamLastSong, dislikedSet, blockedSet)) {
        const resumeSong = this.roamLastSong;
        const resumePos = Math.max(0, this.roamLastPositionMs);
        this.roamReasonText = this.roamLastReasonText || this.roamReasons.get(songKey(resumeSong)) || '随心听模式 · 无限推荐';
        await this.playSong(resumeSong, [resumeSong], resumePos, true, false, false, false, false, true);
        this.ensureRoamPool();
        return;
      }
      this.roamLastSong = null; this.roamLastPositionMs = 0; this.roamLastReasonText = '';
    }
    await this.advanceRoam(1, false, !wasRoam);
  }
  private roamSplitLayout(): boolean {
    return this.viewportWidth >= 720 && this.viewportHeight >= 460;
  }
  private roamCardMaxWidth(): number {
    if (this.roamSplitLayout()) {
      return Math.min(1120, Math.max(660, Math.round(this.viewportWidth * 0.84)));
    }
    return Math.min(580, Math.max(320, Math.round(this.viewportWidth * 0.92)));
  }
  private roamArtSize(): number {
    const availH = Math.max(320, this.viewportHeight - this.headerHeight() - this.bottomInset - 190);
    if (this.roamSplitLayout()) {
      return Math.round(Math.max(230, Math.min(400, this.viewportWidth * 0.30, availH * 0.66)));
    }
    return Math.round(Math.max(200, Math.min(310, this.viewportWidth * 0.56, availH * 0.44)));
  }
  private roamTitleFontSize(): number {
    if (this.roamSplitLayout()) return Math.round(Math.max(26, Math.min(42, this.viewportWidth * 0.026)));
    return Math.round(Math.max(21, Math.min(28, this.viewportWidth * 0.055)));
  }
  private roamSingerFontSize(): number {
    if (this.roamSplitLayout()) return Math.round(Math.max(15, Math.min(21, this.viewportWidth * 0.013)));
    return 14;
  }
  private roamBtnSize(): number {
    return this.roamSplitLayout() ? Math.round(Math.max(48, Math.min(56, this.viewportHeight * 0.058))) : 46;
  }
  private roamIconSize(): number {
    return this.roamSplitLayout() ? 22 : 20;
  }
  @LocalBuilder private roamArtBlock(artSize: number) {
    Stack({ alignContent: Alignment.Center }) {
      Image($r('app.media.ic_roam')).width(Math.round(artSize * 0.28)).height(Math.round(artSize * 0.28)).fillColor('#E0FFFFFF')
      if (this.roamMode && this.selected?.coverUrl) {
        Image(this.selected.coverUrl)
          .width('100%').height('100%')
          .objectFit(ImageFit.Cover)
      }
    }
    .width(artSize).height(artSize)
    .borderRadius(Math.round(artSize * 0.115)).clip(true)
    .linearGradient({ angle: 135, colors: [['#1B2A4A', 0], ['#0F172A', 1]] })
    .border({ width: 0.8, color: '#28FFFFFF' })
    .onClick(() => {
      if (this.roamMode && this.selected) this.showPlayer = true;
      else this.startRoamMode(false).catch(() => {});
    })
  }
  @LocalBuilder private roamMetaBlock(split: boolean) {
    Column({ space: split ? 20 : 16 }) {
      Row({ space: 7 }) {
        Row().width(split ? 8 : 7).height(split ? 8 : 7).borderRadius(4).backgroundColor(ACCENT)
        Text(this.roamMode && this.selected
          ? (this.roamReasonText || '随心听模式 · 无限推荐')
          : (this.roamLoading ? '正在计算推荐口味…' : '点击立即开启随心听'))
          .fontSize(split ? 13.5 : 12).fontWeight(FontWeight.Medium).fontColor(ACCENT)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .padding({ left: split ? 15 : 12, right: split ? 15 : 12, top: split ? 6 : 5, bottom: split ? 6 : 5 })
      .borderRadius(999)
      .backgroundColor('#2264D2FF')
      .border({ width: 0.6, color: '#5564D2FF' })

      Column({ space: split ? 8 : 5 }) {
        Text(this.roamMode && this.selected ? this.selected.name : '随心听无线电台')
          .fontSize(this.roamTitleFontSize()).fontWeight(FontWeight.Bold).fontColor(TEXT)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .textAlign(split ? TextAlign.Start : TextAlign.Center)
        Text(this.roamMode && this.selected ? (this.selected.singer || '未知歌手') : '根据收藏、常听与相似歌单持续发现合拍好歌')
          .fontSize(this.roamSingerFontSize()).fontColor(MUTED)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .textAlign(split ? TextAlign.Start : TextAlign.Center)
      }.width('100%').alignItems(split ? HorizontalAlign.Start : HorizontalAlign.Center)

      Row({ space: split ? 16 : 14 }) {
        Button({ type: ButtonType.Circle }) {
          Image(this.roamMode && this.selected ? $r('app.media.fullscreen') : $r('app.media.ic_play'))
            .width(this.roamIconSize()).height(this.roamIconSize())
            .fillColor('#081018')
        }
          .attributeModifier(musicButtonPress)
          .width(this.roamBtnSize()).height(this.roamBtnSize()).padding(0)
          .backgroundColor(ACCENT)
          .accessibilityText(this.roamMode && this.selected ? '打开播放页' : '立即开始播放')
          .onClick(() => {
            if (this.roamMode && this.selected) this.showPlayer = true;
            else this.startRoamMode(false).catch(() => {});
          })
        MaterialBall({
          icon: $r('app.media.ic_next'),
          label: '下一首',
          diameter: this.roamBtnSize(),
          action: () => { this.startRoamMode(true).catch(() => {}); }
        })
        MaterialBall({
          icon: $r('app.media.ic_ipod'),
          label: 'iPod 转盘',
          diameter: this.roamBtnSize(),
          action: () => { this.enterRoamIpodMode(); }
        }).id('roam-ipod-open')
        if (this.roamMode && this.selected) {
          RoamLikeBall({
            liked: this.liked(this.selected),
            diameter: this.roamBtnSize(),
            action: () => { if (this.selected) this.like(this.selected); }
          })
          MaterialBall({
            icon: $r('app.media.ic_dislike'),
            label: '不感兴趣',
            diameter: this.roamBtnSize(),
            action: () => { if (this.selected) this.dislikeSong(this.selected); }
          })
        }
      }
      .width('100%')
      .justifyContent(split ? FlexAlign.Start : FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .margin({ top: 4 })
    }
    .alignItems(split ? HorizontalAlign.Start : HorizontalAlign.Center)
  }
  @LocalBuilder private roamView() {
    Scroll(this.roamScroller) {
      Column() {
        if (this.roamSplitLayout()) {
          Row({ space: Math.round(Math.max(32, Math.min(60, this.viewportWidth * 0.04))) }) {
            this.roamArtBlock(this.roamArtSize())
            Column() {
              this.roamMetaBlock(true)
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          }
          .width('100%').constraintSize({ maxWidth: this.roamCardMaxWidth() })
          .padding({
            left: Math.round(Math.max(32, Math.min(56, this.viewportWidth * 0.038))),
            right: Math.round(Math.max(32, Math.min(56, this.viewportWidth * 0.038))),
            top: Math.round(Math.max(30, Math.min(52, this.viewportHeight * 0.048))),
            bottom: Math.round(Math.max(30, Math.min(52, this.viewportHeight * 0.048)))
          })
          .borderRadius(34)
          .backgroundColor(this.stageLight() ? '#B8FFFFFF' : '#12FFFFFF')
          .border({ width: 0.6, color: this.stageLight() ? '#18000000' : '#1FFFFFFF' })
          .alignItems(VerticalAlign.Center)
        } else {
          Column({ space: 18 }) {
            this.roamArtBlock(this.roamArtSize())
            this.roamMetaBlock(false)
          }
          .width('100%').constraintSize({ maxWidth: this.roamCardMaxWidth() })
          .padding({ left: 24, right: 24, top: 28, bottom: 24 })
          .borderRadius(30)
          .backgroundColor(this.stageLight() ? '#B8FFFFFF' : '#12FFFFFF')
          .border({ width: 0.6, color: this.stageLight() ? '#18000000' : '#1FFFFFFF' })
          .alignItems(HorizontalAlign.Center)
        }
      }
      .width('100%')
      .constraintSize({ minHeight: Math.max(360, this.viewportHeight - this.headerHeight() - this.bottomInset - 150) })
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .padding({ top: this.headerHeight() + 18, bottom: this.bottomInset + 148 })
    }
    .width('100%').height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
  }
  private enterRoamIpodMode(): void {
    this.ipodMode = 0;
    this.clearIpodDrag();
    this.playbackClock.positionMs = this.livePositionMs;
    this.playbackClock.duration = this.duration;
    this.roamIpodMode = true;
    this.roamIpodLocked = false;
    if (!this.roamMode || !this.selected) {
      this.startRoamMode(false).catch(() => {});
    }
  }
  private exitRoamIpodMode(): void {
    this.clearIpodDrag();
    this.roamIpodMode = false;
    this.roamIpodLocked = false;
  }
  private roamIpodGuard(fn: () => void): void {
    if (this.roamIpodLocked) {
      return;
    }
    fn();
  }
  // 0 音量，1 进度，2 切歌。只在松手后提交一次进度或切歌。
  @State private ipodMode: number = 0;
  @State private ipodPreview: number = -1;
  @State private ipodFeedback: string = '';
  private ipodLastTick: number = 0;
  private ipodAngle: number = 0;
  private ipodCarry: number = 0;
  private ipodSteps: number = 0;
  private ipodTouching: boolean = false;
  private ipodStartMs: number = 0;
  private ipodKey: string = '';

  private tickIpod(): void {
    const now = Date.now();
    if (isHarmonyPc() || now - this.ipodLastTick < 45) return;
    this.ipodLastTick = now;
    try {
      vibrator.startVibration({ type: 'time', duration: 12 }, { usage: 'touch' }).catch(() => {});
    } catch (_) {}
  }
  private clearIpodDrag(): void {
    this.ipodTouching = false;
    this.ipodFeedback = '';
    this.ipodPreview = -1;
    this.ipodSteps = 0;
    this.ipodCarry = 0;
  }
  private cycleIpodMode(): void {
    if (this.roamIpodLocked) return;
    this.clearIpodDrag();
    this.ipodMode = (this.ipodMode + 1) % 3;
    this.tickIpod();
  }
  private ipodHint(): string {
    if (this.roamIpodLocked) return '已锁定';
    if (this.ipodFeedback) return this.ipodFeedback;
    if (this.ipodMode === 1) return '转动快进快退 · 松手定位';
    if (this.ipodMode === 2) return '逆转上一首 · 顺转下一首';
    return '转动调音量 · 长按中键切换';
  }
  private beginIpodDrag(e: GestureEvent, size: number, center: number): void {
    this.clearIpodDrag();
    if (this.roamIpodLocked || !e.fingerList.length) return;
    const x = e.fingerList[0].localX - e.offsetX - size / 2;
    const y = e.fingerList[0].localY - e.offsetY - size / 2;
    const radius = Math.hypot(x, y);
    if (radius < center / 2 || radius > size / 2 + 3) return;
    this.ipodTouching = true;
    this.ipodAngle = Math.atan2(y, x);
    this.ipodStartMs = this.playbackClock.positionMs;
    this.ipodKey = this.selected ? songKey(this.selected) : '';
    this.turnIpod(e, size, center);
  }
  private turnIpod(e: GestureEvent, size: number, center: number): void {
    if (this.roamIpodLocked || !this.ipodTouching || !e.fingerList.length) return;
    const x = e.fingerList[0].localX - size / 2;
    const y = e.fingerList[0].localY - size / 2;
    if (Math.hypot(x, y) < center / 2) { this.clearIpodDrag(); return; }
    const angle = Math.atan2(y, x);
    const delta = angle - this.ipodAngle;
    this.ipodAngle = angle;
    this.ipodCarry += Math.atan2(Math.sin(delta), Math.cos(delta)) * 180 / Math.PI;
    const step = Math.trunc(this.ipodCarry / 12);
    if (step === 0) return;
    this.ipodCarry -= step * 12;
    this.ipodSteps += step;
    this.tickIpod();
    if (this.ipodMode === 0) {
      this.applyVolume(this.volume + step * 0.02);
      this.ipodFeedback = '音量 ' + Math.round(this.volume * 100) + '%';
    } else if (this.ipodMode === 1) {
      if (this.duration <= 0) { this.ipodFeedback = '等待歌曲加载'; return; }
      this.ipodPreview = Math.min(this.duration, Math.max(0, this.ipodStartMs + this.ipodSteps * 2000));
      this.ipodFeedback = '定位到 ' + this.formatIpodClock(this.ipodPreview);
    } else {
      this.ipodFeedback = Math.abs(this.ipodSteps) < 3 ? '再转一点切歌' : (this.ipodSteps > 0 ? '松手播放下一首' : '松手播放上一首');
    }
  }
  private commitIpodDrag(): void {
    const steps = this.ipodSteps;
    const preview = this.ipodPreview;
    const valid = this.ipodTouching && !this.roamIpodLocked && this.roamIpodMode &&
      this.ipodKey === (this.selected ? songKey(this.selected) : '');
    this.clearIpodDrag();
    if (!valid) return;
    if (this.ipodMode === 1 && preview >= 0 && steps !== 0) this.seekToPosition(preview);
    if (this.ipodMode === 2 && Math.abs(steps) >= 3) {
      if (steps > 0) this.startRoamMode(true).catch(() => {});
      else this.advanceRoam(-1).catch(() => {});
    }
  }
  private formatIpodClock(ms: number): string {
    const sec = Math.max(0, Math.floor((ms || 0) / 1000));
    const m = Math.floor(sec / 60);
    const s = sec % 60;
    return `${m}:${String(s).padStart(2, '0')}`;
  }
  @LocalBuilder private roamIpodScreenCard() {
    Column({ space: 12 }) {
      Row() {
        Button({ type: ButtonType.Normal }) {
          Text(this.ipodMode === 0 ? '转盘 · 音量' : (this.ipodMode === 1 ? '转盘 · 进度' : '转盘 · 切歌'))
            .fontSize(11).fontWeight(FontWeight.Bold).fontColor(ACCENT)
        }.backgroundColor(Color.Transparent).height(28).id('ipod-mode')
          .padding({ top: 5, bottom: 5 }).attributeModifier(musicButtonPress)
          .onClick(() => this.cycleIpodMode())
        Blank()
        Text(this.resolving ? '缓冲中…' : (this.playing ? '正在播放' : '已暂停'))
          .fontSize(11).fontWeight(FontWeight.Medium)
          .fontColor(MUTED)
      }.width('100%')
      Row().width('100%').height(0.8).backgroundColor(this.stageLight() ? '#18000000' : '#1AFFFFFF')
      Row({ space: 14 }) {
        Stack({ alignContent: Alignment.Center }) {
          Image($r('app.media.ic_roam')).width(30).height(30).fillColor('#D8FFFFFF')
          if (this.selected?.coverUrl) {
            Image(this.selected.coverUrl).width('100%').height('100%').objectFit(ImageFit.Cover)
          }
        }
        .width(84).height(84).borderRadius(12).clip(true)
        .linearGradient({ angle: 135, colors: [['#1B2A4A', 0], ['#0F172A', 1]] })

        Column({ space: 4 }) {
          Text(this.selected ? this.selected.name : '随心听无线电台')
            .fontSize(16).fontWeight(FontWeight.Bold).fontColor(TEXT)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.selected ? (this.selected.singer || '未知歌手') : '无限随机发现合拍好歌')
            .fontSize(13).fontColor(MUTED)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.ipodHint()).id('ipod-hint')
            .fontSize(11).fontColor(ACCENT)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.width('100%').alignItems(VerticalAlign.Center)

      IpodTimeline({
        clock: this.playbackClock, locked: this.roamIpodLocked, preview: this.ipodPreview,
        track: this.selected ? songKey(this.selected) : '', light: this.stageLight(),
        onSeek: (ms: number) => { if (!this.roamIpodLocked) this.seekToPosition(ms); }
      })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 13 })
    .borderRadius(20)
    .backgroundColor(this.stageLight() ? '#FCFDFF' : '#0D111A')
    .border({ width: 1.4, color: this.stageLight() ? '#240F172A' : '#22FFFFFF' })
  }
  @LocalBuilder private roamIpodWheel(wheelSize: number, centerSize: number) {
    Stack({ alignContent: Alignment.Center }) {
      Button({ type: ButtonType.Circle }) {
        Image(this.selected && this.liked(this.selected) ? $r('app.media.ic_heart_fill') : $r('app.media.ic_heart'))
          .width(22).height(22)
          .fillColor(this.selected && this.liked(this.selected) ? undefined : TEXT)
      }
        .attributeModifier(musicButtonPress)
        .width(52).height(52).padding(0).backgroundColor(Color.Transparent)
        .position({ x: (wheelSize - 52) / 2, y: 10 })
        .accessibilityText('我喜欢')
        .onClick(() => this.roamIpodGuard(() => { if (this.selected) this.like(this.selected); }))

      Button({ type: ButtonType.Circle }) {
        Image($r('app.media.ic_dislike')).width(22).height(22).fillColor(TEXT)
      }
        .attributeModifier(musicButtonPress)
        .width(52).height(52).padding(0).backgroundColor(Color.Transparent)
        .position({ x: (wheelSize - 52) / 2, y: wheelSize - 62 })
        .accessibilityText('不感兴趣')
        .onClick(() => this.roamIpodGuard(() => {
          if (this.selected) this.dislikeSong(this.selected);
          else this.startRoamMode(true).catch(() => {});
        }))

      Button({ type: ButtonType.Circle }) {
        Image($r('app.media.ic_previous')).width(22).height(22).fillColor(TEXT)
      }
        .attributeModifier(musicButtonPress)
        .width(52).height(52).padding(0).backgroundColor(Color.Transparent)
        .position({ x: 10, y: (wheelSize - 52) / 2 })
        .accessibilityText('上一首')
        .onClick(() => this.roamIpodGuard(() => { this.advanceRoam(-1).catch(() => {}); }))

      Button({ type: ButtonType.Circle }) {
        Image($r('app.media.ic_next')).width(22).height(22).fillColor(TEXT)
      }
        .attributeModifier(musicButtonPress)
        .width(52).height(52).padding(0).backgroundColor(Color.Transparent)
        .position({ x: wheelSize - 62, y: (wheelSize - 52) / 2 })
        .accessibilityText('下一首随机')
        .onClick(() => this.roamIpodGuard(() => { this.startRoamMode(true).catch(() => {}); }))

      Button({ type: ButtonType.Circle }) {
        Image(this.playing ? $r('app.media.ic_pause') : $r('app.media.ic_play'))
          .width(28).height(28).fillColor('#081018')
      }
        .attributeModifier(musicButtonPress)
        .width(centerSize).height(centerSize).padding(0)
        .linearGradient({ angle: 135, colors: [[ACCENT, 0], ['#52B8F5', 1]] })
        .border({ width: 1, color: '#44FFFFFF' })
        .accessibilityText(this.playing ? '暂停' : '播放').id('ipod-center')
        .priorityGesture(LongPressGesture({ repeat: false, duration: 480 }).onAction(() => this.cycleIpodMode()))
        .onClick(() => this.roamIpodGuard(() => {
          if (!this.roamMode || !this.selected) this.startRoamMode(false).catch(() => {});
          else this.toggle();
        }))
    }
    .width(wheelSize).height(wheelSize).borderRadius(wheelSize / 2)
    .linearGradient({
      angle: 145,
      colors: this.stageLight() ? [['#FFFFFF', 0], ['#E9EEF6', 1]] : [['#2E3545', 0], ['#1B202B', 1]]
    })
    .border({ width: 1, color: this.stageLight() ? '#200F172A' : '#24FFFFFF' })
    .opacity(this.roamIpodLocked ? 0.56 : 1).id('ipod-wheel')
    .priorityGesture(PanGesture({ fingers: 1, distance: 5 })
      .onActionStart((e: GestureEvent) => this.beginIpodDrag(e, wheelSize, centerSize))
      .onActionUpdate((e: GestureEvent) => this.turnIpod(e, wheelSize, centerSize))
      .onActionEnd(() => this.commitIpodDrag())
      .onActionCancel(() => this.clearIpodDrag()))
  }
  @LocalBuilder private roamIpodOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      Row() {
        Row() {
          MaterialBall({
            icon: $r('app.media.ic_back'),
            label: '退出极简模式',
            diameter: 38,
            symbol: true,
            action: () => this.roamIpodGuard(() => { this.exitRoamIpodMode(); })
          })
        }.opacity(this.roamIpodLocked ? 0.42 : 1).clip(false)

        Blank()

        RoamIpodLockBall({
          locked: this.roamIpodLocked,
          diameter: 38,
          action: () => {
            this.clearIpodDrag();
            this.roamIpodLocked = !this.roamIpodLocked;
          }
        })
      }
      .width('100%').clip(false)
      .padding({
        left: Math.max(this.wide ? 32 : 20, this.leftInset + 10),
        right: Math.max(this.wide ? 32 : 20, this.rightInset + 10),
        top: this.statusInset + 6
      })
      .position({ x: 0, y: 0 })
      .zIndex(2)

      Column() {
        if (this.viewportWidth >= 700 && this.viewportWidth > this.viewportHeight) {
          Row({ space: 28 }) {
            Column() { this.roamIpodScreenCard() }.layoutWeight(1)
            this.roamIpodWheel(216, 78)
          }
          .width('100%').constraintSize({ maxWidth: 760 })
          .padding({ left: 26, right: 26, top: 22, bottom: 22 })
          .borderRadius(34)
          .linearGradient({
            angle: 160,
            colors: this.stageLight() ? [['#F9FBFE', 0], ['#E4E9F2', 1]] : [['#2C3240', 0], ['#181C26', 1]]
          })
          .border({ width: 1, color: this.stageLight() ? '#200F172A' : '#24FFFFFF' })
          .alignItems(VerticalAlign.Center)
        } else {
          Column({ space: 26 }) {
            this.roamIpodScreenCard()
            this.roamIpodWheel(234, 84)
          }
          .width('100%').constraintSize({ maxWidth: 400 })
          .padding({ left: 22, right: 22, top: 24, bottom: 24 })
          .borderRadius(34)
          .linearGradient({
            angle: 160,
            colors: this.stageLight() ? [['#F9FBFE', 0], ['#E4E9F2', 1]] : [['#2C3240', 0], ['#181C26', 1]]
          })
          .border({ width: 1, color: this.stageLight() ? '#200F172A' : '#24FFFFFF' })
          .alignItems(HorizontalAlign.Center)
        }
      }
      .width('100%').height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .padding({ left: 20, right: 20, top: this.statusInset + 52, bottom: this.bottomInset + 16 })
    }
    .width('100%').height('100%').clip(false)
    .linearGradient({
      angle: 180,
      colors: this.stageLight()
        ? [['#F4F6FA', 0], ['#E4E9F2', 0.65], ['#D5DCE8', 1]]
        : [['#202634', 0], ['#0E1118', 0.68], ['#07090E', 1]]
    })
    .transition(TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.97, y: 0.97 })).animation({ curve: curves.springMotion(0.36, 0.92) }))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .zIndex(78)
  }
  private viewCurrentArtist(): void {
    const song = this.selected;
    if (!song) return;
    const artist = (song.singer || '').split(/[\/、,&;，]+/)[0].trim();
    if (!artist || artist === '未知歌手') { this.notify('当前歌曲无艺人信息'); return; }
    const fromPlayer = this.showPlayer;
    this.showSheet = false;
    this.showPlayer = false;
    this.searchReturnToPlayer = fromPlayer;
    this.tab = '发现';
    this.openedPlaylist = null;
    this.feedSection = '';
    this.searchOpen = true;
    this.discoveryCompact = false;
    this.searchMorph = 0;
    this.searchKind = 'artist';
    this.keyword = artist;
    this.search(false).catch(() => {});
  }
  private viewCurrentAlbum(): void {
    const song = this.selected;
    if (!song) return;
    const album = (song.albumName || song.name || '').trim();
    if (!album) { this.notify('当前歌曲无专辑信息'); return; }
    const fromPlayer = this.showPlayer;
    this.showSheet = false;
    this.showPlayer = false;
    this.searchReturnToPlayer = fromPlayer;
    this.tab = '发现';
    this.openedPlaylist = null;
    this.feedSection = '';
    this.searchOpen = true;
    this.discoveryCompact = false;
    this.searchMorph = 0;
    this.searchKind = song.albumName ? 'album' : 'music';
    this.keyword = album;
    this.search(false).catch(() => {});
  }
  private async openSimilarSongs(): Promise<void> {
    const song = this.selected;
    if (!song || !this.hostReady) return;
    const fromPlayer = this.showPlayer;
    this.showSheet = false;
    this.notify('正在寻找相似歌曲…', 1500);
    try {
      const raw = await this.host.catalogue('similar-songs', JSON.stringify(song));
      const parsed = JSON.parse(raw) as FeedSongsResult;
      const dislikedSet = new Set<string>(this.dislikedKeys);
      const blockedNorms = new Set<string>(this.blockedArtists.map((a: string) => normArtistToken(a)).filter((n: string) => n.length > 0));
      const seen = new Set<string>([songKey(song)]);
      const list: Song[] = [];
      const pushSong = (s: Song): void => {
        const k = songKey(s);
        if (seen.has(k) || isSongHidden(s, dislikedSet, blockedNorms)) return;
        seen.add(k);
        list.push(s);
      };
      for (const s of (parsed.items ?? [])) pushSong(s);
      if (list.length < 8) {
        const artist = (song.singer || '').split(/[\/、,&;，]+/)[0].trim();
        if (artist && artist !== '未知歌手') {
          try {
            const extra = await searchLx('all', artist, 1, 30);
            for (const s of extra.items) {
              if (list.length >= 24) break;
              pushSong(s);
            }
          } catch (_) {}
        }
      }
      if (!list.length) { this.notify('暂未找到更多相似歌曲'); return; }
      this.rememberPlaylistContext();
      this.showPlayer = false;
      this.playlistReturnToPlayer = fromPlayer;
      this.tab = '资料库';
      this.openedPlaylist = {
        id: `similar-${song.source}-${song.id}`,
        name: `相似歌曲 · ${song.name}`,
        kind: 'similar',
        songs: list,
        createdAt: Date.now(),
        updatedAt: Date.now(),
        preserveQueue: true
      };
      this.hydrateOpenedListCovers().catch(() => {});
    } catch (error) {
      this.notify(`相似歌曲加载失败：${(error as Error).message}`);
    }
  }
  private formatRemaining(ms: number): string {
    const sec = Math.max(0, Math.ceil(ms / 1000));
    const h = Math.floor(sec / 3600);
    const m = Math.floor((sec % 3600) / 60);
    const s = sec % 60;
    if (h > 0) return `${h}:${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
    return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
  }
  private clearSleepTimer(): void {
    clearInterval(this.sleepTimerHandle);
    this.sleepTimerHandle = -1;
    this.sleepMode = 'off';
    this.sleepEndAt = 0;
    this.sleepPendingStop = false;
    this.sleepRemainingText = '';
  }
  private setSleepTimer(mode: string, minutes: number): void {
    clearInterval(this.sleepTimerHandle);
    this.sleepTimerHandle = -1;
    this.sleepPendingStop = false;
    if (mode === 'off' || minutes === 0) {
      this.clearSleepTimer();
      this.notify('已关闭定时关闭', 1500);
      return;
    }
    if (mode === 'song' || minutes < 0) {
      this.sleepMode = 'song';
      this.sleepEndAt = 0;
      this.sleepRemainingText = '播完本首';
      this.notify('已设定：播完本首后自动暂停', 1800);
      return;
    }
    const mins = Math.max(1, Math.min(480, Math.round(minutes)));
    this.sleepMode = mode;
    this.sleepEndAt = Date.now() + mins * 60000;
    this.sleepRemainingText = this.formatRemaining(this.sleepEndAt - Date.now());
    this.notify(`已设定定时关闭：${mins} 分钟`, 1800);
    this.sleepTimerHandle = setInterval(() => {
      if (this.disposed || this.sleepMode === 'off' || this.sleepMode === 'song') {
        clearInterval(this.sleepTimerHandle);
        this.sleepTimerHandle = -1;
        return;
      }
      const left = this.sleepEndAt - Date.now();
      if (left <= 0) {
        clearInterval(this.sleepTimerHandle);
        this.sleepTimerHandle = -1;
        if (this.sleepFinishSong && this.playing) {
          this.sleepPendingStop = true;
          this.sleepRemainingText = '播完本首';
          this.notify('定时时间已到，将在本首播完后暂停', 2600);
        } else {
          this.clearSleepTimer();
          this.player.fadeOutAndPause(1500).catch(() => {});
          this.notify('定时关闭已生效，播放已暂停', 2600);
        }
      } else if (this.moreSleepOpen || (this.showSheet && this.sheet === '更多')) {
        const nextText = this.formatRemaining(left);
        if (nextText !== this.sleepRemainingText) this.sleepRemainingText = nextText;
      }
    }, 1000);
  }
  private nextQueueSong(): Song | null {
    if (!this.selected || this.queue.length <= 1) return null;
    if (this.mode === '单曲循环') return null;
    const curKey = songKey(this.selected);
    const upNextIdx = this.resolveUpNextIndex(curKey, false);
    if (upNextIdx >= 0) return this.queue[upNextIdx];
    const idx = this.queue.findIndex((s: Song) => songKey(s) === curKey);
    if (idx < 0) return null;
    if (this.mode === '顺序播放' && idx >= this.queue.length - 1) return null;
    if (this.mode === '随机播放') {
      const pickedIdx = this.peekShuffleNextIndex(curKey);
      if (pickedIdx >= 0 && pickedIdx < this.queue.length) {
        this.autoMixShuffleForKey = curKey;
        this.autoMixShuffleCandidate = this.queue[pickedIdx];
        return this.autoMixShuffleCandidate;
      }
      return null;
    }
    for (let offset = 1; offset < this.queue.length; offset += 1) {
      const cand = this.queue[(idx + offset) % this.queue.length];
      if (songKey(cand) !== curKey) return cand;
    }
    return this.queue[(idx + 1) % this.queue.length];
  }
  private vocalCancelEngaged(): boolean {
    return this.earMonitorState.active
      && Math.abs(this.earMonitorState.vocalVolume - 1.0) > 0.02
      && this.playbackUrl.length > 0
      && this.stageMounted;
  }
  private syncHarmonyVocalCancel(): void {
    this.player.setMusicMonitorGain(this.vocalCancelEngaged() ? 0.0 : 1.0);
  }
  private topBlurStops(zoneHeight: number): Array<FractionStop> {
    const h = Math.max(320, this.viewportHeight);
    const z = Math.max(72, Math.min(h * 0.36, zoneHeight));
    const key = `${Math.round(h)}:${Math.round(z)}`;
    if (key === this.blurStopsCacheKey) return this.blurStopsCache;
    const s1 = Number(Math.min(0.18, (z * 0.42) / h).toFixed(4));
    const s2 = Number(Math.min(0.28, (z * 0.82) / h).toFixed(4));
    const s3 = Number(Math.min(0.38, (z * 1.18) / h).toFixed(4));
    this.blurStopsCacheKey = key;
    this.blurStopsCache = [[1.0, 0.0], [0.82, s1], [0.26, s2], [0.0, s3]];
    return this.blurStopsCache;
  }
  private topBlurZoneHeight(): number {
    const isHomeRoot = this.tab === '发现' && !this.searchOpen && (!this.feedSection || this.feedClosing) && !this.openedPlaylist && this.homeFeed !== null && this.hasVisibleHomeChips();
    if (isHomeRoot) return this.statusInset + 124;
    const isLibraryPinned = this.tab === '资料库' && !this.openedPlaylist && !this.downloadsOpen && (!this.feedSection || this.feedClosing);
    const isAccountsPinned = this.tab === '设置' && !this.sourcesOpen && (this.settingsPanel === 'accounts' || this.settingsPanel === 'huawei');
    if (isLibraryPinned || isAccountsPinned) return this.headerHeight() + 56;
    return this.headerHeight() + 18;
  }
  private ensureAutoMixPreload(forceRetry: boolean = false): void {
    if (!this.autoMixEnabled || !this.selected || this.resolving || this.disposed) return;
    if (this.sleepMode === 'song' || this.sleepPendingStop || this.player.isAutoMixActive()) return;
    const plan = this.autoMixPlan;
    const next = this.autoMixNextSong;
    if (!plan || !plan.enabled || !next) return;
    const curKey = songKey(this.selected);
    const nextKey = songKey(next);
    const pairKey = `${curKey}->${nextKey}`;
    const now = Date.now();
    if (this.player.isPreloadedFor(next)) {
      this.autoMixPreloadingKey = pairKey;
      this.autoMixPreloadInFlight = false;
      this.autoMixPreloadRetryAt = 0;
      return;
    }
    if (!forceRetry && this.autoMixPreloadInFlight && this.autoMixPreloadingKey === pairKey && (now - this.autoMixPreloadStartedAt) < 12000) {
      return;
    }
    if (!forceRetry && this.autoMixPreloadingKey === pairKey && now < this.autoMixPreloadRetryAt) {
      return;
    }
    if (this.autoMixPreloadingKey !== pairKey) {
      this.autoMixPreloadAttempts = 0;
    }
    if (this.autoMixPreloadAttempts >= 3 && !forceRetry) return;
    const attempt = this.autoMixPreloadAttempts;
    this.autoMixPreloadAttempts++;
    const token = ++this.autoMixPreloadToken;
    this.autoMixPreloadingKey = pairKey;
    this.autoMixPreloadInFlight = true;
    this.autoMixPreloadStartedAt = now;
    this.autoMixPreloadRetryAt = now + 12000;
    const onPreloadDone = (ok: boolean, usedUrl: string): void => {
      if (token !== this.autoMixPreloadToken || this.disposed) return;
      this.autoMixPreloadInFlight = false;
      if (ok) {
        this.autoMixPreloadRetryAt = 0;
        if (this.playing && !this.player.isAutoMixActive() && this.selected && songKey(this.selected) === curKey) {
          this.tickAutoMix(this.positionMs, this.duration);
        }
        return;
      }
      if (usedUrl) {
        const prevBad = this.autoMixFailedUrls.get(nextKey) ?? [];
        if (!prevBad.includes(usedUrl)) {
          prevBad.push(usedUrl);
          this.autoMixFailedUrls.set(nextKey, prevBad.slice(-4));
        }
      }
      this.autoMixPreloadRetryAt = Date.now() + 2500;
      if (this.autoMixPreloadAttempts < 3) {
        setTimeout(() => {
          if (token === this.autoMixPreloadToken && this.autoMixEnabled && !this.disposed) {
            this.ensureAutoMixPreload(true);
          }
        }, 1200);
      }
    };
    const rawLocal = (next.source === 'local' ? this.localMusic.pathFor(next) : '') || this.downloads.offline(next);
    const localPath = rawLocal.startsWith('file://') ? decodeURIComponent(rawLocal.slice(7)) : rawLocal;
    if (localPath) {
      this.player.preloadNext(next, localPath, true, plan.nextEntryMs)
        .then((ok: boolean) => onPreloadDone(ok, ''))
        .catch(() => onPreloadDone(false, ''));
      return;
    }
    if (!this.sourceReady) {
      this.autoMixPreloadInFlight = false;
      this.autoMixPreloadRetryAt = Date.now() + 3000;
      return;
    }
    const excludeUrls = (this.autoMixFailedUrls.get(nextKey) ?? []).slice();
    const forceFresh = attempt > 0;
    const preferCross = attempt >= 1;
    const resolveNext = (next.source === 'qishui' || next.source === 'mg')
      ? this.resolveSongInfo(next).then((matchedInfo: LxSongInfo) => {
        const matchedSong: Song = {
          source: matchedInfo.source || next.source,
          id: matchedInfo.songmid || next.id,
          name: matchedInfo.name || next.name,
          singer: matchedInfo.singer || next.singer,
          albumName: matchedInfo.albumName || next.albumName,
          albumId: matchedInfo.albumId || next.albumId,
          durationMs: next.durationMs,
          qualitys: next.qualitys,
          coverUrl: next.coverUrl,
          hash: matchedInfo.hash || next.hash,
          strMediaMid: matchedInfo.strMediaMid || next.strMediaMid,
          songId: matchedInfo.songId || next.songId
        };
        return this.raceAllSourcesForSong(matchedSong, [], true, forceFresh, preferCross, excludeUrls);
      })
      : this.raceAllSourcesForSong(next, [], true, forceFresh, preferCross, excludeUrls);
    resolveNext.then((hit: RaceUrlResult) => {
      if (token !== this.autoMixPreloadToken || this.disposed) return;
      if (hit.url && this.autoMixNextSong && songKey(this.autoMixNextSong) === nextKey) {
        this.autoMixPreloadedSourceId = hit.sourceId ?? '';
        this.autoMixPreloadedSourceName = hit.sourceName ?? '';
        this.autoMixPreloadedQuality = hit.type ?? '';
        this.player.preloadNext(next, hit.url, false, plan.nextEntryMs)
          .then((ok: boolean) => onPreloadDone(ok, hit.url ?? ''))
          .catch(() => onPreloadDone(false, hit.url ?? ''));
      } else {
        onPreloadDone(false, hit.url ?? '');
      }
    }).catch(() => onPreloadDone(false, ''));
  }
  private prefetchNextLyricsForAutoMix(next: Song): void {
    const key = songKey(next);
    if (this.autoMixNextLyricsCache.has(key) || this.autoMixNextLyricsPending.has(key)) return;
    if (next.source === 'local') {
      const localLines = parseLrc(this.localMusic.lyricFor(next));
      this.autoMixNextLyricsCache.set(key, localLines);
      return;
    }
    if (!this.hostReady || !next.name) return;
    this.autoMixNextLyricsPending.add(key);
    this.host.catalogue('song-assets', JSON.stringify(next)).then((json: string) => {
      this.autoMixNextLyricsPending.delete(key);
      let parsed: LyricLine[] = [];
      try {
        const full = JSON.parse(json) as SongAssets;
        parsed = parseLrc(full.lyric || '');
      } catch (_) {}
      this.autoMixNextLyricsCache.set(key, parsed);
      if (this.autoMixNextLyricsCache.size > 24) {
        const firstKey = this.autoMixNextLyricsCache.keys().next().value as string | undefined;
        if (firstKey) this.autoMixNextLyricsCache.delete(firstKey);
      }
      if (!this.disposed && this.autoMixEnabled && !this.player.isAutoMixActive()
        && this.autoMixNextSong && songKey(this.autoMixNextSong) === key) {
        this.refreshAutoMixPlan();
      }
    }).catch(() => {
      this.autoMixNextLyricsPending.delete(key);
    });
  }
  private refreshAutoMixPlan(): void {
    if (!this.autoMixEnabled || !this.selected) {
      this.autoMixPlan = null;
      this.autoMixPreview = '';
      this.autoMixNextSong = null;
      this.autoMixPlanDurationMs = 0;
      return;
    }
    const prevNextKey = this.autoMixNextSong ? songKey(this.autoMixNextSong) : '';
    const next = this.nextQueueSong();
    this.autoMixNextSong = next;
    if (!next) {
      this.autoMixPlan = null;
      this.autoMixPreview = this.mode === '单曲循环' ? '单曲循环模式下不混音' : '队列末尾无下一首';
      this.autoMixPlanDurationMs = 0;
      return;
    }
    const nextKey = songKey(next);
    const curKey = songKey(this.selected);
    const pairKey = `${curKey}->${nextKey}`;
    if (this.autoMixTriggeredFor && this.autoMixTriggeredFor !== pairKey) this.autoMixTriggeredFor = '';
    if (prevNextKey && prevNextKey !== nextKey && !this.player.isAutoMixActive()) {
      this.autoMixPreloadToken++;
      this.autoMixPreloadInFlight = false;
      this.autoMixPreloadingKey = '';
      this.autoMixPreloadRetryAt = 0;
      this.autoMixPreloadAttempts = 0;
    }
    const realDur = this.player.durationMs();
    const dur = realDur > 15000 ? realDur : (this.duration > 15000 ? this.duration : (this.selected.durationMs || 0));
    this.autoMixPlanDurationMs = dur;
    const cachedNextLyrics = this.autoMixNextLyricsCache.get(nextKey) ?? [];
    if (!this.autoMixNextLyricsCache.has(nextKey)) {
      this.prefetchNextLyricsForAutoMix(next);
    }
    const plan = planAutoMix(this.selected, dur, this.lyrics, next, cachedNextLyrics);
    this.autoMixPlan = plan;
    this.autoMixPreview = plan.enabled ? `${plan.summary} → ${next.name}` : plan.summary;
    // 主动式提前预载：规划就绪后立即后台预热副轨，不再等到最后 40 秒
    if (plan.enabled && this.playing && !this.resolving && !this.player.isAutoMixActive()) {
      this.ensureAutoMixPreload(false);
    }
  }
  private tickAutoMix(positionMs: number, durationMs: number): void {
    if (!this.autoMixEnabled || !this.playing || !this.selected || this.resolving) return;
    if (this.sleepMode === 'song' || this.sleepPendingStop) return;
    if (this.player.isAutoMixActive()) return;
    const realDur = this.player.durationMs();
    const effDur = realDur > 15000 ? realDur : (durationMs > 15000 ? durationMs : (this.selected.durationMs || 0));
    if (!this.autoMixPlan || !this.autoMixNextSong || (effDur > 24000 && Math.abs(effDur - this.autoMixPlanDurationMs) > 2500)) {
      if (effDur > 24000) this.refreshAutoMixPlan();
      if (!this.autoMixPlan || !this.autoMixNextSong) return;
    }
    const plan = this.autoMixPlan;
    const next = this.autoMixNextSong;
    if (!plan.enabled || effDur < 24000) return;
    const curKey = songKey(this.selected);
    const nextKey = songKey(next);
    const pairKey = `${curKey}->${nextKey}`;
    // 播放满 2 秒起就主动保持副轨处于已预加载状态（换歌单/拖进度/网络抖动均自动补齐）
    if (positionMs >= 2000) {
      this.ensureAutoMixPreload(false);
    }
    // 到达混音触发点（或副轨稍晚就绪且剩余时长 >= 1.8s），按真实剩余时长启动双轨无缝过渡！
    const remainingMs = Math.max(0, effDur - positionMs);
    if (positionMs >= plan.mixStartMs && remainingMs >= 1600 && this.autoMixTriggeredFor !== pairKey && this.player.isPreloadedFor(next)) {
      this.autoMixTriggeredFor = pairKey;
      const effCrossfade = Math.max(1600, Math.min(plan.crossfadeMs, remainingMs - 250));
      this.player.startAutoMix(effCrossfade, plan.strategy).then((started: boolean) => {
        if (!started) this.autoMixPreloadRetryAt = Date.now() + 10000;
      }).catch(() => {
        this.autoMixPreloadRetryAt = Date.now() + 10000;
      });
    }
  }
  private effectiveStyleName(): string {
    return this.styleName === SMART_STAGE_MODE_ID ? this.resolvedStyleName : this.styleName;
  }
  private resolvedStyleLabel(): string {
    const found = MINE_RADIO_MODES.find((m: MineRadioMode) => m.id === this.resolvedStyleName);
    return found ? found.label : '';
  }
  private updateSmartStage(forceCommit: boolean = false): void {
    if (this.styleName !== SMART_STAGE_MODE_ID) {
      this.resolvedStyleName = this.styleName;
      if (this.styleName !== 'off') {
        if (this.styleName.startsWith('folia-')) this.lastFoliaStyle = this.styleName;
        else this.lastMineStyle = this.styleName;
      }
      this.syncTimelineStageDark();
      return;
    }
    const decision = selectSmartStageMode(
      this.selected ?? undefined,
      this.lyrics,
      this.coverColors.first,
      this.coverColors.last,
      this.smartStageCache,
      forceCommit
    );
    const prevEffective = this.resolvedStyleName;
    this.resolvedStyleName = decision.modeId;
    if (decision.modeId !== 'off') {
      if (decision.modeId.startsWith('folia-')) this.lastFoliaStyle = decision.modeId;
      else this.lastMineStyle = decision.modeId;
    }
    if (decision.ready && !decision.cached && this.selected) {
      if (this.smartStageCache.catalogSignature !== decision.catalogSignature) {
        this.smartStageCache = { catalogSignature: decision.catalogSignature, choices: {} };
      }
      if (this.smartStageCache.choices[decision.songKey] !== decision.modeId) {
        this.smartStageCache.choices[decision.songKey] = decision.modeId;
        const keys = Object.keys(this.smartStageCache.choices);
        if (keys.length > 500) {
          const nextChoices: Record<string, string> = {};
          const start = keys.length - 500;
          for (let i = start; i < keys.length; i++) {
            nextChoices[keys[i]] = this.smartStageCache.choices[keys[i]];
          }
          this.smartStageCache.choices = nextChoices;
        }
        if (this.storeReady && !this.restoringSettings) this.scheduleSave(360);
      }
    }
    if (prevEffective !== decision.modeId) {
      this.dynamicStageFailed = false;
      this.syncDynamicStageReady();
      if (this.showPlayer) this.mountPlaybackStage();
      this.syncHarmonyPcWallpaperState();
    }
    this.syncTimelineStageDark();
  }
  private canCustomizeOpenedPlaylistCover(): boolean {
    const opened = this.openedPlaylist;
    if (!opened || opened.kind !== 'lx') return false;
    return this.playlists.some((item: MusicPlaylist) => item.id === opened.id);
  }
  private applyPlaylistCover(playlist: MusicPlaylist, cover: string): void {
    const updated = playlistCoverUpdated(playlist, cover);
    this.playlists = this.playlists.map((item: MusicPlaylist) => item.id === updated.id ? updated : item);
    if (this.openedPlaylist?.id === updated.id) this.openedPlaylist = updated;
    this.closeCoverPicker();
    this.save();
    this.triggerAutoSync();
    this.notify(cover ? '已更新歌单封面' : '已恢复默认歌单封面', 1800);
  }
  private async pickLocalPlaylistCover(playlist: MusicPlaylist): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (!ctx) return;
    let file: fileIo.File | null = null;
    try {
      const docPicker = new picker.DocumentViewPicker(ctx);
      const opts = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 1;
      opts.fileSuffixFilters = ['.jpg', '.jpeg', '.png', '.webp'];
      const uris = await docPicker.select(opts);
      if (!uris || !uris.length) return;
      const uri = uris[0];
      file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      const stat = fileIo.statSync(file.fd);
      if (stat.size <= 0 || stat.size > 12 * 1024 * 1024) {
        this.notify('图片不能超过 12MB');
        return;
      }
      const bytes = new ArrayBuffer(stat.size);
      fileIo.readSync(file.fd, bytes);
      const lower = uri.toLowerCase();
      const ext = lower.endsWith('.png') ? 'png' : (lower.endsWith('.webp') ? 'webp' : 'jpg');
      const safeId = playlist.id.replace(/[^a-zA-Z0-9_-]/g, '_');
      const target = `${ctx.filesDir}/playlist_cover_${safeId}_${Date.now()}.${ext}`;
      const out = fileIo.openSync(target, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY);
      try { fileIo.writeSync(out.fd, bytes); } finally { fileIo.closeSync(out.fd); }
      this.applyPlaylistCover(playlist, `file://${target}`);
    } catch (_) {
      this.notify('选择封面图片失败');
    } finally {
      if (file) { try { fileIo.closeSync(file.fd); } catch (_) {} }
    }
  }
  private handleKeyShortcut(event: KeyEvent): void {
    if (event.type !== KeyType.Down) return;
    // 全局 Esc 退栈（壁纸模式 -> 沉浸模式 -> 弹窗/抽屉 -> 评论 -> 播放页 -> 二级页），不经 1500ms 滑动节流
    if (event.keyCode === 2070 && this.settingsPanel !== 'shortcuts') {
      if (this.wallpaperMode) {
        this.toggleHarmonyPcWallpaper(false);
        return;
      }
      this.dismissTopView();
      return;
    }
    if (!this.shortcutsEnabled) return;
    if (this.searchOpen || this.listSearchOpen || this.settingsPanel === 'shortcuts' || this.colorPickerOpen || this.editPlaylistOpen) return;
    const combo = formatKeyEventCombo(event);
    if (!combo) return;
    // 在可能存在文本输入的设置页，屏蔽无修饰键的单键（如 Space）以防打断输入
    const hasModifier = combo.includes('+');
    if (!hasModifier && (this.settingsPanel === 'sync' || this.settingsPanel === 'lyrics')) return;
    let matchedAction = '';
    const keys = Object.keys(this.shortcuts);
    for (const id of keys) {
      if (this.shortcuts[id] === combo) {
        matchedAction = id;
        break;
      }
    }
    if (!matchedAction) return;
    if (this.showSheet && !(matchedAction === 'toggleEarMonitor' && this.sheet === '耳返监听')) return;
    if (matchedAction === 'playPause') { this.toggle(); }
    else if (matchedAction === 'prevTrack') { this.advance(-1); }
    else if (matchedAction === 'nextTrack') { this.advance(1); }
    else if (matchedAction === 'volUp') { this.applyVolume(this.volume + 0.05, true); }
    else if (matchedAction === 'volDown') { this.applyVolume(this.volume - 0.05, true); }
    else if (matchedAction === 'mute') { this.toggleMute(); }
    else if (matchedAction === 'toggleLike') { if (this.selected) this.like(this.selected); }
    else if (matchedAction === 'openDetail') { if (this.selected) this.showPlayer = !this.showPlayer; }
    else if (matchedAction === 'toggleImmersive') {
      if (this.showPlayer) {
        this.stageControlsVisible = !this.stageControlsVisible;
      } else if (this.selected) {
        this.showPlayer = true;
        this.stageControlsVisible = false;
      }
    }
    else if (matchedAction === 'openSearch') { this.showPlayer = false; this.tab = '发现'; this.openSearch(); }
    else if (matchedAction === 'toggleDesktopLyrics') {
      if (isHarmonyPc()) {
        this.applyHarmonyPcDesktopLyrics(!this.desktopLyrics);
      }
    } else if (matchedAction === 'lockDesktopLyrics') {
      if (isHarmonyPc()) {
        this.applyHarmonyPcDesktopLyricsLocked(!this.desktopLyricsLocked);
        this.notify(this.desktopLyricsLocked ? '已锁定桌面歌词（鼠标穿透）' : '已解锁桌面歌词', 1600);
      }
    } else if (matchedAction === 'toggleWallpaper') {
      if (isHarmonyPc()) {
        this.toggleHarmonyPcWallpaper(!this.wallpaperMode);
      }
    } else if (matchedAction === 'toggleEarMonitor') {
      if (this.showSheet && this.sheet === '耳返监听') this.showSheet = false;
      else this.openSheet('耳返监听');
    } else if (matchedAction === 'cycleMode') {
      this.cycle('mode');
      this.notify(`播放顺序：${this.mode}`, 1400);
    }
  }
  private saveEditedPlaylist(nextName: string, remainingSongs: Song[]): void {
    const opened = this.openedPlaylist;
    if (!opened) { this.editPlaylistOpen = false; return; }
    let updated: MusicPlaylist = opened;
    if (!opened.isFavorite && nextName.trim() && nextName.trim() !== opened.name) {
      updated = playlistRenamed(updated, nextName.trim());
    }
    const keepKeys = new Set<string>(remainingSongs.map((item: Song) => songKey(item)));
    const removeKeys = new Set<string>();
    for (const item of (updated.songs ?? [])) {
      const k = songKey(item);
      if (!keepKeys.has(k)) removeKeys.add(k);
    }
    updated = playlistWithoutSongs(updated, removeKeys);
    updated = playlistReordered(updated, remainingSongs.map((item: Song) => songKey(item)));
    this.playlists = this.playlists.map((item: MusicPlaylist) => item.id === updated.id ? updated : item);
    this.openedPlaylist = updated;
    this.editPlaylistOpen = false;
    this.save();
    this.triggerAutoSync();
    this.notify('歌单修改已保存', 1600);
  }
  private cycle(field: string): void {
    if (field === 'style') { const index = MINE_RADIO_MODES.findIndex((mode: MineRadioMode) => mode.id === this.styleName); this.styleName = MINE_RADIO_MODES[(index + 1) % MINE_RADIO_MODES.length].id; }
    if (field === 'mode') {
      const values = ['列表循环', '单曲循环', '随机播放', '顺序播放'];
      this.mode = values[(values.indexOf(this.mode) + 1) % values.length];
      if (this.mode === '随机播放') this.resetShuffleState(this.selected ? songKey(this.selected) : undefined);
    }
    if (field === 'quality') {
      const b = this.activeQualityBucket();
      const opts = qualityOptionsForBucket(b, this.entitlementTierForBucket(b));
      const values = opts.map((o: QualityOptionItem) => o.value);
      const cur = this.effectiveQualityForSong();
      const idx = values.indexOf(cur);
      this.applyQuality(values[(idx + 1) % values.length], true, b);
      return;
    }
    this.save();
  }
  private openSubSheetFromSheet(fromSheet: string, openFn: () => void): void {
    this.returnSheetAfterSub = fromSheet;
    this.showSheet = false;
    setTimeout(() => {
      if (!this.disposed) openFn();
    }, 180);
  }
  private maybeReturnToParentSheet(): void {
    const ret = this.returnSheetAfterSub;
    this.returnSheetAfterSub = '';
    if (!ret) return;
    setTimeout(() => {
      if (!this.disposed && !this.moreAudioFxOpen && !this.moreSleepOpen && !this.queueOrderOpen && !this.platformSwitchOpen && !this.addToPlaylistOpen) {
        this.openSheet(ret);
      }
    }, 180);
  }
  private openSheet(sheet: string): void {
    this.draft = sheet === '重命名歌单' && this.openedPlaylist ? this.openedPlaylist.name : '';
    if (sheet === '新建歌单') {
      const logged = this.loggedInAccountPlatforms();
      if (this.tab === '资料库' && logged.indexOf(this.libraryPlatformTab) >= 0) {
        this.createPlaylistTargetPlatform = this.libraryPlatformTab;
      } else if (logged.indexOf(this.createPlaylistTargetPlatform) < 0) {
        this.createPlaylistTargetPlatform = 'lm';
      }
    }
    this.sheet = sheet;
    this.error = '';
    this.showSheet = true;
    if (sheet === '播放队列' && this.selected) {
      const activeKey = songKey(this.selected);
      setTimeout(() => {
        const idx = this.queue.findIndex((item: Song) => songKey(item) === activeKey);
        if (idx >= 0) {
          try { this.queueScroller.scrollToIndex(idx, true, ScrollAlign.CENTER); } catch (_) {}
        }
      }, 140);
    }
  }
  private async submitSheet(): Promise<void> {
    if (this.busy || !this.draft.trim()) return;
    this.busy = true; this.error = '';
    let createdName = '';
    let renamedName = '';
    let playlistChanged = false;
    try {
      if (this.sheet === '新建歌单') {
        const cleanName = this.draft.trim();
        const target = this.createPlaylistTargetPlatform;
        const logged = this.loggedInAccountPlatforms();
        if (target === 'hw' && logged.indexOf('hw') >= 0) {
          const res = await huaweiMusic.createOwnedPlaylist(cleanName);
          if (!res.playlist) throw new Error(res.note || '创建华为云端歌单失败');
          const created: MusicPlaylist = {
            id: res.playlist.portableId,
            name: res.playlist.name,
            kind: 'lx',
            songs: [],
            songIds: [],
            customCover: '',
            createdAt: Date.now(),
            updatedAt: Date.now(),
            isFavorite: false,
          };
          this.playlists = this.playlists.concat(created);
          createdName = created.name + (res.cloudSynced ? '（已同步云端）' : (res.note ? `（${res.note}）` : ''));
          playlistChanged = true;
        } else if (target !== 'lm' && logged.indexOf(target) >= 0) {
          const res = await platformAccounts.createPlatformPlaylistBidirectional(target, cleanName);
          if (!res.playlist) throw new Error(res.note || '创建云端歌单失败');
          const created: MusicPlaylist = {
            id: res.playlist.portableId,
            name: res.playlist.name,
            kind: 'lx',
            songs: [],
            songIds: [],
            customCover: '',
            createdAt: Date.now(),
            updatedAt: Date.now(),
            isFavorite: false,
          };
          this.playlists = this.playlists.concat(created);
          createdName = created.name + (res.cloudSynced ? '（已同步云端）' : (res.note ? `（${res.note}）` : ''));
          playlistChanged = true;
        } else {
          const created = createPlaylist(cleanName);
          this.playlists = this.playlists.concat(created);
          createdName = created.name;
          playlistChanged = true;
        }
      }
      else if (this.sheet === '重命名歌单' && this.openedPlaylist && this.canDeleteOpenedPlaylist()) {
        const updated = playlistRenamed(this.openedPlaylist, this.draft.trim());
        this.playlists = this.playlists.map((item: MusicPlaylist) => item.id === updated.id ? updated : item);
        this.openedPlaylist = updated;
        renamedName = updated.name;
        playlistChanged = true;
      }
      else if (this.sheet === '导入歌单') {
        const favoriteIds = new Set<string>(this.playlists.filter((list: MusicPlaylist) => Boolean(list.isFavorite)).map((list: MusicPlaylist) => list.id));
        const lists = parsePlaylists(await this.host.importPlaylist(this.draft.trim(), this.platform === 'all' ? 'wy' : this.platform), true)
          .map((item: MusicPlaylist, index: number): MusicPlaylist => {
            if (!favoriteIds.has(item.id)) return item;
            return {
              id: `lx-${Date.now()}-${index}-${Math.random().toString(36).slice(2, 7)}`,
              name: item.name,
              kind: item.kind ?? 'lx',
              songs: item.songs,
              songIds: item.songIds,
              pcTracks: item.pcTracks,
              customCover: item.customCover ?? '',
              createdAt: item.createdAt,
              updatedAt: item.updatedAt,
              isFavorite: false,
              warning: item.warning,
            };
          });
        this.playlists = this.playlists.filter((list: MusicPlaylist) => !lists.some((incoming: MusicPlaylist) => incoming.id === list.id)).concat(lists);
        this.message = `已导入 ${lists.length} 个歌单，共 ${lists.reduce((sum: number, list: MusicPlaylist) => sum + (list.songs?.length ?? 0), 0)} 首`;
        const warnings = lists.map((list: MusicPlaylist) => list.warning ?? '').filter((value: string) => value.length > 0).join('\n');
        this.notify(this.message + (warnings ? '\n' + warnings : ''), warnings ? 8000 : 3000);
        playlistChanged = true;
      } else if (this.sheet === '平台 Cookie 登录') {
        await this.loginPlatformAccountCookieAction(this.accountTargetPlatform, this.draft.trim());
        this.showSheet = false;
        return;
      } else if (this.sheet === '添加音源') {
        const source = this.sourceFromScript(this.draft);
        await this.host.loadSource(source.script, this.sourceInfo);
        this.sources = this.sources.concat(source); this.activeId = source.id ?? ''; this.sourceReady = true;
      }
      await this.persist(); this.showSheet = false;
      if (playlistChanged) this.triggerAutoSync();
      if (createdName) this.notify(`已创建歌单「${createdName}」`);
      if (renamedName) this.notify(`已重命名为「${renamedName}」`);
    } catch (error) { this.error = (error as Error).message; }
    finally { this.busy = false; this.consumeSharedPlaylist(); }
  }
  private consumeSharedPlaylist(): void {
    if (!this.hostReady || !this.storeReady || this.busy || !this.sharedPlaylist) return;
    const text = this.sharedPlaylist;
    this.sharedPlaylist = '';
    this.openSheet('导入歌单');
    this.draft = text;
    this.submitSheet();
  }
  private async importFile(source: boolean): Promise<void> {
    if (source) { await this.importSourceFiles(); return; }
    let file: fileIo.File | null = null;
    try {
      const uris = await new picker.DocumentViewPicker(getContext(this) as common.UIAbilityContext).select({ maxSelectNumber: 1 });
      if (!uris.length) return;
      file = fileIo.openSync(uris[0], fileIo.OpenMode.READ_ONLY);
      const size = fileIo.statSync(file.fd).size;
      if (size > (source ? 8 : 32) * 1024 * 1024) throw new Error(`文件超过 ${source ? 8 : 32} MB`);
      const bytes = new ArrayBuffer(size); fileIo.readSync(file.fd, bytes);
      const text = source ? buffer.from(bytes).toString() : await decodePlaylistFile(bytes, (getContext(this) as common.UIAbilityContext).cacheDir);
      this.openSheet(source ? '添加音源' : '导入歌单'); this.draft = text;
      await this.submitSheet();
    } catch (error) { this.error = `导入失败：${(error as Error).message}`; }
    finally { if (file) fileIo.closeSync(file.fd); }
  }
  private async importSourceFiles(): Promise<void> {
    if (this.busy) return;
    this.busy = true; this.error = '';
    try {
      const uris = await new picker.DocumentViewPicker(getContext(this) as common.UIAbilityContext).select({ maxSelectNumber: 500 });
      if (!uris.length) return;
      const batch = new SourceImportBatch(this.sources);
      for (const uri of uris) {
        let file: fileIo.File | null = null;
        let name = uri.split('/').pop() || '音源文件';
        try {
          name = decodeURIComponent(name);
          file = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY);
          const size = (await fileIo.stat(file.fd)).size;
          if (size > 8 * 1024 * 1024) throw new Error('音源文件超过 8 MB');
          const bytes = new ArrayBuffer(size);
          const read = await fileIo.read(file.fd, bytes);
          if (read !== size) throw new Error('文件未能完整读取');
          batch.add(name, buffer.from(bytes).toString());
        } catch (error) { batch.fail(name, (error as Error).message || '无法读取文件'); }
        finally { if (file) await fileIo.close(file.fd).catch(() => {}); }
      }
      if (batch.imported.length) {
        this.sources = this.sources.concat(batch.imported);
        if (!this.sources.some((item: SyncSourcePayload) => item.id === this.activeId)) {
          this.activeId = batch.imported[0].id ?? ''; this.sourceReady = false;
        }
        await this.persist();
        this.restoreSource();
      }
      this.showSheet = false; this.message = batch.summary();
      this.getUIContext().showAlertDialog({ title: '音源导入结果', message: batch.report(), systemMaterial: musicMenuMaterial(),
        confirm: { value: '完成', action: () => {} } });
    } catch (error) { this.error = `导入失败：${(error as Error).message}`; }
    finally { this.busy = false; this.consumeSharedPlaylist(); }
  }
  private removeSource(source: SyncSourcePayload): void {
    this.getUIContext().showAlertDialog({ title: '移除音源', message: `移除「${source.name}」？`, systemMaterial: musicMenuMaterial(), primaryButton: { value: '取消', action: () => {} }, secondaryButton: { value: '移除', action: () => {
      this.sources = this.sources.filter((item: SyncSourcePayload) => item.id !== source.id);
      if (source.id === this.activeId) { this.activeId = ''; this.sourceReady = false; }
      this.save();
    } } });
  }
  private async loadTrustedCircle(): Promise<void> {
    const raw = await loadTrustedDevices();
    const loaded = parseTrustedDevices(raw);
    this.trustedMap.clear();
    for (const item of loaded) this.trustedMap.set(item.id, item);
    this.trustedDevices = Array.from(this.trustedMap.values()).sort((a: TrustedDevice, b: TrustedDevice) => b.trustedAt - a.trustedAt);
    this.trustCircleTransitive = await loadTrustCircleTransitive();
    this.pendingVouches = parsePendingVouches(await loadPendingVouches());
  }
  private setTrustCircleTransitive(value: boolean): void {
    this.trustCircleTransitive = value;
    saveTrustCircleTransitive(value).catch(() => {});
    this.notify(value ? '已开启信任圈成员互通' : '已关闭信任圈成员互通（仅拉入当前配对设备）', 2000);
  }
  private persistPendingVouches(): void {
    savePendingVouches(JSON.stringify(this.pendingVouches.slice(-64))).catch(() => {});
  }
  private queuePendingVouch(targetId: string, introduced: IntroducedPeer): void {
    const tid = targetId.trim();
    if (!tid || !introduced.id || tid === this.deviceId || introduced.id === this.deviceId || tid === introduced.id) return;
    if (!this.trustedMap.has(tid) || introduced.token.length < 16) return;
    const now = Date.now();
    this.pendingVouches = this.pendingVouches.filter((v: PendingVouch) =>
      (now - v.createdAt <= PENDING_VOUCH_TTL_MS) && !(v.targetId === tid && v.introduced.id === introduced.id)
    );
    const entry: PendingVouch = { targetId: tid, introduced, createdAt: now };
    this.pendingVouches.push(entry);
    if (this.pendingVouches.length > 64) this.pendingVouches = this.pendingVouches.slice(-64);
    this.persistPendingVouches();
    this.vouchBackoff.delete(`${tid}|${introduced.id}`);
    this.flushPendingVouches();
  }
  private flushPendingVouches(): void {
    if (!this.pendingVouches.length || this.disposed) return;
    const now = Date.now();
    const before = this.pendingVouches.length;
    this.pendingVouches = this.pendingVouches.filter((v: PendingVouch) =>
      (now - v.createdAt <= PENDING_VOUCH_TTL_MS) && this.trustedMap.has(v.targetId)
    );
    if (this.pendingVouches.length !== before) this.persistPendingVouches();
    if (!this.pendingVouches.length) return;
    const onlineById = new Map<string, LanDevice>();
    for (const d of this.devices) onlineById.set(d.id, d);
    const snapshot = this.pendingVouches.slice();
    for (const item of snapshot) {
      const key = `${item.targetId}|${item.introduced.id}`;
      if (this.vouchInFlight.has(key)) continue;
      const until = this.vouchBackoff.get(key) ?? 0;
      if (Date.now() < until) continue;
      const targetOnline = onlineById.get(item.targetId);
      const trustedTarget = this.trustedMap.get(item.targetId);
      if (!targetOnline || !trustedTarget) continue;
      this.vouchInFlight.add(key);
      this.deliverPendingVouch(item, targetOnline, trustedTarget, key).catch(() => {});
    }
  }
  private async deliverPendingVouch(item: PendingVouch, targetOnline: LanDevice, trustedTarget: TrustedDevice, key: string): Promise<void> {
    try {
      const payload: VouchRequestPayload = {
        protocol: 'lxlia-lansync/1',
        version: 1,
        type: 'vouch',
        device: { id: this.deviceId, name: this.deviceName, platform: 'harmony' },
        trustToken: trustedTarget.token,
        introduced: item.introduced,
      };
      let res: LanPushResponse;
      if (targetOnline.receiveMode === 'pull') {
        const p = this.syncServer.offerVouch(targetOnline.id, JSON.stringify(payload));
        this.discovery?.announceTo(targetOnline.address);
        res = await p;
      } else {
        res = await vouchDirect(targetOnline.address, targetOnline.port, payload);
      }
      if (res.accepted || res.code === 'TRANSITIVE_DISABLED' || res.code === 'UNTRUSTED') {
        this.pendingVouches = this.pendingVouches.filter((v: PendingVouch) =>
          !(v.targetId === item.targetId && v.introduced.id === item.introduced.id)
        );
        this.persistPendingVouches();
        this.vouchBackoff.delete(key);
      } else {
        this.vouchBackoff.set(key, Date.now() + 5000);
      }
    } catch (_) {
      this.vouchBackoff.set(key, Date.now() + 5000);
    } finally {
      this.vouchInFlight.delete(key);
    }
  }
  private handleIncomingVouch(introduced: IntroducedPeer): VouchHandlerReply {
    if (!this.trustCircleTransitive) {
      return { accepted: false, code: 'TRANSITIVE_DISABLED', message: '对方未开启信任圈成员互通' };
    }
    if (!introduced.id || introduced.id === this.deviceId || introduced.token.length < 16) {
      return { accepted: false, code: 'INVALID', message: 'invalid vouch' };
    }
    setTimeout(() => {
      if (!this.disposed) this.addTrustedDevice(introduced.id, introduced.name, introduced.platform, introduced.token);
    }, 0);
    return { accepted: true, code: '', message: '' };
  }
  private verifyTrustedPeer(peerId: string, token: string): boolean {
    const entry = this.trustedMap.get(peerId);
    if (!entry) return false;
    return safeTokenEquals(entry.token, token);
  }
  private persistTrustedCircle(): void {
    const sorted = Array.from(this.trustedMap.values()).sort((a: TrustedDevice, b: TrustedDevice) => b.trustedAt - a.trustedAt);
    this.trustedDevices = sorted;
    saveTrustedDevices(JSON.stringify(sorted)).catch(() => {});
  }
  private addTrustedDevice(peerId: string, peerName: string, platform: string, token: string): void {
    if (!peerId || peerId === this.deviceId || token.length < 16) return;
    this.trustedMap.set(peerId, {
      id: peerId,
      name: peerName || 'LxMine',
      platform: platform || 'unknown',
      token,
      trustedAt: Date.now(),
    });
    this.persistTrustedCircle();
    this.autoSyncBackoff.delete(peerId);
    this.autoSyncExchanged.delete(peerId);
    if (this.lanAutoSync && this.storeReady) {
      this.discovery?.announceNow();
      this.scheduleAutoSyncReconcile(250, true);
    }
  }
  private syncTrustedDisplayNames(onlineDevices: LanDevice[]): void {
    let changed = false;
    for (const dev of onlineDevices) {
      const existing = this.trustedMap.get(dev.id);
      if (existing && dev.name && existing.name !== dev.name) {
        this.trustedMap.set(dev.id, {
          id: existing.id,
          name: dev.name,
          platform: existing.platform,
          token: existing.token,
          trustedAt: existing.trustedAt,
        });
        changed = true;
      }
    }
    if (changed) this.persistTrustedCircle();
  }
  private removeTrustedLocal(peerId: string): TrustedDevice | null {
    const removed = this.trustedMap.get(peerId) ?? null;
    if (!removed) return null;
    this.trustedMap.delete(peerId);
    this.pendingVouches = this.pendingVouches.filter((v: PendingVouch) => v.targetId !== peerId && v.introduced.id !== peerId);
    this.persistPendingVouches();
    this.persistTrustedCircle();
    this.autoSyncBackoff.delete(peerId);
    this.autoSyncExchanged.delete(peerId);
    return removed;
  }
  private removeTrustedDevice(peerId: string): void {
    const removed = this.removeTrustedLocal(peerId);
    if (!removed) return;
    this.message = `已将「${removed.name}」移出信任圈`;
    this.notify(this.message, 1800);
    const online = this.devices.find((item: LanDevice) => item.id === removed.id);
    if (online && online.receiveMode !== 'pull' && online.port > 0) {
      const payload: UnpairRequestPayload = {
        protocol: 'lxlia-lansync/1',
        version: 1,
        type: 'unpair',
        device: { id: this.deviceId, name: this.deviceName, platform: 'harmony' },
        trustToken: removed.token,
      };
      unpairDirect(online.address, online.port, payload).catch(() => {});
    }
  }
  private async pairDevice(device: LanDevice): Promise<void> {
    if (this.busy) return;
    const code = generatePairCode();
    const token = generateTrustToken();
    const ownPeers: PeerSummary[] = [];
    const preIntroduced: IntroducedPeer[] = [];
    if (this.trustCircleTransitive) {
      for (const item of this.trustedMap.values()) {
        if (item.id === device.id) continue;
        ownPeers.push({ id: item.id, name: item.name, platform: item.platform });
        if (device.receiveMode === 'pull') {
          preIntroduced.push({ id: item.id, name: item.name, platform: item.platform, token: generateTrustToken() });
        }
        if (ownPeers.length >= 32) break;
      }
    }
    this.busy = true;
    this.message = `等待「${device.name}」确认加入信任圈（核对验证码：${formatPairCode(code)}）…`;
    try {
      const payload: PairRequestPayload = {
        protocol: 'lxlia-lansync/1',
        version: 1,
        type: 'pair',
        code,
        token,
        transitive: this.trustCircleTransitive,
        peers: ownPeers,
        introducedPeers: preIntroduced.length > 0 ? preIntroduced : undefined,
        device: { id: this.deviceId, name: this.deviceName, platform: 'harmony' },
      };
      let res: LanPushResponse;
      if (device.receiveMode === 'pull') {
        const confirmation = this.syncServer.offerPair(device.id, JSON.stringify(payload));
        this.discovery?.announceTo(device.address);
        res = await confirmation;
      } else {
        res = await pairDirect(device.address, device.port, payload);
      }
      if (res.accepted) {
        const peerId = res.peerId || device.id;
        const peerName = res.peerName || device.name;
        const peerPlatform = res.peerPlatform || device.platform;
        this.addTrustedDevice(peerId, peerName, peerPlatform, token);
        let extraCount = 0;
        if (this.trustCircleTransitive && res.transitive === true) {
          if (device.receiveMode === 'pull' && preIntroduced.length > 0) {
            const accIds = new Set<string>(res.acceptedIntroducedIds ?? []);
            for (const pre of preIntroduced) {
              if (accIds.size === 0 || accIds.has(pre.id)) {
                this.queuePendingVouch(pre.id, { id: peerId, name: peerName, platform: peerPlatform, token: pre.token });
              }
            }
          }
          for (const intro of (res.introducedPeers ?? [])) {
            if (!intro || !intro.id || intro.id === this.deviceId || intro.id === peerId || intro.token.length < 16) continue;
            if (this.trustedMap.has(intro.id)) continue;
            this.addTrustedDevice(intro.id, intro.name, intro.platform, intro.token);
            extraCount += 1;
          }
          for (const rv of (res.reverseVouches ?? [])) {
            if (!rv || !rv.id || rv.id === this.deviceId || rv.token.length < 16 || !this.trustedMap.has(rv.id)) continue;
            this.queuePendingVouch(rv.id, { id: peerId, name: peerName, platform: peerPlatform, token: rv.token });
          }
        }
        const suffix = extraCount > 0 ? `（并同步加入对方信任圈内 ${extraCount} 台设备）` : '';
        this.message = `已将「${peerName}」加入设备信任圈${suffix}`;
      } else {
        this.message = res.message ? `对方未接受：${res.message}` : '对方拒绝了信任请求';
      }
      this.notify(this.message, 2400);
    } catch (error) {
      this.message = `加入信任圈失败：${(error as Error).message}`;
      this.notify(this.message, 3000);
    } finally {
      this.busy = false;
    }
  }
  private async send(device: LanDevice): Promise<void> {
    if (this.busy) return;
    const trusted = this.trustedMap.get(device.id);
    if (!trusted) {
      await this.pairDevice(device);
      return;
    }
    this.busy = true; this.message = `等待「${device.name}」确认接收…`;
    try {
      await this.persist();
      const bundle: SyncBundle = { protocol: 'lxlia-lansync/1', version: 1, createdAt: Date.now(), device: { id: this.deviceId, name: this.deviceName, platform: 'harmony' },
        trustToken: trusted.token, settings: this.settings, playlists: this.playlists, sources: this.sources, activeSourceId: this.activeId };
      let res: LanPushResponse;
      if (device.receiveMode === 'pull') {
        const confirmation = this.syncServer.offerPushDetailed(device.id, JSON.stringify(bundle));
        this.discovery?.announceTo(device.address);
        res = await confirmation;
      } else res = await pushBundleDetailed(device, bundle);
      if (res.accepted) {
        this.message = `已同步到「${device.name}」`;
      } else if (res.code === 'UNTRUSTED') {
        this.message = `「${device.name}」已将本机移出信任圈，请先移除再重新加入信任圈`;
      } else {
        this.message = res.message ? `对方未接受：${res.message}` : '对方未接受同步';
      }
      this.notify(this.message, 2200);
    } catch (error) { this.message = `发送失败：${(error as Error).message}`; }
    finally { this.busy = false; }
  }
  private async sendDirect(target: string): Promise<void> {
    const raw = target.trim();
    if (!raw || this.busy) return;
    const colon = raw.lastIndexOf(':');
    const address = colon > 0 ? raw.slice(0, colon).trim() : raw;
    const port = colon > 0 ? Number(raw.slice(colon + 1).trim()) : 41300;
    if (!address || !Number.isFinite(port) || port <= 0 || port > 65535) {
      this.message = '请输入有效的 IP:端口（例如 192.168.1.10:41300）';
      this.notify(this.message);
      return;
    }
    const pairCode = generatePairCode();
    const pairToken = generateTrustToken();
    this.busy = true;
    this.message = `正在连接 ${address}:${port}（若未信任将请求加入信任圈，验证码：${formatPairCode(pairCode)}）…`;
    try {
      await this.persist();
      const pingInfo = await pingDirect(address, port, 5000);
      if (!pingInfo || !pingInfo.id) {
        throw new Error('无法连接目标设备，请检查 IP、端口和 Wi-Fi');
      }
      if (pingInfo.id === this.deviceId) {
        throw new Error('不能向本机自身发送同步');
      }
      const peerName = pingInfo.name || `${address}:${port}`;
      const peerPlatform = pingInfo.platform || 'unknown';
      const trusted = this.trustedMap.get(pingInfo.id);
      if (!trusted) {
        const ownPeers: PeerSummary[] = [];
        if (this.trustCircleTransitive) {
          for (const item of this.trustedMap.values()) {
            if (item.id === pingInfo.id) continue;
            ownPeers.push({ id: item.id, name: item.name, platform: item.platform });
            if (ownPeers.length >= 32) break;
          }
        }
        const pairPayload: PairRequestPayload = {
          protocol: 'lxlia-lansync/1',
          version: 1,
          type: 'pair',
          code: pairCode,
          token: pairToken,
          transitive: this.trustCircleTransitive,
          peers: ownPeers,
          device: { id: this.deviceId, name: this.deviceName, platform: 'harmony' },
        };
        const pairRes = await pairDirect(address, port, pairPayload);
        if (pairRes.accepted) {
          const finalId = pairRes.peerId || pingInfo.id;
          const finalName = pairRes.peerName || peerName;
          const finalPlatform = pairRes.peerPlatform || peerPlatform;
          this.addTrustedDevice(finalId, finalName, finalPlatform, pairToken);
          let extraCount = 0;
          if (this.trustCircleTransitive && pairRes.transitive === true) {
            for (const intro of (pairRes.introducedPeers ?? [])) {
              if (!intro || !intro.id || intro.id === this.deviceId || intro.id === finalId || intro.token.length < 16) continue;
              if (this.trustedMap.has(intro.id)) continue;
              this.addTrustedDevice(intro.id, intro.name, intro.platform, intro.token);
              extraCount += 1;
            }
            for (const rv of (pairRes.reverseVouches ?? [])) {
              if (!rv || !rv.id || rv.id === this.deviceId || rv.token.length < 16 || !this.trustedMap.has(rv.id)) continue;
              this.queuePendingVouch(rv.id, { id: finalId, name: finalName, platform: finalPlatform, token: rv.token });
            }
          }
          const suffix = extraCount > 0 ? `（并同步加入对方信任圈内 ${extraCount} 台设备）` : '';
          this.message = `已将「${finalName}」加入信任圈${suffix}，再次点击即可发送或自动同步`;
        } else {
          this.message = pairRes.message ? `对方未接受信任请求：${pairRes.message}` : '对方拒绝了信任请求';
        }
        this.notify(this.message, 2600);
        return;
      }
      const bundle: SyncBundle = { protocol: 'lxlia-lansync/1', version: 1, createdAt: Date.now(), device: { id: this.deviceId, name: this.deviceName, platform: 'harmony' },
        trustToken: trusted.token, settings: this.settings, playlists: this.playlists, sources: this.sources, activeSourceId: this.activeId };
      const res = await pushDirectDetailed(address, port, bundle, '/lxlia-sync/push', 130000);
      if (res.accepted) {
        this.message = `已直连同步到「${peerName}」`;
      } else if (res.code === 'UNTRUSTED') {
        this.message = `「${peerName}」已将本机移出信任圈，请先移除再重新加入信任圈`;
      } else {
        this.message = res.message ? `对方未接受：${res.message}` : '对方未接受同步';
      }
      this.notify(this.message, 2600);
    } catch (error) {
      this.message = `直连失败：${(error as Error).message}`;
      this.notify(this.message, 3000);
    } finally { this.busy = false; }
  }
  private scheduleAutoSyncReconcile(delayMs: number = 350, forceLocalPush: boolean = false): void {
    if (!this.lanAutoSync || !this.storeReady || this.disposed || this.trustedMap.size === 0) return;
    if (this.autoSyncReconcileTimer >= 0) clearTimeout(this.autoSyncReconcileTimer);
    if (this.handoffAnnounceTimer >= 0) clearTimeout(this.handoffAnnounceTimer);
    this.handoffAnnounceTimer = -1;
    this.autoSyncReconcileTimer = setTimeout(() => {
      this.autoSyncReconcileTimer = -1;
      this.reconcileAutoSyncPeers(forceLocalPush).catch(() => {});
    }, delayMs);
  }
  private async reconcileAutoSyncPeers(forceLocalPush: boolean = false): Promise<void> {
    if (!this.lanAutoSync || !this.storeReady || this.disposed || this.trustedMap.size === 0) return;
    const effectiveForce = forceLocalPush && Date.now() >= this.suppressAutoSyncUntil;
    const myDigest = computeSyncDigest(this.playlists);
    const now = Date.now();
    const candidates = this.devices.filter((peer: LanDevice) => {
      if (peer.autoSyncPlaylists !== true || peer.port <= 0) return false;
      if (!this.trustedMap.has(peer.id)) return false;
      if (this.autoSyncInFlight.has(peer.id)) return false;
      const backoff = this.autoSyncBackoff.get(peer.id) ?? 0;
      if (now < backoff) return false;
      const peerDigest = peer.syncDigest ?? '';
      if (peerDigest && peerDigest === myDigest) {
        this.autoSyncBackoff.delete(peer.id);
        return false;
      }
      const pairKey = `${myDigest}|${peerDigest}`;
      if (!effectiveForce && this.autoSyncExchanged.get(peer.id) === pairKey) return false;
      if (peer.receiveMode === 'pull') {
        return effectiveForce;
      }
      return effectiveForce || this.deviceId < peer.id || !peerDigest;
    });
    if (!candidates.length) return;
    let mergedLocally = false;
    await Promise.allSettled(candidates.map(async (peer: LanDevice) => {
      const trusted = this.trustedMap.get(peer.id);
      if (!trusted) return;
      this.autoSyncInFlight.add(peer.id);
      try {
        const bundle: SyncBundle = {
          protocol: 'lxlia-lansync/1',
          version: 1,
          createdAt: Date.now(),
          device: { id: this.deviceId, name: this.deviceName, platform: 'harmony' },
          trustToken: trusted.token,
          syncDigest: myDigest,
          settings: {},
          playlists: this.playlists,
          sources: [],
          activeSourceId: '',
        };
        const timeoutMs = peer.receiveMode === 'pull' ? 3500 : 10000;
        const res = await exchangeAutoPlaylists(peer.address, peer.port, bundle, timeoutMs);
        if (res.code === 'UNTRUSTED') {
          this.autoSyncBackoff.set(peer.id, Date.now() + 30000);
          return;
        }
        if (!res.accepted) {
          this.autoSyncBackoff.set(peer.id, Date.now() + 5000);
          return;
        }
        this.autoSyncBackoff.delete(peer.id);
        let postDigest = computeSyncDigest(this.playlists);
        if (res.playlists.length > 0 && !this.disposed) {
          try {
            const beforeJson = JSON.stringify(this.playlists);
            const remoteLists = parsePlaylists(JSON.stringify(res.playlists));
            const merged = mergeSyncPlaylists(this.playlists, remoteLists);
            postDigest = computeSyncDigest(merged);
            if (JSON.stringify(merged) !== beforeJson) {
              mergedLocally = true;
              this.suppressAutoSyncUntil = Date.now() + 2500;
              this.playlists = merged;
              this.syncLikedKeysStorage();
              if (this.openedPlaylist) {
                const updated = this.openedPlaylist.isFavorite
                  ? merged.find((item: MusicPlaylist) => item.isFavorite)
                  : merged.find((item: MusicPlaylist) => item.id === this.openedPlaylist?.id);
                if (updated) this.openedPlaylist = updated;
              }
              this.save();
            }
          } catch (_) {}
        }
        const remoteDigest = res.syncDigest || (peer.syncDigest ?? '');
        this.autoSyncExchanged.set(peer.id, `${postDigest}|${remoteDigest}`);
      } catch (_) {
        this.autoSyncBackoff.set(peer.id, Date.now() + 5000);
      } finally {
        this.autoSyncInFlight.delete(peer.id);
      }
    }));
    if (mergedLocally && !this.disposed) {
      this.discovery?.announceNow();
      const toastNow = Date.now();
      if (toastNow - this.lastAutoSyncToastAt >= 2500) {
        this.lastAutoSyncToastAt = toastNow;
        this.notify('已自动合并局域网歌单与我的收藏', 1800);
      }
      this.scheduleAutoSyncReconcile(450, false);
    }
  }
  private triggerAutoSync(): void {
    if (!this.lanAutoSync || this.trustedMap.size === 0 || Date.now() < this.suppressAutoSyncUntil || this.disposed) return;
    this.discovery?.announceNow();
    if (this.autoSyncTimer >= 0) clearTimeout(this.autoSyncTimer);
    this.autoSyncTimer = setTimeout(() => {
      this.autoSyncTimer = -1;
      this.reconcileAutoSyncPeers(true).catch(() => {});
    }, 650);
  }
  /** 用户确认后校验全部数据，再持久化，最后回执；失败保留原数据。 */
  private async respond(accepted: boolean): Promise<void> {
    const incoming = this.incoming;
    if (!incoming || this.applying) return;
    this.applying = true;
    try {
      if (incoming.kind === 'pair') {
        const pairOpts: PairRespondOptions = { transitive: false, introducedPeers: [], reverseVouches: [] };
        if (accepted && incoming.peerId && incoming.pairToken) {
          const existingBefore: TrustedDevice[] = [];
          for (const item of this.trustedMap.values()) {
            if (item.id !== incoming.peerId) existingBefore.push(item);
          }
          this.addTrustedDevice(incoming.peerId, incoming.peerName, incoming.platform, incoming.pairToken);
          let extraCount = 0;
          if (this.trustCircleTransitive && incoming.transitive === true) {
            pairOpts.transitive = true;
            const initiatorKnown = new Set<string>();
            for (const p of (incoming.peers ?? [])) initiatorKnown.add(p.id);
            for (const p of existingBefore) {
              if (initiatorKnown.has(p.id)) continue;
              const freshToken = generateTrustToken();
              pairOpts.introducedPeers.push({ id: p.id, name: p.name, platform: p.platform, token: freshToken });
              this.queuePendingVouch(p.id, {
                id: incoming.peerId,
                name: incoming.peerName,
                platform: incoming.platform,
                token: freshToken,
              });
            }
            for (const q of (incoming.peers ?? [])) {
              if (!q.id || q.id === this.deviceId || q.id === incoming.peerId || this.trustedMap.has(q.id)) continue;
              const revToken = generateTrustToken();
              this.addTrustedDevice(q.id, q.name, q.platform, revToken);
              pairOpts.reverseVouches.push({ id: q.id, name: q.name, platform: q.platform, token: revToken });
              extraCount += 1;
            }
          }
          const suffix = extraCount > 0 ? `（并同步加入对方信任圈内 ${extraCount} 台设备）` : '';
          this.message = `已将「${incoming.peerName}」加入设备信任圈${suffix}`;
          this.notify(this.message, 2200);
        }
        await this.syncServer.respond(incoming.id, accepted, '', pairOpts); this.incoming = null;
        return;
      }
      if (accepted) {
        const bundle = JSON.parse(incoming.bundleJson) as SyncBundle;
        const playlists = parsePlaylists(JSON.stringify(bundle.playlists));
        if (!playlists.some((item: MusicPlaylist) => item.isFavorite)) {
          playlists.unshift(createPlaylist('我的收藏', true));
        }
        for (const source of bundle.sources) if (typeof source.script !== 'string' || typeof source.id !== 'string' || typeof source.name !== 'string') throw new Error('音源格式错误');
        bundle.sources = uniqueSyncSources(bundle.sources);
        const activeId = bundle.activeSourceId && bundle.sources.some((source: SyncSourcePayload) => source.id === bundle.activeSourceId) ? bundle.activeSourceId : '';
        const data: AppData = { sourceScript: '', sourcesJson: JSON.stringify(bundle.sources), activeSourceId: activeId, settingsJson: JSON.stringify(bundle.settings), playlistsJson: JSON.stringify(playlists) };
        await saveAppData(data);
        this.sources = bundle.sources; this.activeId = activeId; this.sourceReady = false;
        this.settings = bundle.settings; this.restoreSettings(); this.playlists = playlists; this.openedPlaylist = null;
        this.syncLikedKeysStorage();
        this.restoreSource(); this.message = `已接收「${incoming.peerName}」的数据`;
      }
      await this.syncServer.respond(incoming.id, accepted); this.incoming = null;
    } catch (error) {
      this.error = `同步失败：${(error as Error).message}`;
      await this.syncServer.respond(incoming.id, false, this.error); this.incoming = null;
    } finally { this.applying = false; }
  }
  private refreshAvoidInsets(win: window.Window): void {
    try {
      const ui = this.getUIContext();
      const sys = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      let topPx = sys.topRect.height;
      let bottomPx = sys.bottomRect.height;
      let leftPx = sys.leftRect.width;
      let rightPx = sys.rightRect.width;
      try {
        const nav = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
        bottomPx = Math.max(bottomPx, nav.bottomRect.height);
      } catch (_) {}
      try {
        const cut = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
        topPx = Math.max(topPx, cut.topRect.height);
        leftPx = Math.max(leftPx, cut.leftRect.width);
        rightPx = Math.max(rightPx, cut.rightRect.width);
        if (isHarmonyPc() || this.landscape) {
          this.cutoutExactMode = false;
          this.cutoutTopLeft = 0;
          this.cutoutTopTop = 0;
          this.cutoutTopWidth = 0;
          this.cutoutTopHeight = 0;
        } else {
          // 首次冷启动先用 TYPE_CUTOUT 同步兜底，随后始终用 display.getCutoutInfo() 硬件物理镜头坐标覆盖，
          // 彻底消除系统避让区（top=0 且含状态栏下边距）导致的摄像头错位偏移。
          const cW = ui.px2vp(cut.topRect.width);
          const cH = ui.px2vp(cut.topRect.height);
          if (!this.cutoutExactMode) {
            if (cW >= 8 && cH >= 8) {
              this.cutoutTopLeft = ui.px2vp(cut.topRect.left);
              this.cutoutTopTop = ui.px2vp(cut.topRect.top);
              this.cutoutTopWidth = cW;
              this.cutoutTopHeight = cH;
            } else {
              this.cutoutTopLeft = 0;
              this.cutoutTopTop = 0;
              this.cutoutTopWidth = 0;
              this.cutoutTopHeight = 0;
            }
          }
          const fetchSeq = ++this.cutoutFetchSeq;
          try {
            const disp = display.getDefaultDisplaySync();
            disp.getCutoutInfo().then((info: display.CutoutInfo) => {
              if (this.disposed || fetchSeq !== this.cutoutFetchSeq || this.landscape || isHarmonyPc()) return;
              let winLeftPx = 0;
              let winTopPx = 0;
              try {
                const wr = (this.mainWindow ?? win).getWindowProperties().windowRect;
                winLeftPx = wr.left;
                winTopPx = wr.top;
              } catch (_) {}
              const rects = info?.boundingRects ?? [];
              let matched = false;
              for (const rect of rects) {
                const rl = ui.px2vp(rect.left - winLeftPx);
                const rt = ui.px2vp(rect.top - winTopPx);
                const rw = ui.px2vp(rect.width);
                const rh = ui.px2vp(rect.height);
                const maxW = Math.max(320, this.viewportWidth);
                if (rw >= 10 && rh >= 10 && rt >= 0 && rt <= 44 && rl >= -2 && (rl + rw) <= (maxW + 2) && rw < maxW * 0.55) {
                  this.cutoutTopLeft = rl;
                  this.cutoutTopTop = rt;
                  this.cutoutTopWidth = rw;
                  this.cutoutTopHeight = rh;
                  this.cutoutExactMode = true;
                  matched = true;
                  break;
                }
              }
              if (!matched) {
                this.cutoutExactMode = false;
                this.cutoutTopLeft = 0;
                this.cutoutTopTop = 0;
                this.cutoutTopWidth = 0;
                this.cutoutTopHeight = 0;
              }
            }).catch(() => {});
          } catch (_) {}
        }
      } catch (_) {}
      const rawTop = ui.px2vp(topPx);
      if (!this.handoffIslandActive && rawTop > 0) {
        this.stableStatusInset = rawTop;
      }
      const nextTop = this.handoffIslandActive ? Math.max(rawTop, this.stableStatusInset) : rawTop;
      const nextBottom = Math.max(12, ui.px2vp(bottomPx));
      const nextLeft = Math.max(0, ui.px2vp(leftPx));
      const nextRight = Math.max(0, ui.px2vp(rightPx));
      if (Math.abs(nextTop - this.statusInset) >= 1) this.statusInset = nextTop;
      if (Math.abs(nextBottom - this.bottomInset) >= 1) this.bottomInset = nextBottom;
      if (Math.abs(nextLeft - this.leftInset) >= 1) this.leftInset = nextLeft;
      if (Math.abs(nextRight - this.rightInset) >= 1) this.rightInset = nextRight;
    } catch (_) {}
  }
  private async configureWindow(): Promise<void> {
    try {
      const win = this.mainWindow ?? await window.getLastWindow(getContext(this) as common.UIAbilityContext);
      if (!this.mainWindow) {
        this.mainWindow = win;
        await win.setWindowLayoutFullScreen(true);
      }
      this.refreshAvoidInsets(win);
      if (!this.avoidAreaListening) {
        this.avoidAreaListening = true;
        try {
          win.on('avoidAreaChange', () => {
            if (!this.disposed && this.mainWindow) this.refreshAvoidInsets(this.mainWindow);
          });
        } catch (_) {}
      }
      this.applyOrientation(this.showPlayer);
      this.updateSystemBars();
      if (this.handoffIslandActive) this.syncIslandStatusBar(true);
    } catch (_) {}
  }
  /** 只有播放详情页允许旋转；其余页面锁竖屏，平板与车机不锁方向，鸿蒙 PC 窗口自由缩放不调方向锁。 */
  private applyOrientation(detail: boolean): void {
    if (deviceInfo.deviceType === '2in1') return;
    const win = this.mainWindow;
    if (!win) return;
    const freeRotate = deviceInfo.deviceType === 'car' || deviceInfo.deviceType === 'tablet';
    if (freeRotate) {
      win.setPreferredOrientation(window.Orientation.AUTO_ROTATION_RESTRICTED).catch((error: Error) => console.warn(`[Orientation] ${error.message}`));
      return;
    }
    const detailMode = this.allowLandscapeLocked ? window.Orientation.AUTO_ROTATION : window.Orientation.AUTO_ROTATION_RESTRICTED;
    const target = detail ? detailMode : window.Orientation.PORTRAIT;
    win.setPreferredOrientation(target).catch((error: Error) => console.warn(`[Orientation] ${error.message}`));
  }
  /** 点一栏里的圆球展开成两栏：清掉滚动方向累计，避免展开后又被惯性滚动立刻收回。 */
  private expandDock(): void {
    this.dockCollapsed = false;
    this.scrollTravel = 0;
    this.lastScrollOffset = -1;
    this.suppressScrollUntil = Date.now() + 600;
  }
  /** 详情页默认显示控件，双指纵向滑动切换沉浸，关闭详情页时恢复控件。 */
  private syncStageControls(): void {
    if (!this.showPlayer && (!this.stageControlsVisible || this.stageControlsReveal !== 1)) {
      this.stageControlsVisible = true;
      this.stageControlsReveal = 1;
    }
  }
  private stageControlsVisibilityChanged(): void {
    const target = this.stageControlsVisible ? 1 : 0;
    if (this.stageControlsReveal === target) return;
    if (!this.showPlayer) {
      this.stageControlsReveal = target;
      return;
    }
    this.getUIContext().animateTo(
      { duration: 240, curve: curves.cubicBezierCurve(0.2, 0.8, 0.2, 1) },
      () => { this.stageControlsReveal = target; }
    );
  }
  private toggleStageControls(show: boolean): void {
    if (!this.showPlayer) return;
    if (this.stageControlsVisible === show) return;
    this.pcImmersiveHovered = false;
    this.stageControlsVisible = show;
  }
  /** 双指上滑显示控件，下滑进入沉浸；若两指间距明显变化则属于双指缩放舞台，不触发沉浸切换。 */
  private stageGestureTouch(event: TouchEvent): void {
    if (!this.showPlayer || !this.foreground || this.commentsOpen || event.type === TouchType.Cancel) {
      this.twoFingerActive = false; this.twoFingerStartY = -1; this.twoFingerLastY = -1;
      this.twoFingerStartDist = 0; this.twoFingerLastDist = 0;
      return;
    }
    const dist = event.touches.length >= 2
      ? Math.hypot((event.touches[0].x || 0) - (event.touches[1].x || 0), event.touches[0].y - event.touches[1].y)
      : 0;
    if (event.type === TouchType.Down) {
      this.twoFingerActive = event.touches.length >= 2;
      this.twoFingerStartY = this.twoFingerActive ? (event.touches[0].y + event.touches[1].y) / 2 : -1;
      this.twoFingerLastY = this.twoFingerStartY;
      this.twoFingerStartDist = this.twoFingerActive ? dist : 0;
      this.twoFingerLastDist = this.twoFingerStartDist;
      return;
    }
    if (event.type === TouchType.Move) {
      if (!this.twoFingerActive && event.touches.length >= 2) {
        this.twoFingerActive = true;
        this.twoFingerStartY = (event.touches[0].y + event.touches[1].y) / 2;
        this.twoFingerStartDist = dist;
        this.twoFingerLastDist = this.twoFingerStartDist;
      }
      if (this.twoFingerActive && event.touches.length >= 2) {
        this.twoFingerLastY = (event.touches[0].y + event.touches[1].y) / 2;
        this.twoFingerLastDist = dist;
      }
      return;
    }
    if (event.type === TouchType.Up) {
      if (this.twoFingerActive && this.twoFingerStartY >= 0 && this.twoFingerLastY >= 0) {
        const delta = this.twoFingerLastY - this.twoFingerStartY;
        const pinched = Math.abs(this.twoFingerLastDist - this.twoFingerStartDist) > 20;
        if (!pinched && Math.abs(delta) > 36) this.toggleStageControls(delta < 0);
      }
      this.twoFingerActive = false; this.twoFingerStartY = -1; this.twoFingerLastY = -1;
      this.twoFingerStartDist = 0; this.twoFingerLastDist = 0;
    }
  }
  private foregroundChanged(): void {
    if (this.foreground) this.prewarmStages();
    if (!this.foreground) this.savePlayback(true);
    if (this.foreground !== this.lastForeground) {
      this.lastForeground = this.foreground;
      if (this.foreground && !this.disposed) {
        if (this.systemHandoff) {
          this.handoffNoticeBlocked = !handoffNotificationsAllowed();
          this.refreshLanHandoffCandidate();
        }
        if (!this.systemHandoff || !this.handoffCandidates.some((d: LanDevice) => !!this.discovery?.recentPeer(d.id))) {
          this.discovery?.restart().then(() => { this.lanSsid = this.discovery?.getSsid() ?? ''; }).catch((error: Error) => { this.message = `重新连接局域网失败：${error.message}`; });
        }
        this.maybeRefreshHomeLive();
      }
    }
    this.grip.stop(); this.gripSide = 'center';
    if (this.foreground && this.gripEnabled && this.gripSupported && !this.disposed) {
      this.grip.start(getContext(this) as common.UIAbilityContext, (side: GripSide) => {
        this.getUIContext().animateTo({ curve: curves.springMotion(0.44, 0.85) }, () => { this.gripSide = side; });
      }).then((available: boolean | null) => {
        if (available === false && this.foreground && this.gripEnabled) {
          this.gripEnabled = false;
          this.gripSupported = false;
          this.save();
        }
      });
    }
  }
  private askIncoming(): void {
    const request = this.incoming; if (!request) return;
    this.promptedIncoming = request.id;
    if (request.kind === 'pair') {
      const codeText = formatPairCode(request.pairCode ?? '');
      const transitiveNote = request.transitive
        ? '\n\n对方已开启「信任圈成员互通」：若本机也开启此开关，确认后双方信任圈内已有设备将自动互相加入。'
        : '';
      this.getUIContext().showAlertDialog({
        title: '信任圈加入请求',
        message: `「${request.peerName}」（${devicePlatformName(request.platform)}）请求加入您的设备信任圈。\n\n核对验证码：${codeText}\n\n确认加入后，双方可互相发送整份数据并自动同步歌单。${transitiveNote}`,
        autoCancel: false,
        systemMaterial: musicMenuMaterial(),
        primaryButton: { value: '拒绝', action: () => { this.respond(false); } },
        secondaryButton: { value: '信任此设备', action: () => { this.respond(true); } }
      });
      return;
    }
    this.getUIContext().showAlertDialog({ title: '接收同步',
      message: `已信任设备「${request.peerName}」将发送 ${request.summary.playlists} 个歌单、${request.summary.sources} 个音源及 ${request.summary.settings} 项设置。接收后覆盖本机对应数据。`,
      autoCancel: false, systemMaterial: musicMenuMaterial(), primaryButton: { value: '拒绝', action: () => { this.respond(false); } },
      secondaryButton: { value: '接收并覆盖', action: () => { this.respond(true); } } });
  }
  @Builder private songListHeader($$: SongListInput) {
      if ($$.scroller === this.searchScroller && this.searchOpen) {
        ListItem() { Text(`${platformName(this.platform)} · ${$$.songs.length} 首`).fontSize(12).fontColor(MUTED).padding({ top: 12, bottom: 16 }) }
      }
      if ($$.scroller === this.playlistScroller && this.openedPlaylist) {
        ListItem() {
          SongListTools({ countText: `${$$.songs.length} 首歌曲`,
            disabled: !$$.songs.length,
            wide: this.wide,
            showDelete: this.canDeleteOpenedPlaylist() || (this.openedPlaylist.kind === 'recent' && $$.songs.length > 0),
            deleteLabel: this.openedPlaylist.kind === 'recent' ? '清空' : '删除歌单',
            showEdit: this.canDeleteOpenedPlaylist(),
            showCustomCover: this.canCustomizeOpenedPlaylistCover(),
            showBatchCollect: $$.songs.length > 0,
            showBatchDownload: $$.songs.length > 0 && this.openedPlaylist.kind !== 'local',
            showCollect: this.canCollectOpenedPlaylist(),
            collected: this.isCollectionSavedToLibrary(this.openedPlaylist.name, this.openedPlaylist.songs ?? []),
            collectLabel: '收藏到曲库',
            onPlayAll: () => { const q = $$.playQueue ?? $$.songs; if (q.length) this.playSong(q[0], q); },
            onSort: (mode: string) => { this.listSortMode = mode; },
            onManual: () => this.openManualOrder(),
            onDelete: () => {
              if (this.openedPlaylist?.kind === 'recent') this.clearRecentSongs();
              else this.deleteOpenedPlaylist();
            },
            onRename: () => this.openSheet('重命名歌单'),
            onCustomCover: () => { if (this.openedPlaylist) this.openCoverPicker(this.openedPlaylist); },
            onBatchDelete: () => { this.editPlaylistOpen = true; },
            onBatchCollect: () => { this.openBatchCollectPicker($$.songs, `批量收藏 · ${this.openedPlaylist?.name ?? '歌单'}`); },
            onBatchDownload: () => { this.openBatchDownloadPicker($$.songs); },
            onCollect: () => {
              if (this.openedPlaylist) {
                this.collectToLibrary(this.openedPlaylist.name, this.openedPlaylist.songs ?? [], this.openedPlaylist.customCover ?? '');
              }
            } })
        }
      }
      if ($$.scroller === this.searchScroller && this.searchOpen) {
        ListItem() {
          SongListTools({ countText: `${$$.songs.length} 首歌曲`, disabled: !$$.songs.length,
            wide: this.wide,
            showBatchCollect: $$.songs.length > 0,
            showBatchDownload: $$.songs.length > 0,
            showCollect: !!this.openedEntity && $$.songs.length > 0,
            collected: this.openedEntity ? this.isCollectionSavedToLibrary(this.openedEntity.name, this.entitySongs) : false,
            collectLabel: this.openedEntity?.kind === 'album' ? '收藏专辑' : '收藏到曲库',
            onPlayAll: () => { if ($$.songs.length) this.playSong($$.songs[0], $$.songs, 0, true, !!$$.fromSearch, !!$$.fromSearch); },
            onSort: (mode: string) => { this.listSortMode = mode; },
            onManual: () => this.openManualOrderFor(this.openedEntity ? this.entitySongs : this.results),
            onBatchCollect: () => { this.openBatchCollectPicker($$.songs, this.openedEntity ? `批量收藏 · ${this.openedEntity.name}` : '批量收藏搜索结果'); },
            onBatchDownload: () => { this.openBatchDownloadPicker($$.songs); },
            onCollect: () => {
              if (this.openedEntity) {
                this.collectToLibrary(this.openedEntity.name, this.entitySongs, this.openedEntity.cover ?? '');
              }
            } })
        }
      }
  }
  @Builder private songList($$: SongListInput) {
    SongListView({
      songs: $$.songs,
      getSongs: () => $$.songs,
      listKey: `${$$.songs.length}|${$$.songs.length ? songKey($$.songs[0]) : ''}|${$$.songs.length > 1 ? songKey($$.songs[$$.songs.length - 1]) : ''}|${this.listSortMode}|${this.listQuery}|${this.openedPlaylist?.id ?? ''}:${this.openedPlaylist?.updatedAt ?? 0}|${this.likedStorageRev}`,
      scroller: $$.scroller, wide: this.wide,
      selectedKey: this.selected ? songKey(this.selected) : '',
      likedSignature: this.likedSignature(),
      contentTop: $$.scroller === this.queueScroller ? 72 : this.headerHeight(),
      contentBottom: $$.scroller === this.queueScroller ? 28 : this.searchOpen ? 150 : 180,
      showRemove: $$.scroller === this.queueScroller || ($$.scroller === this.playlistScroller && this.canRemoveFromOpenedPlaylist()),
      showSwitchPlatform: $$.scroller === this.queueScroller || ($$.scroller === this.playlistScroller && this.canSwitchInOpenedPlaylist()),
      showPlayNext: true,
      hidePlayNextOnActive: $$.scroller === this.queueScroller,
      removeLabel: $$.scroller === this.queueScroller ? '从队列移除' : (this.openedPlaylist?.isFavorite ? '取消收藏' : (this.openedPlaylist?.kind === 'recent' ? '从最近播放移除' : '从歌单移除')),
      header: () => { this.songListHeader($$); }, likedSong: (song: Song) => this.liked(song),
      onPlay: (song: Song, context: Song[]) => {
        const queueToUse = ($$.playQueue && $$.playQueue.length > 0) ? $$.playQueue : context;
        this.playSong(song, queueToUse, 0, true, !!$$.fromSearch, false, !!$$.preserveQueue);
      },
      onPlayNext: (song: Song) => this.playNext(song),
      onLike: (song: Song) => this.like(song), onMore: (song: Song) => this.addToPlaylist(song),
      onDownload: (song: Song) => this.downloadSong(song),
      onRemove: (song: Song) => { if ($$.scroller === this.queueScroller) this.removeFromQueue(song); else this.removeSongFromOpenedPlaylist(song); },
      onSwitchPlatform: (song: Song) => {
        if ($$.scroller === this.queueScroller) {
          this.openSubSheetFromSheet('播放队列', () => { this.openSwitchPlatform(song, 'queue'); });
        } else {
          this.openSwitchPlatform(song, 'playlist');
        }
      },
      onScroll: (offset: number) => { if ($$.scroller !== this.queueScroller) this.homeScroll(offset); } })
  }
  private compactHeader(): boolean { return this.discoveryCompact || this.viewportHeight < 500; }
  private secondaryDock(): boolean { return this.settingsPanel !== 'main' || !!((this.feedSection && !this.feedClosing) || this.openedPlaylist || this.downloadsOpen || (this.sourcesOpen && !this.sourcesClosing)); }
  private feedSectionTitle(): string {
    if (this.feedSection === 'forYou') return '猜你喜欢';
    if (this.feedSection === 'playlists') return '推荐歌单';
    if (this.feedSection === 'newSongs') return '每周新歌';
    if (this.feedSection === 'charts') return '排行榜';
    if (this.feedSection === 'similar') return '相似推荐';
    if (this.feedSection === 'recent') return '最近常听';
    if (this.feedSection === 'library') return '我的歌单';
    return this.homeFeed?.sections?.find((section)=>section.id===this.feedSection)?.title??'更多';
  }
  private feedSectionSubtitle(): string {
    let count = 0;
    if (this.feedSection === 'forYou') count = this.homeFeed?.forYou?.length ?? 0;
    else if (this.feedSection === 'playlists') count = this.homeFeed?.playlists.length ?? 0;
    else if (this.feedSection === 'newSongs') count = this.homeFeed?.newSongs.length ?? 0;
    else if (this.feedSection === 'charts') count = this.homeFeed?.charts.length ?? 0;
    else if (this.feedSection === 'similar') count = this.homeFeed?.similar.length ?? 0;
    else if (this.feedSection === 'recent') count = (this.selected ? 1 : 0) + this.playlists.length;
    else if (this.feedSection === 'library') count = this.playlists.length;
    return count > 0 ? `全部 ${count} 项` : '';
  }
  private feedSectionPlaylists(): FeedPlaylist[] {
    if (this.feedSection === 'charts') return this.homeFeed?.charts ?? [];
    if (this.feedSection === 'playlists') return this.homeFeed?.playlists ?? [];
    return this.homeFeed?.sections?.find((section)=>section.id===this.feedSection)?.items??[];
  }
  private feedSectionSongs(): Song[] {
    if (this.feedSection === 'forYou') return this.homeFeed?.forYou ?? [];
    if (this.feedSection === 'newSongs') return this.homeFeed?.newSongs ?? [];
    if (this.feedSection === 'similar') return this.homeFeed?.similar ?? [];
    if (this.feedSection === 'recent' && this.selected) return [this.selected];
    return [];
  }
  private feedSectionLocal(): MusicPlaylist[] {
    if (this.feedSection === 'recent' || this.feedSection === 'library') return this.playlists;
    return [];
  }
  /** 横幅播放键：不进列表页——静默取歌后直接从第一首开播；已在播则暂停/恢复切换。 */
  private async playFeedFromHome(item: FeedPlaylist): Promise<void> {
    if (this.openedFeedSourceId === item.id && this.selected) { this.toggle(); return; }
    let songs: Song[] = [];
    try {
      if (item.id === 'daily-30') songs = this.homeFeed?.dailySongs ?? this.homeFeed?.newSongs.slice(0, 30) ?? [];
      else if (item.parts && item.parts.length) songs = await loadMergedChartSongs(this.host, item);
      else if (item.source) songs = (await platformFeedSongs(this.host, item)).items;
      else songs = await loadFeedPlaylistSongs(item.id);
    } catch (error) { this.error = `播放失败：${(error as Error).message}`; return; }
    if (!songs.length) { this.error = '歌单暂时没有可播放歌曲'; return; }
    this.openedFeedSourceId = item.id;
    this.playSong(songs[0], songs);
  }
  private openFeedSection(section: string, x: number = 0, y: number = 0, size: number = 36): void {
    clearTimeout(this.feedCloseTimer);
    this.feedOpening = true;
    this.feedClosing = false;
    this.feedReadyAt = Date.now() + 350;
    if (x > this.viewportWidth || y > this.viewportHeight || size > 60) {
      x = this.getUIContext().px2vp(x); y = this.getUIContext().px2vp(y); size = this.getUIContext().px2vp(size);
    }
    this.feedAnchorX = x; this.feedAnchorY = y; this.feedAnchorSize = Math.max(24, size || 36);
    this.feedSection = section;
    const spec=this.homeFeed?.sections?.find((item:FeedSection)=>item.id===section);const platform=this.homePlatform;
    if(spec?.request){
      // 分类/榜单类板块按需拉取：详情页先显示加载圈，数据回填后消失。
      this.feedSectionLoading = true;
      loadPlatformSection(this.host,spec.request,()=>this.disposed||this.feedSection!==section||this.homePlatform!==platform).then((items:FeedPlaylist[])=>{
        const feed=this.homeFeed;if(!feed||this.disposed||this.feedSection!==section||this.homePlatform!==platform)return;
        const sections=feed.sections?.map((item:FeedSection):FeedSection=>({id:item.id,title:item.title,kind:item.kind,items:item.id===section?items:item.items,error:item.error,request:item.request}));
        this.homeFeed={source:feed.source,sections,playlists:section==='playlists'?items:feed.playlists,newSongs:feed.newSongs,charts:section==='charts'?items:feed.charts,similar:feed.similar,daily:feed.daily,dailySongs:feed.dailySongs};
        this.feedSectionLoading = false;
      }).catch((error:Error)=>{if(this.feedSection===section){this.message=error.message;this.feedSectionLoading = false;}});
    }
    if(section==='similar'&&this.selected){
      const seed=this.selected;
      this.feedSectionLoading = true;
      searchAllLx(this.homePlatform as LxSearchSource,seed.singer||seed.name,()=>{},()=>this.feedSection!=='similar'||this.disposed).then((result)=>{
        if(this.feedSection!=='similar'||this.disposed)return;
        const feed=this.homeFeed;if(!feed)return;
        this.homeFeed={source:feed.source,sections:feed.sections,playlists:feed.playlists,newSongs:feed.newSongs,charts:feed.charts,similar:result.items.filter((song:Song)=>songKey(song)!==songKey(seed))};
        if(result.warning)this.message=result.warning;
        this.feedSectionLoading = false;
      }).catch((error:Error)=>{this.error=error.message;this.feedSectionLoading = false;});
    }
    this.searchOpen = false; this.openedEntity = null; this.openedPlaylist = null; this.downloadsOpen = false;
    this.feedReveal = 0;
    this.getUIContext().animateTo({ curve: curves.springMotion(0.36, 0.94) }, () => { this.feedReveal = 1; });
    setTimeout(() => { this.feedOpening = false; try { this.feedScroller.scrollTo({ xOffset: 0, yOffset: 0 }); } catch (_) {} }, 0);
  }
  private closeFeedSection(): void {
    clearTimeout(this.feedCloseTimer);
    this.feedClosing = true;
    this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.96) }, () => { this.feedReveal = 0; });
    this.feedCloseTimer = setTimeout(() => {
      // 分类详情是临时板块：离开后从首页 sections 移除，首页底部不会多出板块。
      const feed = this.homeFeed;
      if (feed && this.feedSection.startsWith('category-')) {
        feed.sections = (feed.sections ?? []).filter((section: FeedSection) => section.id !== this.feedSection);
      }
      this.feedSection = ''; this.feedClosing = false;
    }, 320);
  }
  private openSources(): void {
    clearTimeout(this.sourcesCloseTimer);
    try { this.settingsRestoreOffset = this.settingsScroller.currentOffset().yOffset; } catch (_) {}
    this.sourcesVisited = true;
    this.sourcesClosing = false;
    this.sourcesReveal = 1;
    this.sourcesOpen = true;
    this.discoveryCompact = false;
  }
  private closeSources(): void {
    clearTimeout(this.sourcesCloseTimer);
    this.sourcesClosing = false;
    this.sourcesOpen = false;
    this.sourcesReveal = 1;
    const targetOffset = this.settingsRestoreOffset;
    setTimeout(() => { try { this.settingsScroller.scrollTo({ xOffset: 0, yOffset: targetOffset }); } catch (_) {} }, 32);
  }
  private openDownloads(fromTab: string): void {
    if (fromTab === '设置') {
      try { this.settingsRestoreOffset = this.settingsScroller.currentOffset().yOffset; } catch (_) {}
    }
    this.downloadsReturnTab = fromTab;
    this.settingsPanel = 'main';
    this.tab = '资料库';
    this.downloadsOpen = true;
    this.openedPlaylist = null;
    this.hydrateDownloadCovers().catch(() => {});
  }
  private async hydrateDownloadCovers(): Promise<void> {
    const missing = this.downloadItems.filter((item: MusicDownload) => !item.song.coverUrl && item.song.name);
    if (!missing.length) return;
    const found = new Map<string, string>();
    const known = new Map<string, string>();
    for (const pl of this.playlists) {
      for (const s of (pl.songs ?? [])) if (s.coverUrl) known.set(songKey(s), s.coverUrl);
    }
    for (const s of this.recentSongs) if (s.coverUrl) known.set(songKey(s), s.coverUrl);
    for (const s of this.queue) if (s.coverUrl) known.set(songKey(s), s.coverUrl);
    const needRemote: Song[] = [];
    for (const item of missing) {
      const k = songKey(item.song);
      const hit = known.get(k);
      if (hit) found.set(k, hit);
      else needRemote.push(item.song);
    }
    if (needRemote.length && this.hostReady) {
      try {
        const remote = await hydrateSongCovers(this.host, needRemote.slice(0, 30));
        remote.forEach((url: string, key: string) => {
          if (url) found.set(key, url);
        });
      } catch (_) {}
    }
    if (found.size > 0) this.downloads.updateCovers(found);
  }
  private closeDownloads(): void {
    const returnTab = this.downloadsReturnTab || '资料库';
    this.downloadsOpen = false;
    this.tab = returnTab;
    if (returnTab === '设置') {
      const targetOffset = this.settingsRestoreOffset;
      setTimeout(() => { try { this.settingsScroller.scrollTo({ xOffset: 0, yOffset: targetOffset }); } catch (_) {} }, 16);
    }
  }
  // 歌单详情使用独立 Scroller；打开时换新实例，网格的滚动偏移不会带进详情。
  private closeOpenedPlaylist(): void {
    const returnTab = this.playlistReturnTab;
    const returnFeed = this.playlistReturnFeed;
    const returnSearch = this.playlistReturnSearch;
    const feedOffset = this.playlistReturnFeedOffset;
    const homeOffset = this.playlistReturnHomeOffset;
    const returnToPlayer = this.playlistReturnToPlayer;
    this.openedPlaylist = null; this.openedFeedSourceId = '';
    this.playlistReturnFeed = '';
    this.playlistReturnSearch = false;
    this.playlistReturnToPlayer = false;
    if (returnSearch) {
      this.tab = '发现';
      this.searchOpen = true;
      this.discoveryCompact = false;
    } else if (returnFeed) {
      this.tab = returnTab || '发现';
      this.feedSection = returnFeed;
      this.feedClosing = false;
      this.feedOpening = false;
      this.feedReveal = 1;
      this.feedReadyAt = Date.now() + 350;
      this.discoveryCompact = false;
      for (const delay of [80, 220, 520]) {
        setTimeout(() => { try { this.feedScroller.scrollTo({ xOffset: 0, yOffset: feedOffset }); } catch (_) {} }, delay);
      }
    } else {
      if (returnTab) this.tab = returnTab;
      if (returnTab === '发现') {
        this.homeChipsOffset.scrollOffset = homeOffset;
        this.homeChipsDocked = (this.homeChipsSlotRestVisualTop() - homeOffset) <= this.homeChipsStickyVisualTop() + 4;
      }
      for (const delay of [80, 220, 520]) {
        setTimeout(() => {
          try {
            if (returnTab === '资料库') this.libraryScroller.scrollTo({ xOffset: 0, yOffset: this.libraryRestoreOffset });
            else if (returnTab === '发现') {
              this.homeScroller.scrollTo({ xOffset: 0, yOffset: homeOffset });
              this.homeChipsOffset.scrollOffset = homeOffset;
              this.homeChipsDocked = (this.homeChipsSlotRestVisualTop() - homeOffset) <= this.homeChipsStickyVisualTop() + 4;
            }
          } catch (_) {}
        }, delay);
      }
    }
    if (returnToPlayer && this.selected) {
      this.showPlayer = true;
    }
  }
  private feedSectionChanged(): void {
    if (this.feedSection && !this.feedOpening && !this.feedClosing && this.feedReveal === 0) this.feedReveal = 1;
  }
  private feedDim(): number { return this.feedSection ? this.feedReveal : 0; }
  @LocalBuilder private feedOverlay() {
    if (this.feedSection) {
      Stack({ alignContent: Alignment.TopStart }) {
        Column() {
          FeedSectionPage({ playlists: this.feedSectionPlaylists(), songs: this.feedSectionSongs(), localPlaylists: this.feedSectionLocal(),
            wide: this.wide, contentTop: this.statusInset + 82, scroller: this.feedScroller, emptyText: '这里还没有内容',
            sectionLoading: this.feedSectionLoading,
            selectedKey: this.selected ? songKey(this.selected) : '',
            likedSignature: this.likedSignature(),
            likedSong: (song: Song) => this.liked(song), onLikeSong: (song: Song) => this.like(song),
            onAddToPlaylist: (song: Song) => this.addToPlaylist(song), onDownloadSong: (song: Song) => this.downloadSong(song),
            onPlayNextSong: (song: Song) => this.playNext(song),
            onBatchCollectSongs: (songs: Song[]) => this.openBatchCollectPicker(songs, `批量收藏 · ${this.feedSectionTitle()}`),
            onBatchDownloadSongs: (songs: Song[]) => this.openBatchDownloadPicker(songs),
            onOpenFeed: (item: FeedPlaylist) => { if (Date.now() < this.feedReadyAt) return; let offset = 0; try { offset = this.feedScroller.currentOffset().yOffset; } catch (_) {} this.openFeedPlaylist(item, false, offset).catch(() => {}); },
            onPlaySong: (song: Song, queue: Song[]) => { if (Date.now() < this.feedReadyAt) return; this.playSong(song, queue, 0, true, false, false, true).catch(() => {}); },
            onPlaySongs: (songs: Song[]) => { if (Date.now() < this.feedReadyAt) return; if (songs.length) this.playSong(songs[0], songs).catch(() => {}); },
            statusInset: this.statusInset, bottomInset: this.bottomInset,
            onOpenLocal: (playlist: MusicPlaylist) => { if (Date.now() < this.feedReadyAt) return; this.rememberPlaylistContext(); this.openedPlaylist = playlist; this.tab = '资料库'; this.feedSection = ''; this.discoveryCompact = false; this.hydrateOpenedListCovers().catch(() => {}); },
            onScroll: (offset: number) => {} })
        }
          .width('100%').height('100%')
          .linearGradientBlur(28, { fractionStops: this.topBlurStops(this.statusInset + 96), direction: GradientDirection.Bottom })
        Column()
          .width('100%').height(this.statusInset + 96)
          .linearGradient({
            direction: GradientDirection.Bottom,
            colors: this.stageLight()
              ? [['#D8EEF1F6', 0.0], ['#64EEF1F6', 0.56], ['#00EEF1F6', 1.0]]
              : [['#C80D0F14', 0.0], ['#5E0D0F14', 0.56], ['#000D0F14', 1.0]]
          })
          .hitTestBehavior(HitTestMode.None)
        PageHeader({ title: this.feedSectionTitle(), subtitle: this.feedSectionSubtitle(), wide: this.wide,
          topInset: this.statusInset, backLabel: '返回首页', onBack: () => this.closeFeedSection() })
          .position({ x: 0, y: 0 })
      }.width('100%').height('100%').clip(false)
        .opacity(this.feedReveal)
        .translate({ x: (1 - this.feedReveal) * 36 })
        .hitTestBehavior(HitTestMode.Default).id('feed-overlay')
    }
  }
  private headerSubtitle(): string {
    if (this.tab === '资料库') return `${this.playlists.length} 个歌单`;
    return '';
  }
  private primaryTitle(): string {
    if (this.tab === '发现') return 'LxMine';
    if (this.tab === '随心听') return '随心听';
    if (this.tab === '资料库') return '曲库';
    return '设置';
  }
  /** 二级及以下页面统一交给 PageHeader；根 Navigation 标题区不再为每种页面各拼一套头部。 */
  private secondaryHeader(): boolean {
    return !!this.openedPlaylist || this.downloadsOpen || this.settingsPanel !== 'main' || this.sourcesOpen || (this.tab === '发现' && this.searchOpen);
  }
  private secondaryTitle(): string {
    if (this.openedPlaylist) return this.openedPlaylist.name;
    if (this.downloadsOpen) return '下载';
    if (this.sourcesOpen) return '音源';
    if (this.settingsPanel === 'accounts' || this.settingsPanel === 'huawei') return '音乐平台账号';
    if (this.settingsPanel === 'playback') return '播放与音效';
    if (this.settingsPanel === 'appearance') return '外观与背景';
    if (this.settingsPanel === 'lyrics') return '歌词设置';
    if (this.settingsPanel === 'developer') return '关于 LxMine';
    if (this.settingsPanel === 'general') return '通用与交互';
    if (this.settingsPanel === 'shortcuts') return '快捷键管理';
    if (this.settingsPanel === 'sync') return '局域网同步';
    if (this.settingsPanel === 'car') return 'HiCar';
    if (this.tab === '发现' && this.searchOpen) return this.openedEntity?.name ?? '搜索';
    return 'LxMine';
  }
  private secondarySubtitle(): string {
    if (this.openedPlaylist) return this.openedFeedLoading && !(this.openedPlaylist.songs?.length) ? '' : `${this.openedPlaylist.songs?.length ?? 0} 首歌曲`;
    if (this.downloadsOpen) return this.downloadItems.length ? `${this.downloadItems.length} 个下载` : '';
    if (this.sourcesOpen) return `${this.sources.length} 个音源`;
    if (this.tab === '发现' && this.searchOpen && this.openedEntity) return this.entitySongs.length ? `${this.entitySongs.length} 首歌曲` : (this.loading ? '正在读取…' : '');
    if (this.tab === '发现' && this.searchOpen && !this.openedEntity) return '公共音乐检索';
    return '';
  }
  private secondaryBackLabel(): string {
    if (this.downloadsOpen) return this.downloadsReturnTab === '设置' ? '返回设置' : '返回曲库';
    if (this.sourcesOpen || this.settingsPanel !== 'main') return '返回设置';
    if (this.tab === '发现' && this.searchOpen) return this.openedEntity ? '返回搜索' : (this.searchReturnToPlayer ? '返回播放' : '返回首页');
    if (this.openedPlaylist && this.playlistReturnToPlayer) return '返回播放';
    return '返回';
  }
  private secondaryBack(): () => void {
    if (this.downloadsOpen) return () => this.closeDownloads();
    if (this.sourcesOpen) return () => this.closeSources();
    if (this.settingsPanel !== 'main') return () => this.openSettingsPanel('main');
    if (this.tab === '发现' && this.searchOpen) return () => { if (this.openedEntity) this.openedEntity = null; else this.closeSearch(); };
    if (this.openedPlaylist) return () => this.closeOpenedPlaylist();
    return () => {};
  }
  private pcWideHome(): boolean {
    return isHarmonyPc() && this.viewportWidth >= 760 && this.viewportWidth / Math.max(1, this.viewportHeight) >= 0.87;
  }
  private pcInlineSearch(): boolean {
    return this.tab === '发现' && !this.searchOpen && this.pcWideHome();
  }
  private headerHeight(): number {
    if (this.pcInlineSearch()) return 76 + this.statusInset;
    return (this.tab === '发现' && !this.compactHeader() ? (this.searchOpen ? 180 : 138) : 82) + this.statusInset;
  }
  private homeContentTop(): number {
    if (isHarmonyPc()) return (this.pcWideHome() ? 76 : 118) + this.statusInset;
    return 138 + this.statusInset;
  }
  private homeHasBanner(): boolean {
    const feed = this.homeFeed;
    if (!feed) return false;
    return Boolean(feed.daily || (feed.bannerCharts && feed.bannerCharts.length > 0) || (feed.charts && feed.charts.length > 0));
  }
  private homeChipsStickyVisualTop(): number {
    return this.statusInset + 74;
  }
  private homeChipsSlotRestVisualTop(): number {
    return this.homeContentTop() + 12 + (this.homeHasBanner() ? (isHarmonyPc() ? 248 + 44 : 238 + 24) : 0);
  }
  private homeChipsStickyHostY(): number {
    return this.homeChipsStickyVisualTop() - HOME_CHIPS_VERTICAL_PAD;
  }
  private homeChipsSlotRestHostY(): number {
    return this.homeChipsSlotRestVisualTop() - HOME_CHIPS_VERTICAL_PAD;
  }
  private searchPad(): number {
    if (this.pcInlineSearch()) return this.viewportWidth <= 1120 ? 26 : 40;
    return this.wide ? 32 : 20;
  }
  private searchBarWidth(): number { return this.pcInlineSearch() ? 340 : Math.max(160, this.viewportWidth - this.searchPad() * 2); }
  private searchBarY(): number { return this.statusInset + (this.pcInlineSearch() ? 6 : 64); }
  private searchBallX(): number { return this.viewportWidth - this.searchPad() - 38; }
  private searchBallY(): number { return this.statusInset + 6; }
  private searchEntryX(): number {
    const start = this.pcInlineSearch() ? this.viewportWidth - this.searchPad() - this.searchBarWidth() : this.searchPad();
    return start + (this.searchBallX() - start) * this.searchMorph;
  }
  private searchEntryY(): number { return this.searchBarY() + (this.searchBallY() - this.searchBarY()) * this.searchMorph; }
  private searchEntryWidth(): number { return this.searchBarWidth() + (38 - this.searchBarWidth()) * this.searchMorph; }
  private searchEntryHeight(): number { return 38; }
  private searchEntryFade(): number { return Math.max(0, 1 - this.searchMorph * 2.2); }
  @LocalBuilder private header() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column()
        .width('100%').height(this.headerHeight() + 26)
        .linearGradient({
          direction: GradientDirection.Bottom,
          colors: this.stageLight()
            ? [['#D8EEF1F6', 0.0], ['#64EEF1F6', 0.56], ['#00EEF1F6', 1.0]]
            : [['#C80D0F14', 0.0], ['#5E0D0F14', 0.56], ['#000D0F14', 1.0]]
        })
        .hitTestBehavior(HitTestMode.None)
      if (this.secondaryHeader()) {
        Column({ space: 12 }) {
          PageHeader({ title: this.secondaryTitle(), subtitle: this.secondarySubtitle(), wide: this.wide,
            topInset: this.statusInset, backLabel: this.secondaryBackLabel(), onBack: this.secondaryBack() })
          if (this.tab === '发现' && this.searchOpen) {
            // 搜索胶囊由 homeSearchEntry 单独绘制；这里保留 38vp 占位与下方平台/类型胶囊。
            Row().width('100%').height(38)
            Row({ space: 8 }) {
              Row({ space: 6 }) {
                Text('平台').fontSize(12).fontColor(MUTED)
                Stack({ alignContent: Alignment.Center }) {
                  if (this.boostImmersive) {
                    HdsExquisiteCapsule({ pillWidth: 0, pillHeight: 36 })
                  }
                  Select(this.activeSearchPlatforms().map((platform: PlatformOption) => { return { value: platform.label } as SelectOption; }))
                    .value(platformName(this.platform)).selected(Math.max(0, this.activeSearchPlatforms().findIndex((p: PlatformOption) => p.id === this.platform))).width('100%').height(36)
                    .font({ size: 13 }).backgroundColor(Color.Transparent).systemMaterial(this.boostImmersive ? uiMaterial.Material.empty : musicMaterial()).menuSystemMaterial(musicMenuMaterial()).onSelect((index: number) => {
                      const opts = this.activeSearchPlatforms();
                      if (index < 0 || index >= opts.length) return;
                      this.platform = opts[index].id; this.searchToken++; this.loading = false; this.results = []; this.entities = []; this.openedEntity = null; this.hasMore = false;
                      if (this.keyword.trim()) this.search();
                    })
                }.layoutWeight(1).height(36).clip(false)
              }.layoutWeight(1).alignItems(VerticalAlign.Center)
              Row({ space: 6 }) {
                Text('类型').fontSize(12).fontColor(MUTED)
                Stack({ alignContent: Alignment.Center }) {
                  if (this.boostImmersive) {
                    HdsExquisiteCapsule({ pillWidth: 0, pillHeight: 36 })
                  }
                  Select(SEARCH_KINDS.map((value: string) => { return { value } as SelectOption; }))
                    .selected(SEARCH_KIND_IDS.indexOf(this.searchKind)).value(SEARCH_KINDS[SEARCH_KIND_IDS.indexOf(this.searchKind)]).width('100%').height(36)
                    .font({ size: 13 }).backgroundColor(Color.Transparent).systemMaterial(this.boostImmersive ? uiMaterial.Material.empty : musicMaterial()).menuSystemMaterial(musicMenuMaterial()).onSelect((index: number) => {
                      this.searchKind = SEARCH_KIND_IDS[index]; this.searchToken++; this.loading = false; this.results = []; this.entities = []; this.hasMore = false;
                      if (this.keyword.trim()) this.search();
                    })
                }.layoutWeight(1).height(36).clip(false)
              }.layoutWeight(1).alignItems(VerticalAlign.Center)
            }.width('100%').height(36).padding({ left: this.wide ? 34 : 22, right: this.wide ? 34 : 22 })
          }
        }.width('100%').transition(TransitionEffect.OPACITY.animation({ duration: 200, curve: Curve.EaseOut }))
      } else {
        Column({ space: 12 }) {
          Row({ space: 12 }) {
            Column({ space: 3 }) {
              Text(this.primaryTitle()).fontSize(28).fontWeight(FontWeight.Bold).fontColor(TEXT).maxLines(1)
                // 双击左上角 LxMine 标题 = 刷新首页信息（开启设置开关时同步重算推荐算法）。
                .gesture(TapGesture({ count: 2 }).onAction(() => {
                  if (this.tab === '发现') {
                    this.pendingHomeFeed = null; clearTimeout(this.homeFeedApplyTimer);
                    this.homeFeed = null;
                    this.homeChipsOffset.scrollOffset = 0;
                    this.homeChipsDocked = false;
                    this.discoveryCompact = false;
                    this.searchMorph = this.viewportHeight < 500 ? 1 : 0;
                    this.refreshHomeFeed(true, this.refreshAlgoDoubleTap).catch(() => {});
                  }
                }))
              if (this.headerSubtitle()) { Text(this.headerSubtitle()).fontSize(12).fontColor(MUTED) }
            }.alignItems(HorizontalAlign.Start).layoutWeight(1).margin({ top: 2 })
            if (this.tab === '资料库') {
              // 搜索球由 floatingPageSearchOverlay 单节点一镜到底承载（与首页 homeSearchEntry 同源），此处预留 38vp 槽位。
              Row({ space: 8 }) {
                Row().width(38).height(38)
                Stack() {
                  MaterialIcon({ icon: $r('app.media.refresh'), label: '曲库布局与 DIY', diameter: 38, action: () => { this.libraryLayoutMenuOpen = true; } })
                }.bindMenu(this.libraryLayoutMenuOpen, this.libraryLayoutMenu, {
                  onDisappear: () => { this.libraryLayoutMenuOpen = false; },
                  systemMaterial: musicMenuMaterial()
                })
                MaterialIcon({ icon: $r('app.media.ic_download'), label: '下载管理', diameter: 38, action: () => this.openDownloads('资料库') })
                MaterialIcon({ icon: $r('app.media.ic_import'), label: '导入歌单', diameter: 38, action: () => this.openSheet('导入歌单') })
                MaterialIcon({ icon: $r('app.media.ic_plus'), label: '新建歌单', diameter: 38, action: () => this.openSheet('新建歌单') })
              }.alignItems(VerticalAlign.Top)
                .opacity(Math.max(0, 1 - this.pageFloatExpand * 2.2))
                .enabled(this.pageFloatExpand < 0.1)
                .animation({ curve: curves.springMotion(0.36, 0.86) })
            }
          }.width('100%').alignItems(VerticalAlign.Top)
        }.width('100%').padding({ left: this.searchPad(), right: this.searchPad(), top: this.statusInset + 6, bottom: 12 })
          .transition(TransitionEffect.OPACITY.animation({ duration: 200, curve: Curve.EaseOut }))
      }
      if (this.secondaryHeader() && this.openedPlaylist?.kind === 'local') {
        // 本地音乐页顶栏右上角动作；搜索球由 floatingPageSearchOverlay 单节点一镜到底承载。
        Row({ space: 8 }) {
          MaterialIcon({ icon: $r('app.media.ic_sparkle'), label: isHarmonyPc() ? '智能识别电脑里的音频' : '智能识别手机里的音频', diameter: 38, raw: true, tint: false,
            disabled: this.localMusicBusy, action: () => { this.scanLocalMusic(); } })
          MaterialIcon({ icon: $r('app.media.ic_import'), label: '导入本地音频', diameter: 38,
            disabled: this.localMusicBusy, action: () => { this.importLocalAudio(); } })
          Row().width(38).height(38)
        }.position({ x: this.viewportWidth - (this.wide ? 32 : 20) - 130, y: this.statusInset + 6 })
          .opacity(Math.max(0, 1 - this.pageFloatExpand * 2.2))
          .enabled(this.pageFloatExpand < 0.1)
          .animation({ curve: curves.springMotion(0.36, 0.86) })
      }
    }.width('100%').height(this.headerHeight())
  }
  @LocalBuilder private searchShapeContent() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.boostImmersive) {
        HdsExquisiteCapsule({ pillWidth: this.searchEntryWidth(), pillHeight: this.searchEntryHeight() })
      }
      Row({ space: 8 * (1 - this.searchMorph) }) {
        Image($r('app.media.ic_search')).width(18).height(18).opacity(0.72)
        if (this.searchOpen) {
          TextInput({ text: this.keyword, placeholder: '歌曲、歌手、歌词' }).layoutWeight(1).height(38).fontSize(15).fontColor(TEXT).placeholderColor(MUTED)
            .backgroundColor(Color.Transparent).borderRadius(0).padding(0).id('search-page-input')
            .onChange((value: string) => { this.keyword = value; }).onSubmit(() => { this.search(); })
          Text('搜索').fontSize(13).fontColor(TEXT).onClick(() => { this.search(); })
        } else if (this.searchMorph < 0.5) {
          Text('歌曲、歌手、歌词').fontSize(15).fontColor(MUTED).layoutWeight(1).opacity(this.searchEntryFade())
          if (!this.pcInlineSearch()) { Text('搜索').fontSize(13).fontColor(MUTED).opacity(this.searchEntryFade()) }
        }
      }
        .width('100%').height('100%')
        .padding({ left: 14 - 4 * this.searchMorph, right: 14 - 4 * this.searchMorph })
        .borderRadius(19).backgroundColor(Color.Transparent)
        .systemMaterial(this.boostImmersive ? uiMaterial.Material.empty : musicMaterial()).clip(true)
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down) this.searchPressed = true;
          else if (event.type === TouchType.Up || event.type === TouchType.Cancel) this.searchPressed = false;
        })
        .onClick(() => this.openSearch())
    }
      .width('100%').height('100%').clip(false)
      .scale({
        x: this.searchPressed ? (this.boostImmersive ? EXQUISITE_PRESS_SCALE : MATERIAL_PRESS_SCALE) : 1,
        y: this.searchPressed ? (this.boostImmersive ? EXQUISITE_PRESS_SCALE : MATERIAL_PRESS_SCALE) : 1
      })
      .animation({ curve: this.boostImmersive ? curves.springMotion(0.30, 0.72) : curves.springMotion(0.36, 0.9) })
  }
  @LocalBuilder private searchTitle() {
    Stack({ alignContent: Alignment.TopStart }) {
      Stack() { this.searchShapeContent() }
        .width(this.searchEntryWidth()).height(this.searchEntryHeight())
        .position({ x: this.searchEntryX(), y: this.searchEntryY() })
        .animation({ curve: curves.springMotion(0.44, 0.83) })
        .id('search-morph-node')
    }.width('100%').height(this.homeEntryHeight()).hitTestBehavior(HitTestMode.Transparent)
  }
  // Keep the native material title host alive at one size throughout the morph.
  // Resizing Navigation.title together with its child recreates the title and snaps the capsule.
  private homeEntryHeight(): number { return this.statusInset + 230; }
  @LocalBuilder private homeSearchEntry() {
    // One material node is the whole search affordance: the bar's right edge is
    // pinned and the left edge travels right/up, so the bar becomes the ball.
    Navigation() { Column() {} }
      .title({ builder: this.searchTitle, height: this.homeEntryHeight() }, { barStyle: BarStyle.STACK, backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE })
      .titleMode(NavigationTitleMode.Mini).hideBackButton(true).hideToolBar(true).mode(NavigationMode.Stack)
      .width('100%').height(this.homeEntryHeight()).backgroundColor(Color.Transparent).clip(false)
      .position({ x: 0, y: 0 }).hitTestBehavior(HitTestMode.Transparent)
      .opacity(Math.max(0, 1 - this.feedDim()))
      .id('home-search-entry')
  }

  private pageFloatInLibrary(): boolean {
    return this.tab === '资料库' && !this.openedPlaylist && !this.downloadsOpen && !this.sourcesOpen;
  }
  private pageFloatVisible(): boolean {
    return !this.showPlayer && !this.feedSection && (this.pageFloatInLibrary() || this.openedPlaylist !== null);
  }
  private pageFloatBallX(): number {
    const pad = this.wide ? 32 : 20;
    const rightOffset = this.pageFloatInLibrary() ? (5 * 38 + 4 * 8) : 38;
    return Math.max(pad, this.viewportWidth - pad - rightOffset);
  }
  private pageFloatX(): number {
    const pad = this.wide ? 32 : 20;
    const ballX = this.pageFloatBallX();
    return ballX + (pad - ballX) * this.pageFloatExpand;
  }
  private pageFloatY(): number {
    return this.statusInset + 6;
  }
  private pageFloatWidth(): number {
    const pad = this.wide ? 32 : 20;
    const fullW = Math.max(200, this.viewportWidth - pad * 2);
    return 38 + (fullW - 38) * this.pageFloatExpand;
  }
  private pageFloatHeight(): number {
    return 38;
  }

  @LocalBuilder private pageFloatShapeContent() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.boostImmersive) {
        HdsExquisiteCapsule({ pillWidth: this.pageFloatWidth(), pillHeight: this.pageFloatHeight() })
      }
      Row({ space: 8 * this.pageFloatExpand }) {
        Image($r('app.media.ic_search')).width(18).height(18).opacity(0.78)
        if (this.pageFloatExpand > 0.35) {
          TextInput({
            text: this.pageFloatInLibrary() ? this.libraryQuery : this.listQuery,
            placeholder: this.pageFloatInLibrary() ? '搜索当前曲库歌单或歌曲' : '搜索本列表歌曲、歌手或专辑'
          })
            .layoutWeight(1)
            .height(this.pageFloatHeight())
            .fontSize(14)
            .fontColor(TEXT)
            .placeholderColor(MUTED)
            .backgroundColor(Color.Transparent)
            .borderRadius(0)
            .padding(0)
            .defaultFocus(true)
            .onChange((val: string) => {
              if (this.pageFloatInLibrary()) this.libraryQuery = val;
              else this.listQuery = val;
            })
          if ((this.pageFloatInLibrary() ? this.libraryQuery : this.listQuery).length > 0) {
            Text('清空')
              .fontSize(12)
              .fontColor(MUTED)
              .padding({ left: 4, right: 4, top: 6, bottom: 6 })
              .onClick(() => {
                if (this.pageFloatInLibrary()) this.libraryQuery = '';
                else this.listQuery = '';
              })
          }
          Text('取消')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(ACCENT)
            .padding({ left: 4, right: 4, top: 6, bottom: 6 })
            .onClick(() => this.closePageFloatSearch())
        }
      }
        .width('100%')
        .height('100%')
        .padding({ left: 10 + 4 * this.pageFloatExpand, right: 10 + 4 * this.pageFloatExpand })
        .borderRadius(this.pageFloatHeight() / 2)
        .backgroundColor(Color.Transparent)
        .systemMaterial(this.boostImmersive ? uiMaterial.Material.empty : musicMaterial())
        .clip(true)
        .onClick(() => {
          if (this.pageFloatExpand < 0.2) {
            if (this.pageFloatInLibrary()) this.toggleLibraryFloatSearch();
            else this.toggleListFloatSearch();
          }
        })
    }.width('100%').height('100%').clip(false)
  }

  @LocalBuilder private pageFloatTitle() {
    Stack({ alignContent: Alignment.TopStart }) {
      Stack() { this.pageFloatShapeContent() }
        .width(this.pageFloatWidth())
        .height(this.pageFloatHeight())
        .position({ x: this.pageFloatX(), y: this.pageFloatY() })
        .animation({ curve: curves.springMotion(0.44, 0.83) })
        .id('page-float-search-node')
    }.width('100%').height(this.statusInset + 84).hitTestBehavior(HitTestMode.Transparent)
  }

  /** 曲库 / 歌单 / 本地音乐顶部搜索球 ↔ 搜索胶囊（与首页 homeSearchEntry 100% 同源单节点一镜到底）。 */
  @LocalBuilder private floatingPageSearchOverlay() {
    Navigation() { Column() {} }
      .title({ builder: this.pageFloatTitle, height: this.statusInset + 84 }, { barStyle: BarStyle.STACK, backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE })
      .titleMode(NavigationTitleMode.Mini).hideBackButton(true).hideToolBar(true).mode(NavigationMode.Stack)
      .width('100%').height(this.statusInset + 84).backgroundColor(Color.Transparent).clip(false)
      .position({ x: 0, y: 0 }).hitTestBehavior(HitTestMode.Transparent)
      .opacity(Math.max(0, 1 - Math.max(this.playerReveal, this.feedDim())))
  }

  @Builder private discover() {
    Column({ space: 14 }) {
      if (!this.searchOpen) {
        MineHome({ song: this.selected, wide: this.wide, pcRowWidth: isHarmonyPc() ? this.viewportWidth : 0, pcRowHeight: isHarmonyPc() ? this.viewportHeight : 0, sourceCount: this.sources.length, scroller: this.homeScroller, contentTop: this.homeContentTop(),
          platform:this.homePlatform,
          onEdge: (edge: Edge) => { this.homeAtBottom = edge === Edge.Bottom; this.scheduleHomeChipAnchorUpdate(24); },
          onVisibleRange: (start: number, end: number) => { this.homeVisibleStart = start; this.homeVisibleEnd = end; },
          feed: this.homeFeed, onOpenFeed: (playlist: FeedPlaylist) => { let offset = 0; try { offset = this.homeScroller.currentOffset().yOffset; } catch (_) {} this.openFeedPlaylist(playlist, false, -1, offset).catch(() => {}); },
          onPlayBanner: (playlist: FeedPlaylist) => this.playFeedFromHome(playlist),
          onPlayFeedSong: (song: Song, queue: Song[]) => { this.playSong(song, queue.length ? queue : [song], 0, true, false, false, true); },
          onPlaySongs: (songs: Song[]) => { if (songs.length) this.playSong(songs[0], songs); },
          statusInset: this.statusInset, bottomInset: this.bottomInset,
          likedSignature: this.likedSignature(),
          likedSong: (song: Song) => this.liked(song), onLikeSong: (song: Song) => this.like(song),
          onAddToPlaylist: (song: Song) => this.addToPlaylist(song), onDownloadSong: (song: Song) => this.downloadSong(song),
          onPlayNextSong: (song: Song) => this.playNext(song),
          onDislikeSong: (song: Song) => this.dislikeSong(song, false),
          onBlockArtistSong: (song: Song) => this.requestBlockArtistForSong(song, false),
          onBatchCollectSongs: (songs: Song[]) => this.openBatchCollectPicker(songs, '批量收藏 · 新歌速递'),
          onBatchDownloadSongs: (songs: Song[]) => this.openBatchDownloadPicker(songs),
          hiddenSectionsJson: this.hiddenHomeSectionsJson,
          activeFeedId: this.openedFeedSourceId,
          playing: this.playing, selectedKey: this.selected ? songKey(this.selected) : '',
          activePlaylistId: this.openedPlaylist?.id ?? '',
          onMore: (section: string, x: number, y: number, size: number) => this.openFeedSection(section, x, y, size),
          onSearch: () => this.openSearch(), onSources: () => { this.navigateTab('设置'); },
          onPlayer: () => { this.showPlayer = true; }, onOpen: (playlist: MusicPlaylist) => { this.libraryRestoreOffset = 0; this.rememberPlaylistContext(); this.openedPlaylist = playlist; this.tab = '资料库'; this.discoveryCompact = false; this.hydrateOpenedListCovers().catch(() => {}); },
          onScroll: (offset: number, moving?: boolean) => this.homeScroll(offset, moving !== false) })
      } else if (this.openedEntity) {
        Column() {
          this.songList({ songs: this.arrangedSongs(this.entitySongs), playQueue: this.arrangedSongs(this.entitySongs, false), scroller: this.searchScroller })
        }
          .width('100%').height('100%')
          .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ x: 36 })).animation({ curve: curves.springMotion(0.36, 0.94) }))
      } else if (this.entities.length) {
        CatalogueResults({ onScroll: (offset: number) => this.homeScroll(offset), items: this.entities, scroller: this.searchScroller, contentTop: this.headerHeight(), loading: this.loading, hasMore: this.hasMore,
          onOpen: (item: CatalogueEntity) => { this.openEntity(item); }, onDownload: (item: CatalogueEntity) => { if (item.song) this.downloadSong(item.song); }, onMore: () => { this.search(true); } })
          .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ x: 24 })).animation({ curve: curves.springMotion(0.38, 0.9) }))
      } else if (this.results.length) {
        Column() {
          this.songList({ songs: this.arrangedSongs(this.results), scroller: this.searchScroller, fromSearch: true })
        }
          .width('100%').height('100%')
          .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ x: 24 })).animation({ curve: curves.springMotion(0.38, 0.9) }))
      } else if (this.loading) {
        Column() {
          LoadingProgress().width(32).height(32).color(ACCENT)
        }.width('100%').height('100%').padding({ top: this.headerHeight() }).justifyContent(FlexAlign.Center)
          .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }))
      } else {
        Column({ space: 14 }) {
          if (this.searchHistory.length) {
            Row({ space: 4 }) {
              Text('搜索历史').fontSize(14).fontColor(TEXT).fontWeight(FontWeight.Medium).layoutWeight(1)
              if (this.searchHistoryManage) {
                Button(this.searchHistorySelected.length === this.searchHistory.length ? '取消全选' : '全选', { type: ButtonType.Normal })
                  .attributeModifier(musicButtonPress).fontSize(12).fontColor(MUTED).height(28).padding({ left: 8, right: 8 })
                  .backgroundColor(Color.Transparent).stateEffect(false)
                  .onClick(() => {
                    this.searchHistorySelected = this.searchHistorySelected.length === this.searchHistory.length ? [] : this.searchHistory.slice();
                  })
                Button(this.searchHistorySelected.length ? `删除所选（${this.searchHistorySelected.length}）` : '删除所选', { type: ButtonType.Normal })
                  .attributeModifier(musicButtonPress).fontSize(12).fontColor('#FF6B7A').height(28).padding({ left: 8, right: 8 })
                  .backgroundColor(Color.Transparent).stateEffect(false)
                  .opacity(this.searchHistorySelected.length ? 1 : 0.4)
                  .enabled(this.searchHistorySelected.length > 0)
                  .onClick(() => {
                    const n = this.searchHistorySelected.length;
                    this.removeSearchHistory(this.searchHistorySelected.slice());
                    this.notify(`已删除 ${n} 条搜索记录`, 1400);
                  })
                Button('清空', { type: ButtonType.Normal })
                  .attributeModifier(musicButtonPress).fontSize(12).fontColor('#FF6B7A').height(28).padding({ left: 8, right: 8 })
                  .backgroundColor(Color.Transparent).stateEffect(false)
                  .onClick(() => {
                    this.removeSearchHistory(this.searchHistory.slice());
                    this.notify('已清空搜索记录', 1400);
                  })
                Button('完成', { type: ButtonType.Normal })
                  .attributeModifier(musicButtonPress).fontSize(12).fontColor(ACCENT).fontWeight(FontWeight.Medium).height(28).padding({ left: 8, right: 8 })
                  .backgroundColor(Color.Transparent).stateEffect(false)
                  .onClick(() => this.setSearchHistoryManage(false))
              } else {
                Button('管理', { type: ButtonType.Normal })
                  .attributeModifier(musicButtonPress).fontSize(12).fontColor(MUTED).height(28).padding({ left: 8, right: 8 })
                  .backgroundColor(Color.Transparent).stateEffect(false)
                  .onClick(() => this.setSearchHistoryManage(true))
              }
            }.width('100%').alignItems(VerticalAlign.Center)
            Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(10), cross: LengthMetrics.vp(10) } }) {
              ForEach(this.searchHistory, (word: string) => {
                Button({ type: ButtonType.Normal }) {
                  Row({ space: 6 }) {
                    Text(word).fontSize(13)
                      .fontColor(this.searchHistoryManage && this.searchHistorySelected.includes(word) ? ON_ACCENT : MUTED)
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    if (this.searchHistoryManage) {
                      Text('×').fontSize(14).fontWeight(FontWeight.Medium)
                        .fontColor(this.searchHistorySelected.includes(word) ? ON_ACCENT : MUTED)
                        .width(18).height(18).textAlign(TextAlign.Center).borderRadius(9)
                        .backgroundColor($r('app.color.card_surface'))
                        .accessibilityText(`删除搜索记录：${word}`)
                        .transition(TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.4, y: 0.4 })).animation({ curve: curves.springMotion(0.34, 0.8) }))
                        .onClick(() => this.removeSearchHistory([word]))
                    }
                  }
                }
                .height(36).padding({ left: 14, right: this.searchHistoryManage ? 9 : 14 })
                .backgroundColor(this.searchHistoryManage && this.searchHistorySelected.includes(word) ? ACCENT : $r('app.color.card_surface'))
                .borderRadius(18)
                .attributeModifier(musicButtonPress)
                .transition(TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.7, y: 0.7 })).animation({ curve: curves.springMotion(0.36, 0.86) }))
                .onClick(() => {
                  if (this.searchHistoryManage) this.toggleSearchHistorySelected(word);
                  else this.suggestSearch(word);
                })
                .gesture(LongPressGesture({ repeat: false }).onAction(() => {
                  if (!this.searchHistoryManage) this.setSearchHistoryManage(true, [word]);
                }))
                .bindContextMenu(this.searchHistoryContextMenu(word), ResponseType.RightClick)
              }, (word: string) => word)
            }.width('100%')
          }
          Text('推荐搜索').fontSize(14).fontColor(TEXT).fontWeight(FontWeight.Medium)
          Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(10), cross: LengthMetrics.vp(10) } }) {
            ForEach(this.searchSuggestions, (word: string) => {
              Button(word, { type: ButtonType.Normal }).attributeModifier(musicButtonPress).fontSize(13).fontColor(TEXT).height(36).padding({ left: 14, right: 14 })
                .backgroundColor($r('app.color.card_surface')).borderRadius(18).stateEffect(false).onClick(() => this.suggestSearch(word))
            }, (word: string) => word)
          }.width('100%')
        }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: this.headerHeight() + 16, bottom: 92 + this.bottomInset })
          .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ x: 24 })).animation({ curve: curves.springMotion(0.38, 0.9) }))
      }
    }.width('100%').height('100%')
  }
  @Builder private searchHistoryContextMenu(word: string) {
    Menu() {
      MenuItem({ content: '删除此记录' }).onClick(() => this.removeSearchHistory([word]))
      MenuItem({ content: '批量管理' }).onClick(() => this.setSearchHistoryManage(true, [word]))
      MenuItem({ content: '清空全部' }).onClick(() => {
        this.removeSearchHistory(this.searchHistory.slice());
        this.notify('已清空搜索记录', 1400);
      })
    }
  }
  @Builder private library() {
    if (this.openedPlaylist) {
      if (this.openedPlaylist.kind === 'local') {
        LocalMusicView({ songs: this.arrangedSongs(this.localTracks), wide: this.wide, contentTop: this.headerHeight(),
          searchOpen: this.listSearchOpen, searchQuery: this.listQuery,
          selectedKey: this.selected ? songKey(this.selected) : '',
          likedSignature: this.likedSignature(),
          scroller: this.localScroller, likedSong: (song: Song) => this.liked(song),
          onPlay: (song: Song) => this.playSong(song, this.arrangedSongs(this.localTracks, false)),
          onPlayNext: (song: Song) => this.playNext(song),
          onLike: (song: Song) => this.like(song), onMore: (song: Song) => this.addToPlaylist(song),
          onRemove: (song: Song) => this.removeLocalSong(song),
          onClearAll: () => this.clearLocalMusicConfirm(),
          onBatchCollect: (songs: Song[]) => this.openBatchCollectPicker(songs, '批量收藏 · 本地音乐'),
          onPlayAll: () => { const list = this.arrangedSongs(this.localTracks, false); if (list.length) this.playSong(list[0], list); },
          onSort: (mode: string) => { this.listSortMode = mode; },
          onManualSort: () => this.openManualOrder(),
          onSearchChange: (value: string) => { this.listQuery = value; },
          onSearchClose: () => { this.listSearchOpen = false; this.listQuery = ''; },
          onScroll: (offset: number) => this.homeScroll(offset) })
          .padding({ left: this.wide ? 32 : 20, right: this.wide ? 32 : 20 })
          .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ x: 36 })).animation({ curve: curves.springMotion(0.36, 0.94) }))
      } else {
        Column() {
          if (this.openedFeedLoading && !this.openedPlaylist.songs?.length) {
            Column({ space: 12 }) {
              LoadingProgress().width(34).height(34).color(ACCENT)
              Text('正在载入歌单…').fontSize(13).fontColor(MUTED)
            }.width('100%').height('100%').justifyContent(FlexAlign.Center)
          }
          else if (this.openedPlaylist.songs?.length) {
            this.songList({
              songs: this.arrangedSongs(this.openedPlaylist.songs),
              playQueue: this.arrangedSongs(this.openedPlaylist.songs, false),
              scroller: this.playlistScroller,
              preserveQueue: !!this.openedPlaylist.preserveQueue
            })
          }
          else {
            Column({ space: 14 }) {
              Text(this.openedPlaylist.kind === 'recent' ? '还没有最近播放记录' : (this.openedPlaylist.kind === 'lx' ? '从歌曲行内操作添加到此歌单' : '暂无歌曲')).fontSize(14).fontColor(MUTED)
              // 空歌单没有歌曲列表头（SongListTools），重命名与删除入口单独补在空态里。
              if (this.canDeleteOpenedPlaylist()) {
                Row({ space: 16 }) {
                  Button('重命名歌单').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL).fontSize(13).fontColor(ACCENT).backgroundColor(Color.Transparent)
                    .onClick(() => this.openSheet('重命名歌单'))
                  Button('删除歌单').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL).fontSize(13).fontColor(MUTED).backgroundColor(Color.Transparent)
                    .onClick(() => this.deleteOpenedPlaylist())
                }
              }
            }.width('100%').height('100%').justifyContent(FlexAlign.Center)
          }
        }.width('100%').height('100%').padding({ left: this.wide ? 32 : 20, right: this.wide ? 32 : 20 })
          .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ x: 36 })).animation({ curve: curves.springMotion(0.36, 0.94) }))
      }
    } else {
      LibraryView({ onScroll: (offset: number) => this.homeScroll(offset), playlists: this.displayPlaylistsForLibrary(), recentSongs: this.displayRecentSongs(), wide: this.wide, availableWidth: this.viewportWidth, mosaicSeed: this.libraryMosaicSeed, viewMode: this.libraryViewMode,
        platformTab: this.libraryPlatformTab,
        huaweiLoggedIn: this.huaweiStatus.loggedIn,
        huaweiStatusText: this.huaweiStatus.loggedIn ? `${this.huaweiStatus.displayName || '华为账号'} · ${this.huaweiStatus.membership?.planName || '已登录'}` : '',
        accountsStatus: this.accountsStatus,
        platformFavSongs: this.platformFavSongsForTab(this.libraryPlatformTab),
        platformRecSongs: this.platformRecSongsForTab(this.libraryPlatformTab),
        mergeFavorites: this.isMergedPlatformFavorites(),
        mergeRecent: this.isMergedPlatformRecent(),
        customOrderJson: this.libraryOrderJson, customShapesJson: this.libraryShapesJson, localCount: this.localTracks.length, localCover: (this.localTracks.find((s: Song) => s.coverUrl.length > 0)?.coverUrl) ?? '',
        searchQuery: this.libraryQuery, localTracks: this.localTracks, selectedKey: this.selected ? songKey(this.selected) : '', likedSignature: this.likedSignature(),
        likedSong: (song: Song) => this.liked(song),
        onPlaySong: (song: Song, queue: Song[]) => this.playSong(song, queue, 0, true, false, false, true),
        onPlayNextSong: (song: Song) => this.playNext(song),
        onLikeSong: (song: Song) => this.like(song),
        onMoreSong: (song: Song) => this.addToPlaylist(song),
        contentTop: this.headerHeight(), scroller: this.libraryScroller,
        onPinTop: (tileKey: string, allKeys: string[]) => this.pinLibraryTileTop(tileKey, allKeys),
        onAdjustShape: (tileKey: string, action: string, fallbackCode: string, maxCols: number) => this.adjustLibraryTileShape(tileKey, action, fallbackCode, maxCols),
        onOpenDiy: () => { this.libraryDiyOpen = true; },
        onToggleViewMode: () => this.setLibraryViewMode(this.libraryViewMode === 'list' ? 'mosaic' : 'list'),
        onSelectPlatformTab: (tab: string) => { this.libraryPlatformTab = tab; },
        onPlatformLogin: (platform: string) => {
          if (platform === 'hw') this.startHuaweiBrowserLoginAction().catch(() => {});
          else this.openAccountWebLoginSheet(platform);
        },
        onPlatformSync: (platform: string) => {
          if (platform === 'hw') this.syncHuaweiLibraryAction(false).catch(() => {});
          else this.syncPlatformAccountAction(platform).catch(() => {});
        },
        onPlatformCreatePlaylist: (platform: string) => {
          this.createPlaylistTargetPlatform = platform;
          this.openSheet('新建歌单');
        },
        onPlatformSettings: () => {
          if (this.libraryPlatformTab && this.libraryPlatformTab !== 'lm') {
            this.selectedAccountTab = this.libraryPlatformTab;
          }
          this.tab = '设置';
          this.settingsPanel = 'accounts';
        },
        onOpenPlatformVirtualList: (platform: string, kind: string) => {
          const songs = kind === 'fav' ? this.platformFavSongsForTab(platform) : this.platformRecSongsForTab(platform);
          const title = kind === 'fav' ? this.platformFavLabel(platform) : `${platformDisplayName(platform)} · 最近播放`;
          const id = platform === 'hw' ? (kind === 'fav' ? 'huawei-favorites' : 'huawei-recent') : `${platform}:${kind}`;
          this.resetListTools();
          try { this.libraryRestoreOffset = this.libraryScroller.currentOffset().yOffset; } catch (_) {}
          this.playlistReturnTab = '资料库'; this.playlistReturnFeed = ''; this.playlistReturnSearch = false;
          this.playlistScroller = new Scroller();
          this.openedPlaylist = { id, name: title, kind: kind === 'recent' ? 'recent' : 'lx', songs, songIds: songs.map((s: Song) => songKey(s)), createdAt: 0, updatedAt: Date.now() };
          this.discoveryCompact = false;
        },
        onOpen: (list: MusicPlaylist) => {
          this.resetListTools();
          try { this.libraryRestoreOffset = this.libraryScroller.currentOffset().yOffset; } catch (_) {}
          this.playlistReturnTab = '资料库'; this.playlistReturnFeed = ''; this.playlistReturnSearch = false;
          this.playlistScroller = new Scroller();
          let resolved: MusicPlaylist = list;
          if (list.kind === 'recent') {
            const rec = this.displayRecentSongs();
            resolved = { id: 'recent-local', name: '最近播放', kind: 'recent', songs: rec, songIds: rec.map((s: Song) => songKey(s)), createdAt: 0, updatedAt: Date.now() };
          } else {
            const rawPl = this.playlists.find((item: MusicPlaylist) => item.id === list.id);
            if (rawPl) {
              if (rawPl.isFavorite && this.isMergedPlatformFavorites()) {
                const favSongs = this.displayFavoriteSongs();
                resolved = { id: rawPl.id, name: rawPl.name, kind: rawPl.kind, songs: favSongs, songIds: favSongs.map((s: Song) => songKey(s)), pcTracks: rawPl.pcTracks, customCover: rawPl.customCover, createdAt: rawPl.createdAt, updatedAt: rawPl.updatedAt, isFavorite: true, warning: rawPl.warning, preserveQueue: rawPl.preserveQueue };
              } else {
                resolved = rawPl;
              }
            }
          }
          this.openedPlaylist = resolved; this.discoveryCompact = false;
          this.hydrateOpenedListCovers().catch(() => {});
          if (this.selected && resolved.songs?.length) {
            const activeKey = songKey(this.selected);
            const idx = resolved.songs.findIndex((item: Song) => songKey(item) === activeKey);
            if (idx >= 0) {
              setTimeout(() => { try { this.playlistScroller.scrollToIndex(idx + 1, idx < 25, ScrollAlign.CENTER); } catch (_) {} }, 160);
            }
          }
        }, onLocal: () => this.openLocalMusic(), onImport: () => this.openSheet('导入歌单'), onCreate: () => this.openSheet('新建歌单') })
        .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ x: -20 })).animation({ curve: curves.springMotion(0.36, 0.94) }))
    }
  }
  // 删除歌单只对「曲库里真实存在的自建/导入歌单」开放：
  // 推荐歌单、排行榜、每日三十首等在线列表也借用 kind: 'lx' 的外壳，但不在 this.playlists 里；
  // 我喜欢的、最近播放、本地音乐也一律不给删除入口。
  private canDeleteOpenedPlaylist(): boolean {
    const list = this.openedPlaylist;
    if (!list || list.isFavorite || list.kind !== 'lx') return false;
    return this.playlists.some((item: MusicPlaylist) => item.id === list.id);
  }
  private deleteOpenedPlaylist(): void {
    const list = this.openedPlaylist;
    if (!list || !this.canDeleteOpenedPlaylist()) return;
    this.getUIContext().showAlertDialog({ title: '删除歌单', message: `删除「${list.name}」？`, systemMaterial: musicMenuMaterial(),
      primaryButton: { value: '取消', action: () => {} }, secondaryButton: { value: '删除', action: () => { this.syncCloudPlaylistDeleteMutation(list.id); this.playlists = this.playlists.filter((item: MusicPlaylist) => item.id !== list.id); this.closeOpenedPlaylist(); this.save(); this.triggerAutoSync(); } } });
  }
  private navigateTab(tab: string): void {
    if (this.searchOpen) { this.searchToken++; this.loading = false; }
    this.searchReturnToPlayer = false; this.playlistReturnToPlayer = false; this.playlistReturnSearch = false;
    this.searchAddedPlaylistMap.clear();
    this.settingsPanel = 'main'; this.tab = tab; if (tab !== '随心听' && this.roamIpodMode) this.exitRoamIpodMode(); this.openedPlaylist = null; this.openedFeedSourceId = ''; this.downloadsOpen = false; this.sourcesOpen = false; this.sourcesClosing = false; this.sourcesVisited = false; this.searchOpen = false; this.librarySearchOpen = false; this.libraryQuery = ''; this.listSearchOpen = false; this.listQuery = ''; this.pageFloatExpand = 0; this.feedSection = ''; this.error = '';
    let homeOffset = 0;
    if (tab === '发现') {
      try { homeOffset = this.homeScroller.currentOffset().yOffset; } catch (_) { homeOffset = 0; }
      this.discoveryCompact = homeOffset > 56;
      this.homeChipsOffset.scrollOffset = homeOffset;
      this.homeChipsDocked = (this.homeChipsSlotRestVisualTop() - homeOffset) <= this.homeChipsStickyVisualTop() + 4;
      this.searchMorph = this.discoveryCompact || this.viewportHeight < 500 ? 1 : 0;
      this.maybeRefreshHomeLive();
    } else {
      this.discoveryCompact = false;
      this.searchMorph = this.viewportHeight < 500 ? 1 : 0;
    }
    this.lastScrollOffset = -1; this.scrollTravel = 0;
    this.dockPanLastY = 0; this.dockPanTravel = 0;
    this.dockCollapsed = false;
    if (tab === '随心听') {
      this.startRoamMode(false).catch(() => {});
    }
  }
  private async setLanKeepAlive(enabled: boolean): Promise<void> {
    if (enabled || !this.lanKeepAlive) return;
    try {
      const context = getContext(this) as common.UIAbilityContext;
      await backgroundTaskManager.stopBackgroundRunning(context);
      this.lanKeepAlive = false;
      console.info('[LanSync] legacy data-transfer task stopped');
    } catch (error) {
      console.info(`[LanSync] keepalive: ${(error as Error).message}`);
    }
  }
  private openSearch(): void {
    if (this.searchOpen && this.tab === '发现' && !this.openedPlaylist) return;
    this.resetListTools();
    this.searchReturnToPlayer = false;
    this.searchAddedPlaylistMap.clear();
    this.searchWasCompact = this.compactHeader();
    this.tab = '发现';
    this.openedPlaylist = null;
    this.downloadsOpen = false;
    this.feedSection = '';
    this.keyword = ''; this.submitted = ''; this.results = []; this.entities = []; this.openedEntity = null; this.loading = false; this.hasMore = false; this.page = 1;
    this.getUIContext().animateTo({ curve: curves.springMotion(0.46, 0.8) }, () => { this.searchOpen = true; this.discoveryCompact = false; this.searchMorph = 0; });
  }
  private closeSearch(): void {
    this.searchToken++;
    this.loading = false;
    this.searchHistoryManage = false;
    this.searchHistorySelected = [];
    const returnToPlayer = this.searchReturnToPlayer;
    this.searchReturnToPlayer = false;
    this.searchAddedPlaylistMap.clear();
    this.getUIContext().animateTo({ curve: curves.springMotion(0.46, 0.8) }, () => {
      this.searchOpen = false;
      this.discoveryCompact = false;
      this.homeChipsOffset.scrollOffset = 0;
      this.homeChipsDocked = false;
      this.searchMorph = this.viewportHeight < 500 ? 1 : 0;
    });
    if (returnToPlayer && this.selected) {
      this.showPlayer = true;
    }
  }
  private suggestSearch(word: string): void {
    this.keyword = word;
    this.search().catch((error: Error) => { this.error = error.message; });
  }
  private activeScroller(): Scroller {
    if (this.tab === '设置') return this.settingsScroller;
    if (this.tab === '随心听') return this.roamScroller;
    if (this.tab === '资料库') {
      if (this.openedPlaylist?.kind === 'local') return this.localScroller;
      if (this.openedPlaylist) return this.playlistScroller;
      return this.libraryScroller;
    }
    return this.homeScroller;
  }
  private homeListItemIds(): string[] {
    const ids: string[] = ['__top__'];
    const feed = this.homeFeed;
    if (!feed) {
      ids.push('__loading__');
      ids.push('__bottom__');
      return ids;
    }
    if (this.homeHasBanner()) ids.push('banner');
    if (this.hasVisibleHomeChips()) ids.push('__chips__');
    if (!this.hiddenHomeSections.includes('forYou') && (feed.forYou?.length ?? 0) > 0) ids.push('forYou');
    if (!this.hiddenHomeSections.includes('newSongs') && feed.newSongs.length > 0) ids.push('newSongs');
    for (const sec of (feed.sections ?? [])) {
      if (!this.hiddenHomeSections.includes(sec.id)) ids.push(sec.id);
    }
    if (feed.similar.length > 0) ids.push('similar');
    ids.push('__bottom__');
    return ids;
  }
  private homeScroll(offset: number, moving: boolean = true): void {
    const isHomeRoot = this.tab === '发现' && !this.searchOpen && !this.feedSection && !this.openedPlaylist;
    if (!isHomeRoot) return;
    // 首页置顶栏 1:1 跟随真实滚动偏移（含顶部下拉回弹的负偏移），绝不因阻尼/防抖/切头跳动或停滞。
    if (Math.abs(this.homeChipsOffset.scrollOffset - offset) >= 0.5) {
      this.homeChipsOffset.scrollOffset = offset;
    }
    if (moving) this.lastHomeScrollAt = Date.now();
    this.scheduleHomeChipAnchorUpdate(140);
    if (offset > this.maxScrollSeen + 2) { this.maxScrollSeen = offset; }
    if (offset < this.maxScrollSeen - 90) { this.homeAtBottom = false; }
    // 一栏/两栏完全由统一手指拖拽 PanGesture 驱动（与随心听严格一致：滑到底部松手回弹绝不误翻两栏）；
    // homeScroll 仅负责首页顶部搜索条 ↔ 右上角搜索圆球变形。
    const nextHeaderCompact = offset > 56 ? true : offset <= 4 ? false : this.discoveryCompact;
    if (nextHeaderCompact !== this.discoveryCompact) {
      this.getUIContext().animateTo({ curve: curves.springMotion(0.42, 0.9) }, () => {
        this.discoveryCompact = nextHeaderCompact;
        this.searchMorph = nextHeaderCompact || this.viewportHeight < 500 ? 1 : 0;
      });
    }
  }
  private scheduleHomeChipAnchorUpdate(delayMs: number = 140): void {
    clearTimeout(this.chipAnchorTimer);
    this.chipAnchorTimer = setTimeout(() => {
      this.chipAnchorTimer = -1;
      this.updateHomeChipAnchor();
    }, delayMs);
  }
  /** 胶囊高亮跟随：仅在滚动后防抖测量一次，静止时零轮询开销。 */
  private updateHomeChipAnchor(): void {
    if (!this.foreground || this.tab !== '发现' || this.searchOpen || this.showPlayer || this.feedSection || this.openedPlaylist || this.applying || this.disposed) return;
    try {
      const offset = this.homeScroller.currentOffset().yOffset;
      const topMorph = this.viewportHeight < 500 ? 1 : 0;
      if (offset <= 4 && (this.discoveryCompact || this.searchMorph !== topMorph)) {
        this.getUIContext().animateTo({ curve: curves.springMotion(0.42, 0.9) }, () => {
          this.discoveryCompact = false; this.searchMorph = topMorph;
        });
      }
      if (offset > this.maxScrollSeen + 2) this.maxScrollSeen = offset;
      if (Date.now() <= this.chipAnchorHoldUntil) return;
      let active = 'banner';
      const visibleAnchors = ['banner'].concat(['forYou', 'newSongs', 'playlists', 'charts', 'hot', 'category'].filter((a: string) => !this.hiddenHomeSections.includes(a)));
      if (this.homeAtBottom) {
        const lastSec = visibleAnchors.filter((a: string) => a !== 'banner');
        active = lastSec.length ? lastSec[lastSec.length - 1] : 'banner';
      } else {
        const barLine = this.homeChipsStickyVisualTop() + 106;
        const itemIds = this.homeListItemIds();
        for (const anchor of visibleAnchors) {
          const itemIdx = itemIds.indexOf(anchor);
          if (itemIdx < 0) continue;
          if (itemIdx < this.homeVisibleStart) {
            active = anchor;
            continue;
          }
          if (itemIdx > this.homeVisibleEnd) break;
          try {
            const rect = this.getUIContext().getComponentUtils().getRectangleById('section-' + anchor);
            if (rect.size.height > 0) {
              if (this.getUIContext().px2vp(rect.windowOffset.y) <= barLine) active = anchor;
              else break;
            }
          } catch (_) {}
        }
      }
      if (active !== this.homeChipAnchor) this.homeChipAnchor = active;
    } catch (_) {}
  }
  private hideHomeSection(sectionId: string, label: string): void {
    if (!this.hiddenHomeSections.includes(sectionId)) {
      this.hiddenHomeSections = this.hiddenHomeSections.concat([sectionId]);
      this.hiddenHomeSectionsJson = JSON.stringify(this.hiddenHomeSections);
      this.save();
    }
    this.notify(`已关闭「${label}」，可在「设置 → 通用与交互」中重新开启`, 2200);
  }
  private setHomeSectionVisible(sectionId: string, visible: boolean): void {
    if (visible) {
      this.hiddenHomeSections = this.hiddenHomeSections.filter((s: string) => s !== sectionId);
    } else if (!this.hiddenHomeSections.includes(sectionId)) {
      this.hiddenHomeSections = this.hiddenHomeSections.concat([sectionId]);
    }
    this.hiddenHomeSectionsJson = JSON.stringify(this.hiddenHomeSections);
    this.save();
  }
  private hasVisibleHomeChips(): boolean {
    return HOME_CHIP_ITEMS.some((c: HomeChipItem) => !this.hiddenHomeSections.includes(c.anchor));
  }
  private onHomeChip(anchor: string): void {
    this.homeChipAnchor = anchor;
    this.chipAnchorHoldUntil = Date.now() + 800;
    if (anchor === 'banner') { this.homeScroller.scrollTo({ xOffset: 0, yOffset: 0, animation: { duration: 320, curve: Curve.EaseInOut } }); return; }
    const desiredTop = this.homeChipsStickyVisualTop() + 54;
    try {
      const rect = this.getUIContext().getComponentUtils().getRectangleById('section-' + anchor);
      if (rect.size.height > 0) {
        const target = this.homeScroller.currentOffset().yOffset + this.getUIContext().px2vp(rect.windowOffset.y) - desiredTop;
        this.homeScroller.scrollTo({ xOffset: 0, yOffset: Math.max(0, target), animation: { duration: 320, curve: Curve.EaseInOut } });
        return;
      }
    } catch (_) {}
    const idx = this.homeListItemIds().indexOf(anchor);
    if (idx >= 0) {
      try {
        this.homeScroller.scrollToIndex(idx, true, ScrollAlign.START, { extraOffset: LengthMetrics.vp(-desiredTop) });
      } catch (_) {
        try { this.homeScroller.scrollToIndex(idx, true, ScrollAlign.START); } catch (_2) {}
      }
    }
  }
  private notify(message: string, duration: number = 2500): void {
    if (!this.foreground) return;
    // 打开网页登录独立页期间，静默吸收后台上一个平台的同步进度弹窗，避免遮挡/干扰当前登录流程。
    if (this.accountWebLoginOpen && /正在同步|自动同步|已同步/.test(message)) return;
    try { this.getUIContext().getPromptAction().showToast({ message, duration }); } catch (_) {}
  }
  /** 队列 JSON 只在队列引用变化时序列化；5s/1s 的进度刷新不再重复 stringify 整条队列。 */
  private playbackSnapshotJson(positionMs: number): string {
    const song = this.selected;
    if (song !== this.snapshotSong) {
      this.snapshotSong = song;
      this.snapshotSongJson = song ? JSON.stringify(song) : 'null';
    }
    if (this.queue !== this.snapshotQueue) {
      this.snapshotQueue = this.queue;
      this.snapshotQueueJson = JSON.stringify(this.queue);
    }
    return `{"song":${this.snapshotSongJson},"queue":${this.snapshotQueueJson},"positionMs":${positionMs},"playing":${this.playing}}`;
  }
  private savePlayback(persist: boolean = false): void {
    if (!this.storeReady || !this.selected || this.pendingPlayback) return;
    const now = Date.now();
    this.lastPlaybackSave = now;
    // 内存槽供 EntryAbility.onContinue 读取；真正接续时才序列化。
    setLatestPlaybackState(this.selected, this.queue, this.livePositionMs, this.playing);
    this.scheduleLanPlaybackAnnounce(persist);
    // 磁盘快照降到 15s 一次；暂停/切歌/退后台/退出时强制落盘。
    if (!persist && now - this.lastPlaybackDiskSave < 15000) return;
    this.lastPlaybackDiskSave = now;
    savePlaybackSnapshot(this.playbackSnapshotJson(this.livePositionMs)).catch((error: Error) => console.warn('[Playback] ' + error.message));
  }
  private restorePlaybackIfReady(): void {
    if (this.intro || !this.storeReady || !this.pendingPlayback || this.disposed) return;
    const saved = this.pendingPlayback;
    if (!this.resumeOnStartup && saved.explicit !== true) {
      if (saved.song.source !== 'local' && !this.hostReady) return;
      this.pendingPlayback = null;
      this.playing = false;
      this.loadLyrics(this.songInfo(saved.song), saved.song, this.playToken);
      return;
    }
    const hasOffline = Boolean(this.localMusic.pathFor(saved.song) || this.downloads.offline(saved.song));
    const canOnline = this.sourceReady || platformAccounts.hasAnyPlaybackAccount();
    if (!hasOffline && !canOnline) return;
    this.pendingPlayback = null;
    this.playSong(saved.song, saved.queue.length ? saved.queue : [saved.song], Math.max(0, saved.positionMs), saved.explicit === true || this.resumeOnStartup);
  }
  private async openCast(): Promise<void> {
    try {
      const helper = new avSession.AVCastPickerHelper(getContext(this) as common.UIAbilityContext);
      const options: avSession.AVCastPickerOptions = { sessionType: 'audio', pickerStyle: AVCastPickerStyle.STYLE_MENU };
      await helper.select(options);
    } catch (error) {
      this.message = `投播暂不可用：${(error as Error).message}`;
    }
  }
  private seekToPosition(time: number): void {
    if (this.soundfieldState.mode === 'slave') {
      this.soundfield.sendRemotePlayback('seek', Math.max(0, Math.round(time)));
      return;
    }
    const maxDur = Math.max(0, this.duration || this.player.durationMs());
    const target = Math.max(0, Math.min(Math.round(time), maxDur));
    this.livePositionMs = target;
    this.playbackClock.positionMs = target;
    this.stageClockMs = target;
    this.lastStageSyncAt = Date.now();
    this.lastStageSyncPos = target;
    this.lastPositionUiAt = Date.now();
    this.autoMixTriggeredFor = '';
    this.autoMixPreloadRetryAt = 0;
    this.player.seek(target);
    this.scheduleLanPlaybackAnnounce(true);
  }

  private compactLanHandoffSong(song: Song): Song {
    const out: Song = {
      source: song.source || 'wy',
      id: String(song.id || ''),
      name: String(song.name || '').slice(0, 120),
      singer: String(song.singer || '').slice(0, 100),
      albumName: String(song.albumName || '').slice(0, 100),
      albumId: String(song.albumId || '').slice(0, 64),
      durationMs: Number.isFinite(song.durationMs) ? Math.max(0, Math.round(song.durationMs)) : 0,
      qualitys: Array.isArray(song.qualitys) ? song.qualitys.slice(0, 4) : ['128k', '320k', 'flac'],
      coverUrl: /^https?:\/\//i.test(song.coverUrl || '') ? String(song.coverUrl).slice(0, 260) : '',
    };
    if (song.hash) out.hash = String(song.hash).slice(0, 80);
    if (song.strMediaMid) out.strMediaMid = String(song.strMediaMid).slice(0, 80);
    if (song.songId) out.songId = String(song.songId).slice(0, 64);
    return out;
  }

  private buildLocalLanPlaybackSummary(): LanPlaybackSummary | null {
    const song = this.selected;
    if (!song || !song.id || !song.name || song.source === 'local' || song.id.startsWith('local:')) return null;
    const key = songKey(song);
    const sig = `${key}|${this.playing ? 1 : 0}`;
    if (sig !== this.lastHandoffStateSig || this.lastHandoffRev <= 0) {
      this.lastHandoffStateSig = sig;
      this.lastHandoffRev = Date.now();
    }
    const summary: LanPlaybackSummary = {
      rev: this.lastHandoffRev,
      songKey: key,
      source: song.source || 'wy',
      id: song.id,
      name: song.name.slice(0, 96),
      singer: (song.singer || '').slice(0, 80),
      albumName: (song.albumName || '').slice(0, 80),
      albumId: (song.albumId || '').slice(0, 64),
      coverUrl: /^https?:\/\//i.test(song.coverUrl || '') ? song.coverUrl.slice(0, 260) : '',
      durationMs: Math.max(0, Math.round(this.duration || song.durationMs || 0)),
      positionMs: Math.max(0, Math.round(this.livePositionMs || 0)),
      playing: this.playing === true,
      updatedAt: Date.now(),
    };
    if (song.hash) summary.hash = song.hash.slice(0, 80);
    if (song.strMediaMid) summary.strMediaMid = song.strMediaMid.slice(0, 80);
    if (song.songId) summary.songId = song.songId.slice(0, 64);
    return summary;
  }

  private scheduleLanPlaybackAnnounce(force: boolean = false): void {
    if (!this.discovery || this.disposed) return;
    const song = this.selected;
    const sig = song ? `${songKey(song)}|${this.playing ? 1 : 0}` : '';
    const changed = force || sig !== this.lastHandoffStateSig;
    if (!changed) return;
    this.lastHandoffStateSig = sig;
    this.lastHandoffRev = Date.now();
    const now = Date.now();
    const elapsed = now - this.lastHandoffAnnounceAt;
    if (this.handoffAnnounceTimer >= 0) clearTimeout(this.handoffAnnounceTimer);
    if (elapsed >= 320) {
      this.lastHandoffAnnounceAt = now;
      this.discovery.announceNow();
    } else {
      this.handoffAnnounceTimer = setTimeout(() => {
        this.handoffAnnounceTimer = -1;
        if (!this.disposed) {
          this.lastHandoffAnnounceAt = Date.now();
          this.discovery?.announceNow();
        }
      }, 320 - elapsed);
    }
  }

  private handleIncomingLanHandoffClaim(claim: LanHandoffClaimRequest): HandoffClaimServerReply | null {
    const song = this.selected;
    if (!song || !song.id || song.source === 'local' || song.id.startsWith('local:')) return null;
    const key = songKey(song);
    if (claim.viaUdp && claim.songKey && claim.songKey !== key) return null;
    const wasPlaying = this.playing === true;
    const posMs = Math.max(0, Math.round(this.livePositionMs || 0));
    const srcQueue = this.queue.length ? this.queue : [song];
    const curIdx = Math.max(0, srcQueue.findIndex((item: Song) => songKey(item) === key));
    const start = Math.max(0, curIdx - 20);
    const trimmed: Song[] = [];
    for (let i = start; i < Math.min(srcQueue.length, start + 40); i++) {
      const item = srcQueue[i];
      if (item && item.id && item.source !== 'local' && !item.id.startsWith('local:')) {
        trimmed.push(this.compactLanHandoffSong(item));
      }
    }
    const safeSong = this.compactLanHandoffSong(song);
    if (!trimmed.some((item: Song) => songKey(item) === key)) {
      trimmed.unshift(safeSong);
    }
    if (claim.pausePeer && wasPlaying) {
      setTimeout(() => {
        if (!this.disposed && this.playing) {
          this.player.pause();
          this.playing = false;
          this.savePlayback(true);
          this.notify(`已接续至「${claim.peerName || '其他设备'}」播放`, 2000);
        }
      }, 0);
    }
    return {
      accepted: true,
      paused: wasPlaying && claim.pausePeer,
      song: safeSong,
      queue: trimmed,
      positionMs: posMs,
      playing: wasPlaying,
    };
  }

  private handoffDismissToken(pb: LanPlaybackSummary): string {
    return `${pb.songKey}|${pb.playing ? 1 : 0}`;
  }

  private buildIslandPreviewPeer(): LanDevice {
    const song = this.selected;
    const now = Date.now();
    const pb: LanPlaybackSummary = {
      rev: 1,
      songKey: '__island_preview__',
      id: '__island_preview__',
      source: song?.source ?? 'lm',
      name: song?.name || '灵动岛位置预览',
      singer: song?.singer || '拖动设置滑块实时校准',
      albumName: '',
      coverUrl: song?.coverUrl || '',
      durationMs: song?.durationMs || 240000,
      positionMs: this.positionMs > 0 ? this.positionMs : 65000,
      playing: true,
      updatedAt: now,
      receivedAt: now,
      peerClockAgeMs: 0,
    };
    const preview: LanDevice = {
      id: '__island_preview__',
      name: '本机校准预览',
      platform: 'harmony',
      address: '127.0.0.1',
      port: 0,
      lastSeen: now,
      autoSyncPlaylists: false,
      playback: pb,
    };
    return preview;
  }

  private resetIslandPrefs(): void {
    this.islandAlign = 'auto';
    this.islandWidthDelta = 0;
    this.islandHeightDelta = 0;
    this.islandOffsetX = 0;
    this.islandOffsetY = 0;
    this.save();
    this.notify('已恢复灵动岛默认设置', 1600);
  }

  private async selectHandoffPresentation(system: boolean): Promise<void> {
    this.systemHandoff = system && !isHarmonyPc();
    this.handoffPicking = false;
    this.islandPreviewActive = false;
    this.handoffNoticeBlocked = this.systemHandoff && !handoffNotificationsAllowed();
    this.save();
    this.refreshLanHandoffCandidate();
    if (this.handoffNoticeBlocked) {
      const allowed = await requestHandoffNotifications(getContext(this) as common.UIAbilityContext);
      if (this.disposed || !this.systemHandoff) return;
      this.handoffNoticeBlocked = !allowed;
      this.refreshLanHandoffCandidate();
    }
  }

  private handleHandoffNotice(ignored: boolean): void {
    if (!this.systemHandoff || this.disposed || !this.lanHandoffEnabled) return;
    handoffNotice.clear();
    if (ignored) {
      this.dismissLanHandoff(this.handoffCandidates);
      return;
    }
    const fresh: LanDevice[] = [];
    for (const d of this.handoffCandidates) {
      const current = this.discovery?.recentPeer(d.id);
      if (current) fresh.push(current);
    }
    if (!fresh.length || handoffNoticeKey(fresh) !== handoffNoticeKey(this.handoffCandidates)) {
      this.notify('设备已离线或播放内容已变化');
      return;
    }
    if (fresh.length > 1) {
      this.handoffPicking = true;
      this.lanHandoffPeers = fresh;
    } else {
      this.acceptLanHandoff(fresh[0], true).catch(() => this.notify('接续未完成，请稍后重试'));
    }
  }

  private refreshLanHandoffCandidate(): void {
    if (!this.lanHandoffEnabled || this.wallpaperMode || soundfieldIsActive(this.soundfieldState)) {
      this.handoffPicking = false;
      this.handoffCandidates = [];
      handoffNotice.clear();
      this.lanHandoffPeers = [];
      return;
    }
    const onlineIds = new Set<string>();
    const candidates: LanDevice[] = [];
    for (const dev of this.devices) {
      onlineIds.add(dev.id);
      const pb = dev.playback;
      if (!pb || !pb.id || !pb.name) continue;
      const claimGuardKey = `${dev.id}|${pb.songKey}`;
      const guardUntil = this.handoffClaimedGuard.get(claimGuardKey) ?? 0;
      if (guardUntil > Date.now()) continue;
      const dismissed = this.handoffDismissed.get(dev.id);
      if (dismissed && dismissed === this.handoffDismissToken(pb)) continue;
      if (dismissed) this.handoffDismissed.delete(dev.id);
      candidates.push(dev);
    }
    const staleDismissed: string[] = [];
    this.handoffDismissed.forEach((_v: string, k: string) => {
      if (!onlineIds.has(k)) staleDismissed.push(k);
    });
    for (const k of staleDismissed) this.handoffDismissed.delete(k);

    this.handoffCandidates = candidates;
    if (!candidates.length) {
      handoffNotice.clear();
      this.handoffPicking = false;
      if (!this.systemHandoff && this.islandPreviewActive) {
        this.lanHandoffPeers = [this.buildIslandPreviewPeer()];
        return;
      }
      this.lanHandoffPeers = [];
      return;
    }
    candidates.sort((a: LanDevice, b: LanDevice) => {
      const ap = a.playback?.playing === true ? 1 : 0;
      const bp = b.playback?.playing === true ? 1 : 0;
      if (ap !== bp) return bp - ap;
      const revDiff = (b.playback?.rev ?? 0) - (a.playback?.rev ?? 0);
      if (revDiff !== 0) return revDiff;
      return a.id.localeCompare(b.id);
    });
    if (!this.systemHandoff || this.handoffNoticeBlocked || this.handoffPicking) {
      handoffNotice.clear();
      this.lanHandoffPeers = candidates;
    } else {
      this.lanHandoffPeers = [];
      handoffNotice.show(getContext(this) as common.UIAbilityContext, candidates,
        (ignored: boolean) => this.handleHandoffNotice(ignored), () => {
          if (this.disposed) return;
          this.handoffNoticeBlocked = true;
          this.refreshLanHandoffCandidate();
        });
    }
  }

  private dismissLanHandoff(peers: LanDevice[]): void {
    this.handoffPicking = false;
    let previewDismissed = false;
    for (const peer of peers) {
      if (peer?.id === '__island_preview__') {
        previewDismissed = true;
        continue;
      }
      const pb = peer?.playback;
      if (pb) {
        this.handoffDismissed.set(peer.id, this.handoffDismissToken(pb));
      }
    }
    if (previewDismissed) this.islandPreviewActive = false;
    this.refreshLanHandoffCandidate();
  }

  private async acceptLanHandoff(peer: LanDevice, requireClaim: boolean = this.handoffPicking): Promise<void> {
    this.handoffPicking = false;
    if (peer.id === '__island_preview__') {
      this.islandPreviewActive = false;
      this.refreshLanHandoffCandidate();
      this.notify('已结束灵动岛校准预览', 1500);
      return;
    }
    const pb = peer.playback;
    if (!pb) return;
    const recv = pb.receivedAt ?? pb.updatedAt;
    const fallbackPosMs = pb.playing
      ? Math.max(0, Math.round(pb.positionMs + (pb.peerClockAgeMs ?? 0) + Math.max(0, Date.now() - recv)))
      : Math.max(0, Math.round(pb.positionMs));
    let targetSong: Song = {
      source: pb.source || 'wy',
      id: pb.id,
      name: pb.name,
      singer: pb.singer || '',
      albumName: pb.albumName || '',
      albumId: pb.albumId || '',
      durationMs: pb.durationMs || 0,
      qualitys: ['128k', '320k', 'flac'],
      coverUrl: pb.coverUrl || '',
      hash: pb.hash,
      strMediaMid: pb.strMediaMid,
      songId: pb.songId,
    };
    if (requireClaim && !this.sources.length && !platformAccounts.hasAnyPlaybackAccount() && !this.downloads.offline(targetSong)) {
      this.dismissLanHandoff([peer]);
      this.notify('本机没有可用音源，请先登录音乐平台或添加音源');
      return;
    }
    // 确认可在本机接续后再要求对端暂停，避免无音源时中断播放。
    this.handoffClaimedGuard.set(`${peer.id}|${pb.songKey}`, Date.now() + 5000);
    this.handoffDismissed.set(peer.id, `${pb.songKey}|0`);
    let targetQueue: Song[] = [targetSong];
    let targetPosMs = fallbackPosMs;
    const claimed = await claimLanHandoff(peer, this.deviceId, this.deviceName, pb.songKey);
    if (claimed && claimed.accepted && claimed.song && claimed.song.id) {
      targetSong = claimed.song;
      if (Array.isArray(claimed.queue) && claimed.queue.length > 0) {
        targetQueue = claimed.queue;
      } else {
        targetQueue = [targetSong];
      }
      if (typeof claimed.positionMs === 'number' && Number.isFinite(claimed.positionMs) && claimed.positionMs >= 0) {
        targetPosMs = Math.round(claimed.positionMs);
      }
    } else if (requireClaim) {
      this.handoffClaimedGuard.delete(`${peer.id}|${pb.songKey}`);
      this.handoffDismissed.delete(peer.id);
      this.refreshLanHandoffCandidate();
      this.notify('接续未完成，请确认对方设备仍在播放');
      return;
    } else if (peer.address) {
      this.discovery?.sendUdpHandoffClaim(peer.address, peer.id, pb.songKey);
    }
    this.refreshLanHandoffCandidate();
    await this.playSong(targetSong, targetQueue, targetPosMs, true);
  }
  private async shareCurrent(): Promise<void> {
    try {
      if (!this.shareService.getSong() && this.selected) {
        this.shareService.setSong(this.selected);
      }
      await this.shareService.show(getContext(this) as common.UIAbilityContext);
    } catch (error) {
      const msg = `分享失败：${(error as Error).message}`;
      this.message = msg;
      this.notify(msg, 2400);
    }
  }
  private deepLinkChanged(): void {
    if (this.deepLink) this.handleDeepLink(this.deepLink);
  }
  private handleDeepLink(uri: string): void {
    try {
      const query = uri.indexOf('?') >= 0 ? uri.slice(uri.indexOf('?') + 1) : '';
      const params = new Map<string, string>();
      for (const pair of query.split('&')) {
        const index = pair.indexOf('=');
        if (index <= 0) continue;
        params.set(pair.slice(0, index), decodeURIComponent(pair.slice(index + 1)));
      }
      const source = params.get('source') ?? '';
      const id = params.get('id') ?? '';
      const name = params.get('name') ?? '';
      if (!source || !id || !name) return;
      const song: Song = {
        source, id, name,
        singer: params.get('singer') ?? '',
        albumName: params.get('album') ?? '',
        albumId: '',
        durationMs: Number(params.get('duration') ?? '0') || 0,
        qualitys: ['128k', '320k', 'flac'],
        coverUrl: params.get('cover') ?? '',
      };
      this.selected = song;
      this.shareService.setSong(song);
      this.queue = [song];
      this.pendingPlayback = { song, queue: [song], positionMs: 0, playing: true, explicit: true };
      AppStorage.delete('lxmine_deep_link');
      this.restorePlaybackIfReady();
    } catch (error) {
      this.message = `无法打开分享的歌曲：${(error as Error).message}`;
    }
  }
  private finishIntro(): void { this.intro = false; this.restorePlaybackIfReady(); }
  private playerVisibilityChanged(): void {
    this.stageControlsVisible = true;
    this.stageControlsReveal = 1;
    this.twoFingerActive = false; this.twoFingerStartY = -1; this.twoFingerLastY = -1;
    if (this.showPlayer) { this.stageMounted = true; this.mountPlaybackStage(); }
    this.updateSystemBars();
    // 打开详情页时立刻放行下一帧进度状态，避免沿用首页 1s 节流造成进度延迟。
    if (this.showPlayer) {
      this.lastPositionUiAt = 0;
      this.playbackClock.positionMs = this.livePositionMs;
      this.stageClockMs = this.livePositionMs;
      this.lastStageSyncAt = Date.now();
      this.lastStageSyncPos = this.livePositionMs;
    }
    // 返回/关闭与方向切换同步执行，避免"先保持横屏再转竖屏"的延迟。
    this.applyOrientation(this.showPlayer);
    this.syncStageControls();
    this.getUIContext().animateTo(
      { curve: curves.springMotion(0.36, 0.96) },
      () => { this.playerReveal = this.showPlayer ? 1 : 0; }
    );
  }
  private syncDynamicStageReady(): void {
    const eff = this.effectiveStyleName();
    if (eff === 'off' || this.dynamicStageFailed) {
      this.dynamicStageReady = false;
      return;
    }
    this.dynamicStageReady = eff.startsWith('folia-') ? this.foliaStageReady : this.mineStageReady;
  }
  private visualStyleChanged(): void {
    if (this.restoringSettings) return;
    this.twoFingerActive = false; this.twoFingerStartY = -1; this.twoFingerLastY = -1;
    this.dynamicStageFailed = false;
    this.updateSmartStage(true);
    const eff = this.effectiveStyleName();
    this.previousStyle = eff;
    if (eff !== 'off') {
      if (eff.startsWith('folia-')) this.lastFoliaStyle = eff;
      else this.lastMineStyle = eff;
    }
    this.syncDynamicStageReady();
    if (this.showPlayer) this.mountPlaybackStage();
    this.syncTimelineStageDark();
  }
  private mountPlaybackStage(): void {
    this.stageMounted = true;
    const eff = this.effectiveStyleName();
    // 严格单活 ArkWeb 舞台策略：切换动效家族时立即卸载非活跃 WebGL 舞台，避免低配机驻留多套 WebView 触发 Jetsam 闪退。
    if (eff === 'off' || this.dynamicStageFailed) {
      this.plainStageMounted = true;
      this.mineStageMounted = false; this.mineStageReady = false;
      this.foliaStageMounted = false; this.foliaStageReady = false;
    } else if (eff.startsWith('folia-')) {
      this.foliaStageMounted = true;
      this.mineStageMounted = false; this.mineStageReady = false;
    } else {
      this.mineStageMounted = true;
      this.foliaStageMounted = false; this.foliaStageReady = false;
    }
    this.syncDynamicStageReady();
  }
  private prewarmStages(): void {
    if (this.disposed || !this.foreground) return;
    const eff = this.effectiveStyleName();
    if (eff !== 'off') {
      if (eff.startsWith('folia-')) this.lastFoliaStyle = eff;
      else this.lastMineStyle = eff;
    }
    // 仅预热当前已选动效对应的单个舞台槽位，节省 2 个空闲 ArkWeb 实例与 ~150MB 内存。
    this.mountPlaybackStage();
    this.syncDynamicStageReady();
  }
  private releaseStageCache(): void {
    const level = AppStorage.get<number>('lxmineStageMemoryPressureLevel') ?? AbilityConstant.MemoryLevel.MEMORY_LEVEL_LOW;
    MineRadioStage.clearRawAssetCache();
    if (this.showPlayer && this.foreground) {
      // 前台播放页遇到严重内存压力时释放非活跃舞台；达到 CRITICAL 时平滑降级至轻量纯文字歌词防止系统强杀。
      const eff = this.effectiveStyleName();
      if (level >= AbilityConstant.MemoryLevel.MEMORY_LEVEL_CRITICAL && eff !== 'off' && !this.dynamicStageFailed) {
        this.mineStageMounted = false; this.mineStageReady = false;
        this.foliaStageMounted = false; this.foliaStageReady = false;
        this.dynamicStageReady = false; this.dynamicStageFailed = true;
        this.plainStageMounted = true;
        this.syncTimelineStageDark();
        this.notify('内存紧张，已平滑切换为轻量歌词模式');
      } else if (eff.startsWith('folia-')) {
        this.mineStageMounted = false; this.mineStageReady = false;
      } else if (eff !== 'off') {
        this.foliaStageMounted = false; this.foliaStageReady = false;
      }
      return;
    }
    this.stageMounted = false; this.mineStageMounted = false; this.foliaStageMounted = false; this.plainStageMounted = false;
    this.mineStageReady = false; this.foliaStageReady = false; this.dynamicStageReady = false;
  }
  private stageSlotVisible(slot: string): boolean {
    if (!this.foreground || !this.showPlayer || this.commentsOpen) return false;
    const eff = this.effectiveStyleName();
    const isFolia = eff.startsWith('folia-');
    if (slot === 'plain') {
      return eff === 'off' || this.dynamicStageFailed || (!this.dynamicStageReady && this.plainStageMounted);
    }
    if (eff === 'off' || this.dynamicStageFailed) return false;
    return slot === 'folia' ? isFolia : !isFolia;
  }
  private applyAppearance(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const mode = this.appearance === 'dark' ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
      : this.appearance === 'light' ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT : ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
    context.getApplicationContext().setColorMode(mode);
    this.syncTimelineStageDark();
    setTimeout(() => { this.updateSystemBars(); this.syncTimelineStageDark(); }, 50);
  }
  private stageLight(): boolean {
    if (this.appearance === 'light') return true;
    if (this.appearance === 'dark') return false;
    if (this.systemColorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) return true;
    if (this.systemColorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK) return false;
    return (this.getUIContext().getHostContext()!.resourceManager.getColorSync($r('app.color.page_background').id) & 0xFF) > 127;
  }
  private syncIslandStatusBar(active: boolean): void {
    this.handoffIslandActive = active;
    if (deviceInfo.deviceType === '2in1') return;
    const win = this.mainWindow;
    if (!win) return;
    try {
      win.setSpecificSystemBarEnabled('status', !active, true).catch(() => {
        win.setWindowSystemBarEnable(active ? ['navigation'] : ['status', 'navigation']).catch(() => {});
      });
    } catch (_) {
      try {
        win.setWindowSystemBarEnable(active ? ['navigation'] : ['status', 'navigation']).catch(() => {});
      } catch (_) {}
    }
    if (!active) {
      setTimeout(() => {
        if (!this.disposed && this.mainWindow && !this.handoffIslandActive) {
          this.refreshAvoidInsets(this.mainWindow);
        }
      }, 220);
    }
  }
  private updateSystemBars(): void {
    if (deviceInfo.deviceType === '2in1') return;
    try {
      const foreground = this.getUIContext().getHostContext()!.resourceManager.getColorSync($r('app.color.text_primary').id);
      const color = `#${(foreground >>> 0).toString(16).padStart(8, '0')}`;
      this.mainWindow?.setWindowSystemBarProperties({ statusBarColor: '#00000000', navigationBarColor: '#00000000', statusBarContentColor: color, navigationBarContentColor: color }).catch(() => {});
    } catch (_) {}
  }
  private systemThemeChanged(): void { this.syncTimelineStageDark(); setTimeout(() => { this.updateSystemBars(); this.syncTimelineStageDark(); }, 50); }
  private syncPeerPlayerFromSoundfield(snap: SoundfieldSnapshot): void {
    const sl = snap.slave;
    if (!sl) return;
    if (this.playing) this.player.pause().catch(() => {});
    const remoteSong = sl.song;
    if (remoteSong) {
      const nextKey = `${remoteSong.source}:${remoteSong.id}:${remoteSong.name}`;
      if (nextKey !== this.sfPeerSongKey) {
        this.sfPeerSongKey = nextKey;
        this.pendingPlayback = null;
        this.selected = remoteSong;
        this.shareService.setSong(remoteSong);
        this.duration = remoteSong.durationMs;
        this.positionMs = sl.posMs;
        this.livePositionMs = sl.posMs;
        this.playbackClock.positionMs = sl.posMs;
        this.stageClockMs = sl.posMs;
        this.resolving = false;
        this.error = '';
        this.lyrics = [];
        this.translatedLyrics = [];
        this.romajiLyrics = [];
        this.stageTranslations = [];
        this.coverPalette.colors(remoteSong.coverUrl).then((colors: CoverColors) => {
          if (this.selected?.id === remoteSong.id) {
            this.coverColors = colors;
          }
        }).catch(() => {});
        this.playToken++;
        const peerTok = this.playToken;
        this.soundfield.fetchLeaderLyrics().then((bundle) => {
          if (peerTok !== this.playToken || this.disposed || this.soundfieldState.mode !== 'slave') return;
          if (bundle && bundle.ok && bundle.lines.length > 0) {
            this.lyrics = bundle.lines.map((l: SoundfieldLyricItem): LyricLine => ({
              timeMs: l.timeMs,
              text: l.text,
              words: Array.isArray(l.words)
                ? l.words.map((w: SoundfieldLyricWordItem): LyricWord => ({ text: w.text, timeMs: w.timeMs, durationMs: w.durationMs }))
                : [],
            }));
            this.translatedLyrics = Array.isArray(bundle.translation)
              ? bundle.translation.map((l: SoundfieldLyricItem): LyricLine => ({ timeMs: l.timeMs, text: l.text, words: [] }))
              : [];
            this.romajiLyrics = Array.isArray(bundle.romaji)
              ? bundle.romaji.map((l: SoundfieldLyricItem): LyricLine => ({ timeMs: l.timeMs, text: l.text, words: [] }))
              : [];
            this.updateStageTranslations();
            this.pushSessionLyrics();
            return;
          }
          this.loadLyrics(this.songInfo(remoteSong), remoteSong, peerTok);
        }).catch(() => {
          if (peerTok === this.playToken && !this.disposed) {
            this.loadLyrics(this.songInfo(remoteSong), remoteSong, peerTok);
          }
        });
      } else if (remoteSong.durationMs > 0 && this.duration !== remoteSong.durationMs) {
        this.duration = remoteSong.durationMs;
      }
    }
    if (!this.lyrics.length && sl.lyricLine) {
      const curMs = Math.max(0, sl.posMs || 0);
      const preview: LyricLine[] = [{ timeMs: Math.max(0, curMs - 500), text: sl.lyricLine, words: [] }];
      if (sl.lyricNext) preview.push({ timeMs: curMs + 3500, text: sl.lyricNext, words: [] });
      this.lyrics = preview;
      if (sl.lyricTrans) {
        this.translatedLyrics = [{ timeMs: Math.max(0, curMs - 500), text: sl.lyricTrans, words: [] }];
        this.updateStageTranslations();
      }
    }
    this.playing = sl.playing;
    if (this.sfPeerTickTimer < 0) {
      this.sfPeerTickTimer = setInterval(() => {
        if (this.soundfieldState.mode !== 'slave' || !this.soundfieldState.slave) return;
        const curSl = this.soundfieldState.slave;
        const baseAt = (curSl.posAtMasterMs > 0 ? curSl.posAtMasterMs : Date.now()) + curSl.clockOffsetMs;
        let computed = curSl.posMs;
        if (curSl.playing) {
          computed = Math.max(0, Math.round(curSl.posMs + (Date.now() - baseAt)));
          if (this.duration > 0) computed = Math.min(this.duration, computed);
        }
        this.playing = curSl.playing;
        this.livePositionMs = computed;
        this.positionMs = computed;
        this.playbackClock.positionMs = computed;
        this.stageClockMs = computed;
      }, 180);
    }
  }

  private exitPeerPlayerFromSoundfield(): void {
    if (this.sfPeerTickTimer >= 0) {
      clearInterval(this.sfPeerTickTimer);
      this.sfPeerTickTimer = -1;
    }
    this.sfPeerSongKey = '';
    this.playing = false;
    this.resolving = false;
    this.pendingPlayback = null;
    if (this.selected && this.selected.source === 'local' && !this.localMusic.pathFor(this.selected) && !this.downloads.offline(this.selected)) {
      const cur = this.selected;
      const targetName = (cur.name || '').trim().toLowerCase();
      const targetSinger = (cur.singer || '').trim().toLowerCase();
      const localMatch = this.localMusic.songs().find((item: Song) => {
        const n = (item.name || '').trim().toLowerCase();
        if (!n || n !== targetName) return false;
        if (!targetSinger) return true;
        const s = (item.singer || '').trim().toLowerCase();
        return !s || s === targetSinger || s.includes(targetSinger) || targetSinger.includes(s);
      });
      if (localMatch) {
        this.selected = localMatch;
      } else if (cur.name) {
        this.selected = {
          source: 'wy',
          id: `sf-${cur.name}`,
          name: cur.name,
          singer: cur.singer,
          albumName: cur.albumName,
          albumId: cur.albumId,
          durationMs: cur.durationMs,
          qualitys: cur.qualitys,
          coverUrl: cur.coverUrl,
        };
      }
    }
  }

  private pushSoundfieldMeta(force: boolean, fromBarrier: boolean = false): void {
    if (this.soundfieldState.mode !== 'master') return;
    if (this.sfBarrierHoldActive && !fromBarrier) return;
    const now = Date.now();
    if (!force && now - this.lastSoundfieldMetaAt < 280) return;
    this.lastSoundfieldMetaAt = now;
    const targetMs = Math.max(0, this.livePositionMs + this.lyricOffset);
    let curIdx = -1;
    for (let i = 0; i < this.lyrics.length; i++) {
      if (this.lyrics[i].timeMs <= targetMs) curIdx = i;
      else break;
    }
    const curLine = curIdx >= 0 && curIdx < this.lyrics.length ? this.lyrics[curIdx] : null;
    const nextLine = curIdx + 1 >= 0 && curIdx + 1 < this.lyrics.length ? this.lyrics[curIdx + 1] : null;
    const curTransLine = curLine ? this.stageTranslations.find((line: LyricLine) => Math.abs(line.timeMs - curLine.timeMs) <= 650) : undefined;
    let songSnap: Song | null = this.selected;
    if (songSnap && this.duration > 0 && songSnap.durationMs <= 0) {
      songSnap = {
        source: songSnap.source,
        id: songSnap.id,
        name: songSnap.name,
        singer: songSnap.singer,
        albumName: songSnap.albumName,
        albumId: songSnap.albumId,
        durationMs: this.duration,
        qualitys: songSnap.qualitys,
        coverUrl: songSnap.coverUrl,
        hash: songSnap.hash,
        hashes: songSnap.hashes,
        strMediaMid: songSnap.strMediaMid,
        songId: songSnap.songId,
      };
    }
    const bundleKey = songSnap ? `${songSnap.source ?? ''}:${songSnap.id ?? ''}:${songSnap.name ?? ''}` : '';
    const bundleSig = `${bundleKey}|${this.lyrics.length}|${this.translatedLyrics.length}|${this.romajiLyrics.length}`;
    let lyricsBundle: SoundfieldLyricsBundle | null = null;
    if (bundleKey && this.lyrics.length > 0 && bundleSig !== this.lastSoundfieldLyricsSig) {
      this.lastSoundfieldLyricsSig = bundleSig;
      lyricsBundle = {
        songKey: bundleKey,
        lines: this.lyrics.slice(0, 1000).map((l: LyricLine): SoundfieldLyricItem => ({
          timeMs: l.timeMs,
          text: l.text,
          words: (l.words || []).map((w: LyricWord): SoundfieldLyricWordItem => ({ text: w.text, timeMs: w.timeMs, durationMs: w.durationMs })),
        })),
        translation: this.translatedLyrics.slice(0, 1000).map((l: LyricLine): SoundfieldLyricItem => ({ timeMs: l.timeMs, text: l.text })),
        romaji: this.romajiLyrics.slice(0, 1000).map((l: LyricLine): SoundfieldLyricItem => ({ timeMs: l.timeMs, text: l.text })),
      };
    }
    this.soundfield.updatePlaybackMeta({
      playing: this.playing,
      song: songSnap,
      posMs: this.livePositionMs,
      lyricLine: curLine?.text ?? '',
      lyricNext: nextLine?.text ?? '',
      lyricTrans: curTransLine?.text ?? '',
      audioUrl: this.playbackUrl,
      fromBarrier,
      lyricsBundle,
    }, force);
  }

  private runSoundfieldCalibration(): void {
    if (this.soundfieldCalibrating) return;
    this.soundfieldCalibrating = true;
    this.soundfieldCalStatus = '准备启动麦克风声学校准…';
    this.soundfield.runAcousticCalibration((msg: string) => {
      this.soundfieldCalStatus = msg;
    }).then((result: string) => {
      this.soundfieldCalibrating = false;
      this.soundfieldCalStatus = result;
      this.notify(result, 2600);
    }).catch((err: Error) => {
      this.soundfieldCalibrating = false;
      this.soundfieldCalStatus = `校准失败：${err.message || '请重试'}`;
      this.notify(this.soundfieldCalStatus, 2600);
    });
  }

  @LocalBuilder private sheetContent() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.sheet === '播放队列' || this.sheet === '更多' || this.sheet === '耳返监听' || this.sheet === '自组声场') {
        Stack({ alignContent: Alignment.TopStart }) {
          if (this.sheet === '播放队列') {
            Column() {
              if (this.roamMode && this.selected) {
                Column({ space: 8 }) {
                  Row({ space: 8 }) {
                    Row().width(7).height(7).borderRadius(4).backgroundColor(ACCENT)
                    Text('随心听模式 · 无限推荐，点击下一首即可持续发现')
                      .fontSize(12).fontColor(ACCENT).layoutWeight(1)
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                  .borderRadius(14)
                  .backgroundColor('#1F64D2FF')
                  .margin({ top: 72 })
                  SongRow({
                    song: this.selected,
                    active: true,
                    liked: this.liked(this.selected),
                    wide: this.wide,
                    showDislike: true,
                    onPlay: () => { this.showSheet = false; this.showPlayer = true; },
                    onLike: () => { if (this.selected) this.like(this.selected); },
                    onMore: () => { if (this.selected) this.addToPlaylist(this.selected); },
                    onDownload: () => { if (this.selected) this.downloadSong(this.selected); },
                    onDislike: () => { if (this.selected) this.dislikeSong(this.selected); },
                    onBlockArtist: () => { if (this.selected) this.requestBlockArtistForSong(this.selected); }
                  })
                }.width('100%').padding({ bottom: 28 })
              } else {
                this.songList({ songs: this.queue, scroller: this.queueScroller })
              }
            }
              .width('100%').height('100%').padding({ left: 16, right: 16 })
              .linearGradientBlur(24, { fractionStops: [[1.0, 0.0], [0.84, 0.06], [0.24, 0.12], [0.0, 0.17]], direction: GradientDirection.Bottom })
          } else if (this.sheet === '耳返监听') {
            Scroll() {
              Column() {
                EarMonitorSheet({
                  state: this.earMonitorState,
                  onSelectMode: (mode: EarMonitorMode) => { this.earMonitor.setMode(mode).catch(() => {}); },
                  onMicVolume: (value: number) => { this.earMonitor.setMicVolume(value).catch(() => {}); },
                  onVocalVolume: (value: number) => { this.earMonitor.setVocalVolume(value); }
                })
              }.width('100%').padding({ left: 24, right: 24, top: 72, bottom: 28 })
            }
              .width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring).fadingEdge(false)
              .linearGradientBlur(24, { fractionStops: [[1.0, 0.0], [0.84, 0.06], [0.24, 0.12], [0.0, 0.17]], direction: GradientDirection.Bottom })
          } else if (this.sheet === '自组声场') {
            Scroll() {
              Column() {
                SoundfieldSheet({
                  state: this.soundfieldState,
                  devices: this.devices,
                  calibrating: this.soundfieldCalibrating,
                  calStatus: this.soundfieldCalStatus,
                  onInvite: (deviceId: string) => {
                    const ok = this.soundfield.inviteDevice(deviceId);
                    if (ok) {
                      this.pushSoundfieldMeta(true);
                      this.notify('已发送声场加入邀请', 1800);
                    } else {
                      this.notify('设备当前不在线，请刷新后重试', 2000);
                    }
                  },
                  onRemove: (deviceId: string) => { this.soundfield.removeDevice(deviceId); },
                  onLeave: () => {
                    this.soundfield.leaveSlave();
                    this.soundfieldCalStatus = '';
                    this.notify('已退出多设备声场', 1800);
                  },
                  onDissolve: () => {
                    this.soundfield.dissolve();
                    this.soundfieldCalStatus = '';
                    this.notify('已解散多设备声场', 1800);
                  },
                  onUpdateNode: (deviceId: string, patch: SoundfieldNodePatch) => {
                    this.soundfield.updateNode(deviceId, patch);
                  },
                  onApplyPreset: (presetId: string) => { this.soundfield.applyPreset(presetId); },
                  onChime: (deviceId: string) => {
                    this.soundfield.triggerChime(deviceId, 'locate', 80);
                    this.notify('已发送定位试音', 1500);
                  },
                  onRecheck: () => {
                    this.soundfield.triggerLightAlign('node-refresh');
                    this.notify('已刷新设备并发起无感时钟校准', 1800);
                  },
                  onSaveRoomPreset: (name: string) => {
                    this.soundfield.saveRoomPreset(name);
                    this.notify('已保存房间声场方案', 1800);
                  },
                  onDeleteRoomPreset: (id: string) => { this.soundfield.deleteRoomPreset(id); },
                  onApplyRoomPreset: (id: string, name: string) => {
                    const cnt = this.soundfield.applyRoomPreset(id);
                    this.pushSoundfieldMeta(true);
                    this.notify(`已恢复「${name}」（邀请 ${cnt} 台在线设备）`, 2000);
                  },
                })
              }.width('100%').padding({ left: 20, right: 20, top: 84, bottom: 28 })
            }
              .width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring).fadingEdge(false)
              .linearGradientBlur(24, { fractionStops: [[1.0, 0.0], [0.84, 0.06], [0.24, 0.12], [0.0, 0.17]], direction: GradientDirection.Bottom })
          } else {
            Scroll() {
              Column() {
                PlayerMoreSheet({
                  song: this.selected ?? this.stagePlaceholder,
                  liked: this.selected ? this.liked(this.selected) : false,
                  quality: this.effectiveQualityForSong(),
                  qualityBucket: this.activeQualityBucket(),
                  hwQualityReset: this.hwQualityReset,
                  qualityMaxTier: this.entitlementTierForBucket(this.activeQualityBucket()),
                  actualQuality: this.currentActualQuality,
                  resolvedSourceName: this.currentResolvedSourceName,
                  audioFx: this.audioFx,
                  autoMixEnabled: this.autoMixEnabled,
                  autoMixPreview: this.autoMixPreview,
                  playPauseFadeEnabled: this.playPauseFadeEnabled,
                  inUserLibrary: this.isSongInUserLibrary(this.selected),
                  sleepMode: this.sleepMode,
                  sleepRemainingText: this.sleepRemainingText,
                  isHarmonyPc: isHarmonyPc(),
                  volume: this.volume,
                  desktopLyrics: isHarmonyPc() ? this.desktopLyrics : this.mobileDesktopLyrics,
                  desktopLyricsLocked: isHarmonyPc() ? this.desktopLyricsLocked : this.mobileDesktopLyricsLocked,
                  mobileDesktopLyricsSupported: this.mobileDesktopLyricsSupported,
                  wallpaperMode: this.wallpaperMode,
                  showTranslation: this.lyricPrefs.showTranslation,
                  showRomaji: this.lyricPrefs.showRomaji,
                  soundfieldSummary: soundfieldSummaryText(this.soundfieldState),
                  soundfieldActive: this.soundfieldState.mode !== 'idle',
                  onAddToPlaylist: () => { if (this.selected) { const s = this.selected; this.openSubSheetFromSheet('更多', () => { this.addToPlaylist(s); }); } },
                  onSwitchPlatform: () => { if (this.selected) { this.showSheet = false; this.openSwitchPlatform(this.selected, 'player'); } },
                  onComments: () => { this.showSheet = false; this.commentsOpen = true; },
                  onLike: () => { if (this.selected) this.like(this.selected); },
                  onDownload: () => { if (this.selected) { this.showSheet = false; this.downloadSong(this.selected); } },
                  onRefreshQuality: (bucket: string) => { this.refreshQualityOptions(bucket); },
                  onSelectQuality: (value: string, bucket: string) => {
                    this.applyQuality(value, true, bucket || this.activeQualityBucket());
                  },
                  onOpenAudioFx: () => { this.openSubSheetFromSheet('更多', () => { this.moreAudioFxOpen = true; }); },
                  onOpenSoundfield: () => {
                    this.returnSheetAfterSub = '更多';
                    this.sheet = '自组声场';
                  },
                  onViewArtist: () => this.viewCurrentArtist(),
                  onViewAlbum: () => this.viewCurrentAlbum(),
                  onToggleAutoMix: (enabled: boolean) => { this.autoMixEnabled = enabled; if (!enabled) this.player.cancelAutoMix(); this.refreshAutoMixPlan(); this.save(); },
                  onTogglePlayPauseFade: (enabled: boolean) => { this.playPauseFadeEnabled = enabled; this.player.setPlayPauseFade(enabled); this.save(); },
                  onDislike: () => this.dislikeCurrentSong(),
                  onBlockArtist: () => { if (this.selected) this.requestBlockArtistForSong(this.selected, true); },
                  onSimilarSongs: () => { this.openSimilarSongs().catch(() => {}); },
                  onOpenSleepTimer: () => {
            if (this.sleepEndAt > Date.now() && this.sleepMode !== 'off' && this.sleepMode !== 'song') {
              this.sleepRemainingText = this.formatRemaining(this.sleepEndAt - Date.now());
            }
            this.openSubSheetFromSheet('更多', () => { this.moreSleepOpen = true; });
          },
                  onVolume: (value: number) => { this.applyVolume(value); },
                  onToggleDesktopLyrics: () => {
                    if (isHarmonyPc()) this.applyHarmonyPcDesktopLyrics(!this.desktopLyrics);
                    else this.applyMobileDesktopLyrics(!this.mobileDesktopLyrics);
                  },
                  onToggleDesktopLyricsLocked: () => {
                    if (isHarmonyPc()) this.applyHarmonyPcDesktopLyricsLocked(!this.desktopLyricsLocked);
                    else this.applyMobileDesktopLyricsLocked(!this.mobileDesktopLyricsLocked);
                  },
                  onToggleWallpaperMode: () => { this.toggleHarmonyPcWallpaper(!this.wallpaperMode); },
                  onToggleTranslation: () => {
                    const next = !this.lyricPrefs.showTranslation;
                    this.lyricPrefs = { colorMode: this.lyricPrefs.colorMode, primary: this.lyricPrefs.primary, secondary: this.lyricPrefs.secondary, showTranslation: next, showRomaji: this.lyricPrefs.showRomaji, scale: this.lyricPrefs.scale ?? 1, lineSpacing: this.lyricPrefs.lineSpacing ?? 1.2, maxLines: this.lyricPrefs.maxLines ?? 0 };
                    this.desktopLyricShowTranslation = next;
                    this.updateStageTranslations();
                    this.pushSessionLyrics();
                    this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true);
                    this.save();
                    if (next && !this.translatedLyrics.length) this.reloadLyricExtras();
                    this.syncHarmonyPcWallpaperState();
                  },
                  onToggleRomaji: () => {
                    const next = !this.lyricPrefs.showRomaji;
                    this.lyricPrefs = { colorMode: this.lyricPrefs.colorMode, primary: this.lyricPrefs.primary, secondary: this.lyricPrefs.secondary, showTranslation: this.lyricPrefs.showTranslation, showRomaji: next, scale: this.lyricPrefs.scale ?? 1, lineSpacing: this.lyricPrefs.lineSpacing ?? 1.2, maxLines: this.lyricPrefs.maxLines ?? 0 };
                    this.desktopLyricShowRomaji = next;
                    this.updateStageTranslations();
                    this.pushSessionLyrics();
                    this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true);
                    this.save();
                    if (next && !this.romajiLyrics.length) this.reloadLyricExtras();
                    this.syncHarmonyPcWallpaperState();
                  }
                })
              }.width('100%').padding({ left: 24, right: 24, top: 72, bottom: 28 })
            }
              .width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring).fadingEdge(false)
              .linearGradientBlur(24, { fractionStops: [[1.0, 0.0], [0.84, 0.06], [0.24, 0.12], [0.0, 0.17]], direction: GradientDirection.Bottom })
          }
          Row({ space: 8 }) {
            if (this.sheet === '自组声场') {
              Column({ space: 2 }) {
                Row({ space: 8 }) {
                  Text('自组声场').fontSize(24).fontWeight(FontWeight.Bold).fontColor(TEXT).maxLines(1)
                  Text('Beta')
                    .fontSize(11).fontWeight(FontWeight.Bold).fontColor(ACCENT)
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .borderRadius(10).backgroundColor('#2464D2FF')
                }.alignItems(VerticalAlign.Center)
                Text(soundfieldSummaryText(this.soundfieldState)).fontSize(12).fontColor(ACCENT).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              if (soundfieldIsActive(this.soundfieldState)) {
                Button(this.soundfieldState.syncState === 'checking' ? '校准中…' : '自检对齐')
                  .attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL)
                  .backgroundColor(Color.Transparent).systemMaterial(uiMaterial.Material.empty).focusable(false).fontColor(TEXT)
                  .enabled(!this.soundfieldCalibrating && this.soundfieldState.syncState !== 'checking')
                  .onClick(() => {
                    this.soundfield.triggerLightAlign('manual');
                    this.notify('已发起无感时钟校准（不会中断播放）', 1600);
                  })
              }
              Button(this.soundfieldCalibrating ? '校准中…' : '一键校准')
                .attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL)
                .backgroundColor(Color.Transparent).systemMaterial(uiMaterial.Material.empty).focusable(false).fontColor(TEXT)
                .enabled(soundfieldIsActive(this.soundfieldState) && !this.soundfieldCalibrating)
                .onClick(() => { this.runSoundfieldCalibration(); })
            } else {
              Row({ space: 8 }) {
                Text(this.sheet).fontSize(24).fontWeight(FontWeight.Bold).fontColor(TEXT)
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                if (this.sheet === '耳返监听') {
                  Text('Beta')
                    .fontSize(11).fontWeight(FontWeight.Bold).fontColor(ACCENT)
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .borderRadius(10).backgroundColor('#2464D2FF')
                }
              }.layoutWeight(1)
              if (this.sheet === '播放队列' && !this.roamMode && this.queue.length > 1) {
                Button('排序').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL)
                  .backgroundColor(Color.Transparent).systemMaterial(uiMaterial.Material.empty).focusable(false).fontColor(TEXT)
                  .onClick(() => { this.openSubSheetFromSheet('播放队列', () => { this.queueOrderOpen = true; }); })
              }
            }
            Button('完成').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL)
              .backgroundColor(Color.Transparent).systemMaterial(uiMaterial.Material.empty).focusable(false).fontColor(ACCENT).enabled(!this.busy)
              .onClick(() => {
                if (this.sheet === '自组声场' && this.returnSheetAfterSub === '更多') {
                  this.returnSheetAfterSub = '';
                  this.sheet = '更多';
                  return;
                }
                this.returnSheetAfterSub = ''; this.platformSwitchOpen = false; this.queueOrderOpen = false; this.moreAudioFxOpen = false; this.moreSleepOpen = false; this.showSheet = false;
              })
          }.width('100%').padding({ left: 24, right: 24, top: 20, bottom: 10 }).hitTestBehavior(HitTestMode.Default)
        }.width('100%').height('100%')
      } else if (this.sheet === '选择收藏位置' && this.huaweiFavoritePickerSong) {
        Column({ space: 14 }) {
          Row({ space: 12 }) {
            Text('选择收藏位置').fontSize(22).fontWeight(FontWeight.Bold).fontColor(TEXT).layoutWeight(1)
            Button('完成').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL)
              .backgroundColor(Color.Transparent).systemMaterial(uiMaterial.Material.empty).focusable(false).fontColor(ACCENT)
              .onClick(() => { this.huaweiFavoritePickerSong = null; this.showSheet = false; })
          }.width('100%')
          Text(`${this.huaweiFavoritePickerSong.name} · ${this.huaweiFavoritePickerSong.singer}\n点击任意平台可切换收藏状态并实时双向同步云端。`)
            .fontSize(13).fontColor(MUTED).lineHeight(19).width('100%')
          Column({ space: 1 }) {
            Row({ space: 12 }) {
              Image($r('app.media.ic_src_lm')).width(26).height(26).borderRadius(6).objectFit(ImageFit.Contain)
              Column({ space: 3 }) {
                Text('LxMine · 我的收藏').fontSize(15).fontWeight(FontWeight.Medium).fontColor(TEXT)
                Text(this.isLocalLiked(this.huaweiFavoritePickerSong) ? '已在本机「我的收藏」中' : '点击添加到本机「我的收藏」').fontSize(12).fontColor(MUTED)
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              Text(this.isLocalLiked(this.huaweiFavoritePickerSong) ? '移出' : '收藏')
                .fontSize(13).fontWeight(FontWeight.Medium)
                .fontColor(this.isLocalLiked(this.huaweiFavoritePickerSong) ? MUTED : ACCENT)
            }.width('100%').padding(14).onClick(() => {
              const target = this.huaweiFavoritePickerSong;
              if (target) this.likeLocalDirect(target, false);
            })
            ForEach(this.loggedInAccountPlatforms(), (plat: string) => {
              Row({ space: 12 }) {
                Image(this.platformIconFor(plat)).width(26).height(26).borderRadius(6).objectFit(ImageFit.Contain)
                Column({ space: 3 }) {
                  Text(this.platformFavLabel(plat)).fontSize(15).fontWeight(FontWeight.Medium).fontColor(TEXT)
                  Text((this.isSongLikedOnPlatform(this.huaweiFavoritePickerSong!, plat) ? '当前已收藏 · 双向同步云端' : '点击收藏并同步到云端') + (plat === 'hw' && this.huaweiCloudFavoriteHint ? ` · ${this.huaweiCloudFavoriteHint}` : ''))
                    .fontSize(12).fontColor(MUTED)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                Text(this.isSongLikedOnPlatform(this.huaweiFavoritePickerSong!, plat) ? '移出' : '收藏')
                  .fontSize(13).fontWeight(FontWeight.Medium)
                  .fontColor(this.isSongLikedOnPlatform(this.huaweiFavoritePickerSong!, plat) ? MUTED : ACCENT)
              }.width('100%').padding(14).onClick(() => {
                const target = this.huaweiFavoritePickerSong;
                if (target) this.togglePlatformFavoriteBidirectionalAction(plat, target, undefined, false).catch(() => {});
              })
            }, (plat: string) => `favpick:${plat}:${this.huaweiFavoritePickerSong ? songKey(this.huaweiFavoritePickerSong) : ''}:${this.isSongLikedOnPlatform(this.huaweiFavoritePickerSong!, plat)}`)
          }.width('100%').backgroundColor($r('app.color.card_surface')).borderRadius(16)
          Button('全部收藏').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.NORMAL)
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_on_accent'))
            .backgroundColor(ACCENT).width('100%').height(44).borderRadius(22)
            .onClick(() => {
              const target = this.huaweiFavoritePickerSong;
              this.huaweiFavoritePickerSong = null;
              this.showSheet = false;
              if (target) {
                if (!this.isLocalLiked(target)) this.likeLocalDirect(target, true, true);
                const plats = this.loggedInAccountPlatforms();
                for (let i = 0; i < plats.length; i += 1) {
                  if (!this.isSongLikedOnPlatform(target, plats[i])) {
                    this.togglePlatformFavoriteBidirectionalAction(plats[i], target, true, true).catch(() => {});
                  }
                }
                this.notify('已同步收藏到全部已登录平台与本机', 2000);
              }
            })
        }.width('100%').padding(24)
      } else {
        Column({ space: 18 }) {
          Row({ space: 12 }) {
            Text(this.sheet === '平台 Cookie 登录' ? `${platformDisplayName(this.accountTargetPlatform)} · Cookie 登录` : this.sheet).fontSize(24).fontWeight(FontWeight.Bold).fontColor(TEXT)
              .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Button('取消').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.TEXTUAL)
              .backgroundColor(Color.Transparent).systemMaterial(uiMaterial.Material.empty).focusable(false).fontColor(MUTED).enabled(!this.busy).onClick(() => { this.showSheet = false; })
            Button(this.busy ? '处理中…' : this.sheet === '新建歌单' ? '创建' : this.sheet === '重命名歌单' ? '保存' : this.sheet === '导入歌单' ? '导入' : (this.sheet === '平台 Cookie 登录') ? '完成登录' : '添加').attributeModifier(musicButtonPress)
              .buttonStyle(ButtonStyleMode.TEXTUAL).backgroundColor(Color.Transparent).systemMaterial(uiMaterial.Material.empty).focusable(false).fontColor(ACCENT).enabled(!this.busy && !!this.draft.trim())
              .onClick(() => { this.submitSheet(); })
          }.width('100%')
          if (this.error) { Text(this.error).fontColor('#FFB4B4').fontSize(13).width('100%') }
          Text(this.sheet === '导入歌单' ? '粘贴网易云、QQ、酷我、酷狗、汽水的分享内容，或选择 .lxmc / JSON 文件。汽水歌曲播放时匹配同名同歌手版本。' : this.sheet === '添加音源' ? '粘贴 LX 音源脚本，或一次选择多个 .js / .txt 文件。' : this.sheet === '平台 Cookie 登录' ? '粘贴网页版登录 Cookie（网易云需 MUSIC_U、QQ 需 uin 与 qm_keyst、酷狗需 userid 与 token、酷我需 userid 与 websid/kw_token），仅保存在本机。' : '输入歌单名称').fontSize(14).fontColor(MUTED).width('100%')
          if (this.sheet === '新建歌单' && this.loggedInAccountPlatforms().length > 0) {
            Scroll() {
              Row({ space: 8 }) {
                Button('LxMine 本地').attributeModifier(musicButtonPress).fontSize(12)
                  .fontColor(this.createPlaylistTargetPlatform === 'lm' ? $r('app.color.text_on_accent') : TEXT)
                  .backgroundColor(this.createPlaylistTargetPlatform === 'lm' ? ACCENT : '#1A888888')
                  .borderRadius(14).padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .onClick(() => { this.createPlaylistTargetPlatform = 'lm'; })
                ForEach(this.loggedInAccountPlatforms(), (plat: string) => {
                  Button(platformDisplayName(plat)).attributeModifier(musicButtonPress).fontSize(12)
                    .fontColor(this.createPlaylistTargetPlatform === plat ? $r('app.color.text_on_accent') : TEXT)
                    .backgroundColor(this.createPlaylistTargetPlatform === plat ? ACCENT : '#1A888888')
                    .borderRadius(14).padding({ left: 12, right: 12, top: 6, bottom: 6 })
                    .onClick(() => { this.createPlaylistTargetPlatform = plat; })
                }, (plat: string) => `newpl:${plat}`)
              }
            }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
          }
          if (this.sheet === '新建歌单' || this.sheet === '重命名歌单') {
            TextInput({ text: this.draft, placeholder: '歌单名称' }).height(48).fontSize(15)
              .onChange((value: string) => { this.draft = value; })
              .enterKeyType(EnterKeyType.Done).onSubmit(() => { this.submitSheet(); })
          } else {
            TextArea({ text: this.draft, placeholder: '在这里粘贴…' }).height(180)
              .fontSize(15).onChange((value: string) => { this.draft = value; })
          }
          if (this.sheet === '导入歌单') { Button('选择歌单文件').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.NORMAL).fontColor(ACCENT).backgroundColor(Color.Transparent).systemMaterial(musicMaterial()).onClick(() => { this.importFile(false); }) }
          if (this.sheet === '添加音源') { Button('批量导入音源').attributeModifier(musicButtonPress).buttonStyle(ButtonStyleMode.NORMAL).fontColor(ACCENT).backgroundColor(Color.Transparent).systemMaterial(musicMaterial()).onClick(() => { this.importFile(true); }) }
        }.width('100%').padding(24)
      }
    }.width('100%').height((this.sheet === '播放队列' || this.sheet === '更多' || this.sheet === '耳返监听' || this.sheet === '自组声场') ? '100%' : 'auto')
  }
  @LocalBuilder private moreAudioFxSheet() {
    PlayerAudioFxSheet({
      audioFx: this.audioFx,
      spatialSystemActive: this.spatialSystemActive,
      onSelectAudioFx: (value: AudioFxConfig) => {
        this.setPlaybackFx(value);
      },
      onDone: () => { this.moreAudioFxOpen = false; this.maybeReturnToParentSheet(); }
    })
  }
  @LocalBuilder private moreSleepSheet() {
    PlayerSleepTimerSheet({
      sleepMode: this.sleepMode,
      sleepRemainingText: this.sleepRemainingText,
      sleepFinishSong: this.sleepFinishSong,
      onSetSleepTimer: (mode: string, minutes: number) => this.setSleepTimer(mode, minutes),
      onToggleSleepFinishSong: (enabled: boolean) => { this.sleepFinishSong = enabled; this.save(); },
      onDone: () => { this.moreSleepOpen = false; this.maybeReturnToParentSheet(); }
    })
  }
  @LocalBuilder private queueOrderSheet() {
    SongOrderDialog({
      title: '播放队列排序',
      songs: this.queue,
      wide: this.wide,
      statusInset: 0,
      bottomInset: 8,
      onCancel: () => { this.queueOrderOpen = false; this.maybeReturnToParentSheet(); },
      onDone: (keys: string[]) => this.applyQueueOrder(keys)
    })
  }
  @LocalBuilder private scanSheet() {
    LocalScanDialog({
      items: this.scanItems,
      wide: this.wide,
      statusInset: 0,
      bottomInset: 8,
      onCancel: () => this.closeScanDialog(),
      onConfirm: (uris: string[]) => this.confirmScan(uris)
    })
  }
  @LocalBuilder private orderSheet() {
    SongOrderDialog({
      songs: this.orderSongs,
      wide: this.wide,
      statusInset: 0,
      bottomInset: 8,
      onCancel: () => { this.orderOpen = false; },
      onDone: (keys: string[]) => this.applyManualOrder(keys)
    })
  }
  @LocalBuilder private editPlaylistSheet() {
    if (this.openedPlaylist) {
      PlaylistEditDialog({
        initialName: this.openedPlaylist.name,
        songs: this.openedPlaylist.songs ?? [],
        wide: this.wide,
        allowBatchCollect: !this.openedPlaylist.isFavorite,
        statusInset: 0,
        bottomInset: 8,
        onCancel: () => { this.editPlaylistOpen = false; },
        onSave: (nextName: string, remainingSongs: Song[]) => this.saveEditedPlaylist(nextName, remainingSongs),
        onBatchDownload: (chosen: Song[]) => { this.downloadBatch(chosen); },
        onBatchCollect: (chosen: Song[]) => { this.collectSongsBatch(chosen); }
      })
    }
  }
  @LocalBuilder private addToPlaylistSheet() {
    if (this.addToPlaylistTarget !== null) {
      AddToPlaylistSheet({
        song: this.addToPlaylistTarget,
        playlists: this.playlists,
        loggedInPlatforms: this.loggedInAccountPlatforms(),
        selectedPlatform: this.addToPlaylistPlatform,
        bottomInset: 8,
        onSelectPlatform: (platformId: string) => { this.addToPlaylistPlatform = platformId; },
        onSelectPlaylist: (playlist: MusicPlaylist) => { this.commitAddToPlaylist(playlist); },
        onClose: () => { this.closeAddToPlaylist(true); },
      })
    }
  }
  @LocalBuilder private platformSwitchSheet() {
    if (this.switchTargetSong !== null) {
      PlatformSwitchDialog({
        song: this.switchTargetSong,
        contextLabel: this.switchTargetScope === 'queue' ? '播放队列' : this.switchTargetScope === 'player' ? '当前播放' : (this.openedPlaylist?.name ?? '歌单'),
        statusInset: 0,
        bottomInset: 8,
        host: this.host,
        onSelect: (replacement: Song) => { this.applyPlatformSwitch(replacement); this.maybeReturnToParentSheet(); },
        onClose: () => { this.closePlatformSwitch(true); }
      })
    }
  }
  @LocalBuilder private colorPickerSheet() {
    ColorPickerSheet({
      title: this.colorPickerTarget === 'primary'
        ? '选择歌词主色'
        : (this.colorPickerTarget === 'secondary'
          ? '选择歌词辅色'
          : (this.colorPickerTarget === 'desktop-primary' ? '选择桌面歌词主色' : '选择桌面歌词辅色')),
      initialColor: this.colorPickerTarget === 'primary'
        ? this.lyricPrefs.primary
        : (this.colorPickerTarget === 'secondary'
          ? this.lyricPrefs.secondary
          : (this.colorPickerTarget === 'desktop-primary' ? this.desktopLyricColor : this.desktopLyricColor2)),
      wide: this.wide,
      statusInset: 0,
      bottomInset: 8,
      onCancel: () => { this.closeColorPicker(); },
      onConfirm: (hex: string) => {
        if (this.colorPickerTarget === 'primary') {
          this.lyricPrefs = { colorMode: this.lyricPrefs.colorMode, primary: hex, secondary: this.lyricPrefs.secondary, showTranslation: this.lyricPrefs.showTranslation, showRomaji: this.lyricPrefs.showRomaji, scale: this.lyricPrefs.scale ?? 1, lineSpacing: this.lyricPrefs.lineSpacing ?? 1.2, maxLines: this.lyricPrefs.maxLines ?? 0 };
        } else if (this.colorPickerTarget === 'secondary') {
          this.lyricPrefs = { colorMode: this.lyricPrefs.colorMode, primary: this.lyricPrefs.primary, secondary: hex, showTranslation: this.lyricPrefs.showTranslation, showRomaji: this.lyricPrefs.showRomaji, scale: this.lyricPrefs.scale ?? 1, lineSpacing: this.lyricPrefs.lineSpacing ?? 1.2, maxLines: this.lyricPrefs.maxLines ?? 0 };
        } else if (this.colorPickerTarget === 'desktop-primary') {
          this.desktopLyricColor = hex;
        } else {
          this.desktopLyricColor2 = hex;
        }
        this.closeColorPicker();
        this.save();
        this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true);
        this.syncHarmonyPcWallpaperState();
      }
    })
  }
  @LocalBuilder private batchDownloadSheet() {
    if (this.batchDownloadSongs !== null) {
      BatchDownloadSheet({
        title: this.openedPlaylist ? `批量下载 · ${this.openedPlaylist.name}` : '批量下载歌曲',
        songs: this.batchDownloadSongs,
        qualityLabel: qualityLabelForBucket(this.activeQualityBucket(this.batchDownloadSongs[0]), this.effectiveQualityForSong(this.batchDownloadSongs[0])),
        wide: this.wide,
        statusInset: 0,
        bottomInset: 8,
        onCancel: () => { this.closeBatchDownload(); },
        onConfirm: (chosen: Song[]) => {
          this.closeBatchDownload();
          this.downloadBatch(chosen).catch(() => {});
        }
      })
    }
  }
  @LocalBuilder private batchCollectSheet() {
    if (this.batchCollectSongs !== null) {
      BatchCollectSheet({
        title: this.batchCollectTitle,
        songs: this.batchCollectSongs,
        playlists: this.playlists,
        wide: this.wide,
        statusInset: 0,
        bottomInset: 8,
        onCancel: () => { this.closeBatchCollect(); },
        onConfirm: (chosen: Song[], targetPlaylistId: string, newPlaylistName: string) => {
          this.closeBatchCollect();
          this.collectSongsToPlaylist(chosen, targetPlaylistId, newPlaylistName);
        }
      })
    }
  }
  @LocalBuilder private coverPickerSheet() {
    if (this.coverPickerPlaylist !== null) {
      PlaylistCoverSheet({
        playlist: this.coverPickerPlaylist,
        wide: this.wide,
        statusInset: 0,
        bottomInset: 8,
        onCancel: () => { this.closeCoverPicker(); },
        onPickLocal: () => {
          const target = this.coverPickerPlaylist;
          if (target) this.pickLocalPlaylistCover(target).catch(() => {});
        },
        onSelectCover: (cover: string) => {
          const target = this.coverPickerPlaylist;
          if (target) this.applyPlaylistCover(target, cover);
        },
        onResetDefault: () => {
          const target = this.coverPickerPlaylist;
          if (target) this.applyPlaylistCover(target, '');
        }
      })
    }
  }
  private openSettingsPanel(panel: string): void {
    if (this.settingsPanel === 'main' && panel !== 'main') {
      try { this.settingsRestoreOffset = this.settingsScroller.currentOffset().yOffset; } catch (_) {}
    }
    this.settingsPanel = panel;
    if (panel !== 'sync' && this.islandPreviewActive) {
      this.islandPreviewActive = false;
      this.refreshLanHandoffCandidate();
    }
    if (panel === 'huawei') this.selectedAccountTab = 'hw';
    if (panel === 'main') {
      const targetOffset = this.settingsRestoreOffset;
      setTimeout(() => { try { this.settingsScroller.scrollTo({ xOffset: 0, yOffset: targetOffset }); } catch (_) {} }, 32);
    }
  }
  private reloadLyricExtras(): void { if (this.selected && (this.hostReady || this.sourceReady)) this.loadLyrics(this.songInfo(this.selected), this.selected, this.playToken); }
  private updateStageTranslations(): void {
    const grouped = new Map<number, string[]>();
    const lines: LyricLine[] = [];
    if (this.lyricPrefs.showTranslation) lines.push(...alignAuxLyricsToMain(this.lyrics, this.translatedLyrics));
    if (this.lyricPrefs.showRomaji) lines.push(...alignAuxLyricsToMain(this.lyrics, this.romajiLyrics));
    for (const line of lines) {
      const clean = (line.text || '').trim();
      if (!clean || /^[\/\\\-—–_~·•\s]+$/.test(clean)) continue;
      const values = grouped.get(line.timeMs) ?? [];
      if (!values.includes(clean)) values.push(clean);
      grouped.set(line.timeMs, values);
    }
    const result: LyricLine[] = []; grouped.forEach((values: string[], time: number) => result.push({ timeMs: time, text: values.join('\n'), words: [] }));
    this.stageTranslations = result.sort((a: LyricLine, b: LyricLine) => a.timeMs - b.timeMs);
  }
  @Builder private settingsView() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.sourcesOpen) {
        NativeSettings({ onScroll: (offset: number) => this.homeScroll(offset), sources: this.sources, activeId: this.activeId, devices: this.devices, deviceName: this.deviceName, lanSsid: this.lanSsid, quality: this.quality,
          styleName: this.styleName, mode: this.mode, lyricOffset: this.lyricOffset, message: this.message, gripEnabled: this.gripEnabled, gripSupported: this.gripSupported, startupAnimation: this.startupAnimation, resumeOnStartup: this.resumeOnStartup, sourcesOnly: this.sourcesOpen, sourcesReveal: this.sourcesReveal, scroller: this.settingsScroller, contentTop: this.headerHeight(),
          carAvailable: this.carAvailable, carConnected: this.carConnected, carDetail: this.carDetail,
          onImportFile: () => { this.importFile(true); }, onImportText: () => this.openSheet('添加音源'),
          onActivate: (source: SyncSourcePayload) => { this.activate(source); }, onRemove: (source: SyncSourcePayload) => this.removeSource(source),
          onSend: (device: LanDevice) => { this.send(device); }, onQuality: (value: string) => { this.applyQuality(value, true); },
          onStyle: (value: string) => { this.styleName = value; this.save(); }, onMode: (value: string) => { this.mode = value; if (value === '随机播放') this.resetShuffleState(this.selected ? songKey(this.selected) : undefined); this.save(); },
          onGrip: (value: boolean) => { this.gripEnabled = value; this.foregroundChanged(); this.save(); },
          onResumeOnStartup: (value: boolean) => { this.resumeOnStartup = value; this.save(); },
          onStartupAnimation: (value: boolean) => { this.startupAnimation = value; if (!value) this.intro = false; this.save(); },
          onOpenSources: () => { this.openSources(); },
          onOffset: (value: number) => { this.lyricOffset = value; this.player.setLyricOffset(value); this.save(); } })
          .padding({ left: this.wide ? 32 : 20, right: this.wide ? 32 : 20 })
          .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ x: 36 })).animation({ curve: curves.springMotion(0.36, 0.94) }))
      } else {
        AlignedSettings({ panel: this.settingsPanel, sideInset: this.wide ? 32 : 20, sources: this.sources, activeId: this.activeId, quality: this.quality, qualityPrefsJson: this.qualityPrefsJson, hwQualityReset: this.hwQualityReset, activeQualityBucket: this.activeQualityBucket(), mode: this.mode, styleName: this.styleName, resolvedStyleLabel: this.resolvedStyleLabel(), audioFx: this.audioFx, autoMixEnabled: this.autoMixEnabled, playPauseFadeEnabled: this.playPauseFadeEnabled, stageResetCameraOnSong: this.stageResetCameraOnSong, stageBgOpacity: this.stageBgOpacity, stageBgMode: this.stageBgMode, stageBgBlur: this.stageBgBlur, stageBgScale: this.stageBgScale, stageBgCustom: this.stageBgImage.length > 0, pageBgOpacity: this.pageBgOpacity, pageBgMode: this.pageBgMode, pageBgBlur: this.pageBgBlur, pageBgScale: this.pageBgScale, pageBgCustom: this.pageBgImage.length > 0, appearance: this.appearance,
        showBoostImmersive: !this.nativeExquisiteMaterial, boostImmersive: this.boostImmersive, materialLevelLabel: nativeMaterialLevelLabel(),
        bluetoothCarLyricsEnabled: this.bluetoothCarLyricsEnabled, bluetoothCarLyricsMode: this.bluetoothCarLyricsMode, bluetoothAudioConnected: this.bluetoothAudioConnected,
        startupAnimation: this.startupAnimation, resumeOnStartup: this.resumeOnStartup, downloadSyncLyrics: this.downloadSyncLyrics, gripEnabled: this.gripEnabled, gripSupported: this.gripSupported,
        allowLandscapeLocked: this.allowLandscapeLocked, mixWithOthers: this.mixWithOthers, refreshAlgoDoubleTap: this.refreshAlgoDoubleTap, lanAutoSync: this.lanAutoSync, lanHandoffEnabled: this.lanHandoffEnabled, islandAlign: this.islandAlign, islandWidthDelta: this.islandWidthDelta, islandHeightDelta: this.islandHeightDelta, islandOffsetX: this.islandOffsetX, islandOffsetY: this.islandOffsetY, islandPreviewActive: this.islandPreviewActive, trustCircleTransitive: this.trustCircleTransitive, lanLocalAddress: this.lanLocalAddress, carDetail: this.carDetail,
        completedDownloads: this.downloadItems.filter((item: MusicDownload) => item.state === 'complete').length, downloadDetail: this.downloadSummaryDetail(), dislikedCount: this.uniqueDislikedCount(), blockedArtistsCount: this.blockedArtists.length, hiddenHomeSectionsJson: this.hiddenHomeSectionsJson, devices: this.devices, trustedDevices: this.trustedDevices, lanSsid: this.lanSsid, soundfieldSummary: soundfieldSummaryText(this.soundfieldState), message: this.message,
        lyrics: this.lyricPrefs, lyricOffset: this.lyricOffset, previewPrimary: lyricPrimary(this.lyricPrefs, this.coverColors), previewSecondary: lyricSecondary(this.lyricPrefs, this.coverColors),
        previewText: this.lyrics.find((line: LyricLine) => line.timeMs <= this.positionMs)?.text || '音乐在这里，与你相遇', contentTop: this.headerHeight(), updateChecking: this.updateChecking,
        isHarmonyPc: isHarmonyPc(), volume: this.volume, desktopLyrics: this.desktopLyrics, desktopLyricsLocked: this.desktopLyricsLocked,
        desktopLyricShowTranslation: this.desktopLyricShowTranslation, desktopLyricShowRomaji: this.desktopLyricShowRomaji, desktopLyricsScrollToken: this.desktopLyricsScrollToken,
        mobileDesktopLyrics: this.mobileDesktopLyrics, mobileDesktopLyricsLocked: this.mobileDesktopLyricsLocked, mobileDesktopLyricsSupported: this.mobileDesktopLyricsSupported,
        desktopLyricSize: this.desktopLyricSize, desktopLyricLines: this.desktopLyricLines,
        desktopLyricColorMode: this.desktopLyricColorMode, desktopLyricColor: this.desktopLyricColor, desktopLyricColor2: this.desktopLyricColor2,
        desktopPreviewPrimary: this.desktopLyricPrimaryColor(), desktopPreviewSecondary: this.desktopLyricSecondaryColor(),
        wallpaperMode: this.wallpaperMode, wallpaperBgOpacity: this.wallpaperBgOpacity, wallpaperOverallOpacity: this.wallpaperOverallOpacity, spatialSystemActive: this.spatialSystemActive, shortcutsEnabled: this.shortcutsEnabled, shortcuts: this.shortcuts,
        huaweiStatus: this.huaweiStatus, huaweiSummary: this.huaweiSummaryDetail(),
        accountsStatus: this.accountsStatus, accountsSummary: this.accountsSummaryDetail(), accountSyncingPlatform: this.accountSyncingPlatform,
        selectedAccountTab: this.selectedAccountTab,
        onAccountVipPriority: (value: boolean) => { this.updateAccountVipPriorityAction(value).catch(() => {}); },
        onAccountMergeFavorites: (value: boolean) => { this.updateAccountMergeFavoritesAction(value).catch(() => {}); },
        onAccountMergeRecent: (value: boolean) => { this.updateAccountMergeRecentAction(value).catch(() => {}); },
        onAccountScrobble: (value: boolean) => {
          this.accountsStatus = platformAccounts.updateSettings(undefined, undefined, undefined, value);
          this.notify(value ? '已开启听歌时长上报至原平台' : '已关闭听歌时长上报', 1800);
        },
        onAccountMergeDuplicates: (value: boolean) => {
          this.accountsStatus = platformAccounts.updateSettings(undefined, undefined, undefined, undefined, value);
          this.displayFavMemoKey = '';
          this.displayPlaylistsMemoKey = '';
          if (this.openedPlaylist?.isFavorite) {
            const cur = this.openedPlaylist;
            this.openedPlaylist = {
              id: cur.id, name: cur.name, kind: cur.kind, songs: this.displayFavoriteSongs(),
              songIds: cur.songIds, pcTracks: cur.pcTracks, customCover: cur.customCover,
              createdAt: cur.createdAt, updatedAt: cur.updatedAt, isFavorite: cur.isFavorite,
              warning: cur.warning, preserveQueue: cur.preserveQueue,
            };
          }
          this.notify(value ? '已开启多平台同名歌曲去重合并' : '已关闭同名歌曲去重合并', 1800);
        },
        onAccountPreferredPlatform: (value: string) => {
          this.accountsStatus = platformAccounts.updateSettings(undefined, undefined, undefined, undefined, undefined, value);
          this.displayFavMemoKey = '';
          this.displayPlaylistsMemoKey = '';
          if (this.openedPlaylist?.isFavorite) {
            const cur = this.openedPlaylist;
            this.openedPlaylist = {
              id: cur.id, name: cur.name, kind: cur.kind, songs: this.displayFavoriteSongs(),
              songIds: cur.songIds, pcTracks: cur.pcTracks, customCover: cur.customCover,
              createdAt: cur.createdAt, updatedAt: cur.updatedAt, isFavorite: cur.isFavorite,
              warning: cur.warning, preserveQueue: cur.preserveQueue,
            };
          }
          const labels: Record<string, string> = { '': '自动', 'hw': '华为音乐', 'tx': 'QQ 音乐', 'wy': '网易云音乐', 'kg': '酷狗音乐', 'kw': '酷我音乐' };
          this.notify(`优先播放平台已设为：${labels[value] ?? '自动'}`, 1800);
        },
        onAccountSyncOption: (platform: string, key: string, value: boolean) => { this.updateAccountSyncOptionAction(platform, key, value); },
        onAccountWebLogin: (platform: string) => { this.openAccountWebLoginSheet(platform); },
        onAccountCookieLogin: (platform: string) => { this.accountTargetPlatform = platform; this.openSheet('平台 Cookie 登录'); },
        onAccountSync: (platform: string) => { this.syncPlatformAccountAction(platform).catch(() => {}); },
        onAccountRefresh: (platform: string) => { this.refreshPlatformAccountAction(platform).catch(() => {}); },
        onAccountLogout: (platform: string) => { this.logoutPlatformAccountAction(platform); },
        onHuaweiSaveConfig: (next: HuaweiMusicConfig, toast: string) => { this.saveHuaweiConfigAction(next, toast).catch(() => {}); },
        onHuaweiRefreshMembership: () => { this.refreshHuaweiMembershipAction().catch(() => {}); },
        onHuaweiSync: () => { this.syncHuaweiLibraryAction(false).catch(() => {}); },
        onHuaweiLogout: () => { this.logoutHuaweiAccountAction().catch(() => {}); },
        scroller: this.settingsScroller,
        onCheckUpdate: () => { if (!isStoreEdition()) this.checkAppUpdate(false).catch(() => {}); },
        onRefreshQuality: (bucket: string) => { this.refreshQualityOptions(bucket); },
        onQualityForBucket: (bucket: string, value: string) => { this.applyQuality(value, true, bucket); },
        onOpenSoundfield: () => { this.returnSheetAfterSub = ''; this.openSheet('自组声场'); },
        onVolume: (value: number) => { this.applyVolume(value); },
        onBoostImmersive: (value: boolean) => {
          this.boostImmersive = !this.nativeExquisiteMaterial && value;
          AppStorage.setOrCreate('lxmineBoostImmersive', this.boostImmersive);
          logMaterialCapabilities(this.boostImmersive);
          this.persist().catch(() => {});
          this.notify(this.boostImmersive ? '已开启强化沉浸光感（EXQUISITE 满血材质）' : '已恢复设备默认沉浸材质', 2200);
        },
        onBluetoothCarLyrics: (value: boolean) => {
          this.bluetoothCarLyricsEnabled = value;
          this.player.setBluetoothCarLyrics(value, this.bluetoothCarLyricsMode);
          this.save();
          this.notify(
            value
              ? (this.bluetoothAudioConnected
                ? '蓝牙车载歌词已开启（已检测到蓝牙音频，播放时自动同步）'
                : '蓝牙车载歌词已开启（连接车载蓝牙后自动同步）')
              : '蓝牙车载歌词已关闭',
            2400,
          );
        },
        onBluetoothCarLyricsMode: (value: string) => {
          this.bluetoothCarLyricsMode = (value === 'artist' || value === 'combined') ? value : 'title';
          this.player.setBluetoothCarLyrics(this.bluetoothCarLyricsEnabled, this.bluetoothCarLyricsMode);
          this.save();
        },
        onPickPrimaryColor: () => { this.openColorPicker('primary'); },
        onPickSecondaryColor: () => { this.openColorPicker('secondary'); },
        onShortcutsEnabled: (value: boolean) => { this.shortcutsEnabled = value; this.save(); },
        onShortcutChange: (actionId: string, combo: string) => {
          const next: Record<string, string> = {};
          const ks = Object.keys(this.shortcuts);
          for (const k of ks) next[k] = this.shortcuts[k];
          next[actionId] = combo;
          this.shortcuts = next;
          this.save();
        },
        onResetShortcuts: () => { this.shortcuts = defaultShortcutBindings(); this.save(); this.notify('已恢复默认快捷键', 1500); },
        onDesktopLyrics: (value: boolean) => {
          this.applyHarmonyPcDesktopLyrics(value);
        },
        onDesktopLyricsLocked: (value: boolean) => {
          this.applyHarmonyPcDesktopLyricsLocked(value);
        },
        onDesktopLyricShowTranslation: (value: boolean) => {
          this.desktopLyricShowTranslation = value;
          this.save();
          this.pushSessionLyrics();
          if (this.desktopLyrics && !this.desktopLyricBounds) {
            const auxCount = (this.desktopLyricShowTranslation ? 1 : 0) + (this.desktopLyricShowRomaji ? 1 : 0);
            this.pcWindow.resizeDesktopLyricsForLines(this.desktopLyricLines, auxCount).catch(() => {});
          }
          this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true);
        },
        onDesktopLyricShowRomaji: (value: boolean) => {
          this.desktopLyricShowRomaji = value;
          this.save();
          this.pushSessionLyrics();
          if (this.desktopLyrics && !this.desktopLyricBounds) {
            const auxCount = (this.desktopLyricShowTranslation ? 1 : 0) + (this.desktopLyricShowRomaji ? 1 : 0);
            this.pcWindow.resizeDesktopLyricsForLines(this.desktopLyricLines, auxCount).catch(() => {});
          }
          this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true);
        },
        onMobileDesktopLyrics: (value: boolean) => {
          this.applyMobileDesktopLyrics(value);
        },
        onMobileDesktopLyricsLocked: (value: boolean) => {
          this.applyMobileDesktopLyricsLocked(value);
        },
        onDesktopLyricSize: (value: number) => {
          this.desktopLyricSize = Math.max(0.72, Math.min(1.55, Math.round(value * 100) / 100));
          this.scheduleSave();
          this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true);
        },
        onDesktopLyricLines: (value: number) => {
          this.desktopLyricLines = [1, 2, 3, 5].includes(Math.round(value)) ? Math.round(value) : 3;
          this.save();
          if (this.desktopLyrics && !this.desktopLyricBounds) {
            const auxCount = (this.desktopLyricShowTranslation ? 1 : 0) + (this.desktopLyricShowRomaji ? 1 : 0);
            this.pcWindow.resizeDesktopLyricsForLines(this.desktopLyricLines, auxCount).catch(() => {});
          }
          this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true);
        },
        onDesktopLyricColorMode: (value: string) => {
          if (['cover-solid', 'cover-gradient', 'custom-solid', 'custom-gradient'].includes(value)) {
            this.desktopLyricColorMode = value;
            this.save();
            this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true);
          }
        },
        onPickDesktopPrimaryColor: () => { this.openColorPicker('desktop-primary'); },
        onPickDesktopSecondaryColor: () => { this.openColorPicker('desktop-secondary'); },
        onWallpaperMode: (value: boolean) => { this.toggleHarmonyPcWallpaper(value); },
        onWallpaperBgOpacity: (value: number) => {
          this.wallpaperBgOpacity = Math.max(0, Math.min(1, value));
          this.scheduleSave();
          this.syncHarmonyPcWallpaperState();
        },
        onWallpaperOverallOpacity: (value: number) => {
          this.wallpaperOverallOpacity = Math.max(0.25, Math.min(1, value));
          this.scheduleSave();
          this.syncHarmonyPcWallpaperState();
        },
        onScroll: (offset: number) => this.homeScroll(offset), onOpenSources: () => this.openSources(), onPanel: (panel: string) => this.openSettingsPanel(panel),
        onDownloads: () => this.openDownloads('设置'),
        onSend: (device: LanDevice) => this.send(device), onPair: (device: LanDevice) => { this.pairDevice(device); }, onRemoveTrusted: (id: string) => { this.removeTrustedDevice(id); }, onSendDirect: (target: string) => { this.sendDirect(target); },
        onLanAutoSync: (value: boolean) => {
          this.lanAutoSync = value;
          this.syncServer.setAutoSync(value);
          this.discovery?.setAutoSync(value);
          this.save();
          if (value) {
            this.autoSyncExchanged.clear();
            this.discovery?.announceNow();
            this.scheduleAutoSyncReconcile(250, true);
          }
        },
        systemHandoff: this.systemHandoff, handoffNoticeBlocked: this.handoffNoticeBlocked,
        onHandoffPresentation: (value: string) => { this.selectHandoffPresentation(value === 'system').catch(() => {}); },
        onLanHandoffEnabled: (value: boolean) => {
          this.lanHandoffEnabled = value;
          if (!value && this.islandPreviewActive) this.islandPreviewActive = false;
          this.save();
          this.refreshLanHandoffCandidate();
        },
        onIslandAlign: (value: string) => {
          this.islandAlign = (value === 'left' || value === 'center' || value === 'right') ? value : 'auto';
          if (this.lanHandoffEnabled && !this.lanHandoffPeers.length) this.islandPreviewActive = true;
          this.save();
          this.refreshLanHandoffCandidate();
        },
        onIslandWidthDelta: (value: number) => {
          this.islandWidthDelta = Math.max(-40, Math.min(120, Math.round(value)));
          if (this.lanHandoffEnabled && !this.lanHandoffPeers.length) {
            this.islandPreviewActive = true;
            this.refreshLanHandoffCandidate();
          }
          this.scheduleSave();
        },
        onIslandHeightDelta: (value: number) => {
          this.islandHeightDelta = Math.max(-8, Math.min(24, Math.round(value)));
          if (this.lanHandoffEnabled && !this.lanHandoffPeers.length) {
            this.islandPreviewActive = true;
            this.refreshLanHandoffCandidate();
          }
          this.scheduleSave();
        },
        onIslandOffsetX: (value: number) => {
          this.islandOffsetX = Math.max(-80, Math.min(80, Math.round(value)));
          if (this.lanHandoffEnabled && !this.lanHandoffPeers.length) {
            this.islandPreviewActive = true;
            this.refreshLanHandoffCandidate();
          }
          this.scheduleSave();
        },
        onIslandOffsetY: (value: number) => {
          this.islandOffsetY = Math.max(-16, Math.min(40, Math.round(value)));
          if (this.lanHandoffEnabled && !this.lanHandoffPeers.length) {
            this.islandPreviewActive = true;
            this.refreshLanHandoffCandidate();
          }
          this.scheduleSave();
        },
        onIslandPreview: (active: boolean) => {
          this.islandPreviewActive = active && this.lanHandoffEnabled;
          this.refreshLanHandoffCandidate();
        },
        onIslandReset: () => { this.resetIslandPrefs(); },
        onTrustCircleTransitive: (value: boolean) => {
          this.setTrustCircleTransitive(value);
        },
        onQuality: (value: string) => { this.applyQuality(value, true); },
        onMode: (value: string) => { this.mode = value; if (value === '随机播放') this.resetShuffleState(this.selected ? songKey(this.selected) : undefined); this.refreshAutoMixPlan(); this.save(); },
        onStyle: (value: string) => { this.styleName = value; this.save(); this.syncHarmonyPcWallpaperState(); },
        onAudioFx: (value: AudioFxConfig) => { this.setPlaybackFx(value); },
        onAutoMix: (value: boolean) => { this.autoMixEnabled = value; if (!value) this.player.cancelAutoMix(); this.refreshAutoMixPlan(); this.save(); },
        onPlayPauseFade: (value: boolean) => { this.playPauseFadeEnabled = value; this.player.setPlayPauseFade(value); this.save(); },
        onStageResetCameraOnSong: (value: boolean) => { this.stageResetCameraOnSong = value; this.save(); this.syncHarmonyPcWallpaperState(); },
        onStageBgOpacity: (value: number) => { this.stageBgOpacity = Math.max(0, Math.min(1, value)); this.scheduleSave(); this.syncHarmonyPcWallpaperState(); },
        onStageBgMode: (value: string) => { this.stageBgMode = normalizeBgMode(value); this.save(); this.syncHarmonyPcWallpaperState(); },
        onStageBgBlur: (value: number) => { this.stageBgBlur = Math.max(0, Math.min(24, Math.round(value))); this.scheduleSave(); this.syncHarmonyPcWallpaperState(); },
        onStageBgScale: (value: number) => { this.stageBgScale = Math.max(1.0, Math.min(1.6, value)); this.scheduleSave(); this.syncHarmonyPcWallpaperState(); },
        onPickStageBgImage: () => { this.pickStageBgImage().then(() => this.syncHarmonyPcWallpaperState()).catch(() => {}); },
        onClearStageBgImage: () => { this.clearStageBgImage(); this.syncHarmonyPcWallpaperState(); },
        onPageBgOpacity: (value: number) => { this.pageBgOpacity = Math.max(0.1, Math.min(0.85, value)); this.scheduleSave(); },
        onPageBgMode: (value: string) => { this.pageBgMode = normalizeBgMode(value); this.save(); },
        onPageBgBlur: (value: number) => { this.pageBgBlur = Math.max(0, Math.min(24, Math.round(value))); this.scheduleSave(); },
        onPageBgScale: (value: number) => { this.pageBgScale = Math.max(1.0, Math.min(1.6, value)); this.scheduleSave(); },
        onPickPageBgImage: () => { this.pickPageBgImage().catch(() => {}); },
        onClearPageBgImage: () => { this.clearPageBgImage(); },
        onAppearance: (value: string) => { this.appearance = value; this.save(); this.syncHarmonyPcWallpaperState(); },
        onResume: (value: boolean) => { this.resumeOnStartup = value; this.save(); },
        onDownloadSyncLyrics: (value: boolean) => {
          this.downloadSyncLyrics = value;
          this.downloads.syncLyricsEnabled = value;
          this.save();
        }, onStartup: (value: boolean) => { this.startupAnimation = value; this.save(); },
        onGrip: (value: boolean) => { this.gripEnabled = value; this.foregroundChanged(); this.save(); },
        onAllowLandscapeLocked: (value: boolean) => { this.allowLandscapeLocked = value; this.applyOrientation(this.showPlayer); this.save(); },
        onMixWithOthers: (value: boolean) => { this.mixWithOthers = value; this.player.setMixWithOthers(value); this.save(); },
        onRefreshAlgoDoubleTap: (value: boolean) => { this.refreshAlgoDoubleTap = value; this.save(); },
        onClearDisliked: () => { this.dislikedKeys = []; this.save(); this.notify('已清空不感兴趣屏蔽列表', 1800); },
        onManageBlockedArtists: () => { this.blockedArtistsOpen = true; },
        onToggleHomeSection: (id: string, visible: boolean) => this.setHomeSectionVisible(id, visible),
        onColorMode: (value: string) => {
          this.lyricPrefs = { colorMode: value, primary: this.lyricPrefs.primary, secondary: this.lyricPrefs.secondary, showTranslation: this.lyricPrefs.showTranslation, showRomaji: this.lyricPrefs.showRomaji, scale: this.lyricPrefs.scale ?? 1, lineSpacing: this.lyricPrefs.lineSpacing ?? 1.2, maxLines: this.lyricPrefs.maxLines ?? 0 };
          this.save(); this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true); this.syncHarmonyPcWallpaperState();
        },
        onPrimary: (value: string) => {
          this.lyricPrefs = { colorMode: this.lyricPrefs.colorMode, primary: value, secondary: this.lyricPrefs.secondary, showTranslation: this.lyricPrefs.showTranslation, showRomaji: this.lyricPrefs.showRomaji, scale: this.lyricPrefs.scale ?? 1, lineSpacing: this.lyricPrefs.lineSpacing ?? 1.2, maxLines: this.lyricPrefs.maxLines ?? 0 };
          this.save(); this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true); this.syncHarmonyPcWallpaperState();
        },
        onSecondary: (value: string) => {
          this.lyricPrefs = { colorMode: this.lyricPrefs.colorMode, primary: this.lyricPrefs.primary, secondary: value, showTranslation: this.lyricPrefs.showTranslation, showRomaji: this.lyricPrefs.showRomaji, scale: this.lyricPrefs.scale ?? 1, lineSpacing: this.lyricPrefs.lineSpacing ?? 1.2, maxLines: this.lyricPrefs.maxLines ?? 0 };
          this.save(); this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true); this.syncHarmonyPcWallpaperState();
        },
        onTranslation: (value: boolean) => {
          this.lyricPrefs = { colorMode: this.lyricPrefs.colorMode, primary: this.lyricPrefs.primary, secondary: this.lyricPrefs.secondary, showTranslation: value, showRomaji: this.lyricPrefs.showRomaji, scale: this.lyricPrefs.scale ?? 1, lineSpacing: this.lyricPrefs.lineSpacing ?? 1.2, maxLines: this.lyricPrefs.maxLines ?? 0 };
          this.desktopLyricShowTranslation = value;
          this.updateStageTranslations(); this.pushSessionLyrics(); this.save(); if (value && !this.translatedLyrics.length) this.reloadLyricExtras(); this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true); this.syncHarmonyPcWallpaperState();
        },
        onRomaji: (value: boolean) => {
          this.lyricPrefs = { colorMode: this.lyricPrefs.colorMode, primary: this.lyricPrefs.primary, secondary: this.lyricPrefs.secondary, showTranslation: this.lyricPrefs.showTranslation, showRomaji: value, scale: this.lyricPrefs.scale ?? 1, lineSpacing: this.lyricPrefs.lineSpacing ?? 1.2, maxLines: this.lyricPrefs.maxLines ?? 0 };
          this.desktopLyricShowRomaji = value;
          this.updateStageTranslations(); this.pushSessionLyrics(); this.save(); if (value && !this.romajiLyrics.length) this.reloadLyricExtras(); this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true); this.syncHarmonyPcWallpaperState();
        },
        onScale: (value: number) => {
          const next = Math.max(0.55, Math.min(1.5, Math.round(value * 100) / 100));
          this.lyricPrefs = { colorMode: this.lyricPrefs.colorMode, primary: this.lyricPrefs.primary, secondary: this.lyricPrefs.secondary, showTranslation: this.lyricPrefs.showTranslation, showRomaji: this.lyricPrefs.showRomaji, scale: next, lineSpacing: this.lyricPrefs.lineSpacing ?? 1.2, maxLines: this.lyricPrefs.maxLines ?? 0 };
          this.scheduleSave();
          this.syncHarmonyPcWallpaperState();
        },
        onLineSpacing: (value: number) => {
          const next = Math.max(0.85, Math.min(1.8, Math.round(value * 100) / 100));
          this.lyricPrefs = { colorMode: this.lyricPrefs.colorMode, primary: this.lyricPrefs.primary, secondary: this.lyricPrefs.secondary, showTranslation: this.lyricPrefs.showTranslation, showRomaji: this.lyricPrefs.showRomaji, scale: this.lyricPrefs.scale ?? 1, lineSpacing: next, maxLines: this.lyricPrefs.maxLines ?? 0 };
          this.scheduleSave();
          this.syncHarmonyPcWallpaperState();
        },
        onMaxLines: (value: number) => {
          const next = Math.max(0, Math.min(10, Math.round(value)));
          this.lyricPrefs = { colorMode: this.lyricPrefs.colorMode, primary: this.lyricPrefs.primary, secondary: this.lyricPrefs.secondary, showTranslation: this.lyricPrefs.showTranslation, showRomaji: this.lyricPrefs.showRomaji, scale: this.lyricPrefs.scale ?? 1, lineSpacing: this.lyricPrefs.lineSpacing ?? 1.2, maxLines: next };
          this.save();
          this.syncHarmonyPcWallpaperState();
        },
        onOffset: (value: number) => { this.lyricOffset = value; this.player.setLyricOffset(value); this.scheduleSave(); this.syncHarmonyPcDesktopLyrics(this.livePositionMs, true); this.syncHarmonyPcWallpaperState(); } })
          .transition(this.sourcesVisited
            ? TransitionEffect.OPACITY.combine(TransitionEffect.translate({ x: -24 })).animation({ curve: curves.springMotion(0.46, 0.84) })
            : TransitionEffect.IDENTITY)
      }
    }.width('100%').height('100%')
  }
  @LocalBuilder private playbackStage(slot: string) {
      if (this.stageMounted && (slot === 'plain' ? this.plainStageMounted : (slot === 'folia' ? this.foliaStageMounted : this.mineStageMounted))) {
        MineRadioStage({
          song: this.selected ?? this.stagePlaceholder,
          audioUrl: this.playbackUrl,
          lines: this.lyrics,
          translationLines: this.stageTranslations,
          lyricColorMode: this.lyricPrefs.colorMode.endsWith('gradient') ? 'custom-gradient' : 'custom-solid',
          lyricPrimary: lyricPrimary(this.lyricPrefs, this.coverColors),
          lyricSecondary: lyricSecondary(this.lyricPrefs, this.coverColors),
          mode: slot === 'plain' ? 'off' : (slot === 'folia' ? this.lastFoliaStyle : this.lastMineStyle),
          light: this.stageLight(),
          bgImage: this.stageBgImage,
          bgOpacity: this.stageBgOpacity,
          bgMode: this.stageBgMode,
          bgBlur: this.stageBgBlur,
          bgScale: this.stageBgScale,
          duration: this.duration,
          lyricOffset: this.lyricOffset,
          lyricScale: this.lyricPrefs.scale ?? 1,
          lyricLineSpacing: this.lyricPrefs.lineSpacing ?? 1.2,
          lyricMaxLines: this.lyricPrefs.maxLines ?? 0,
          resetCameraOnSong: this.stageResetCameraOnSong,
          playing: (this.playing || this.stageFadingOut) && this.foreground,
          positionMs: this.stageClockMs,
          getLivePositionMs: () => this.livePositionMs,
          topInset: Math.min(this.statusInset + 72, Math.round(this.viewportHeight * 0.22)),
          bottomInset: Math.min(this.bottomInset + 164, Math.round(this.viewportHeight * 0.34)),
          visible: this.stageSlotVisible(slot),
          detail: this.showPlayer,
          wide: this.wide,
          vocalCancelActive: this.vocalCancelEngaged() && (
            slot === 'plain'
              ? (this.effectiveStyleName() === 'off' || this.dynamicStageFailed)
              : (this.effectiveStyleName() !== 'off' && !this.dynamicStageFailed && (slot === 'folia') === this.effectiveStyleName().startsWith('folia-'))
          ),
          vocalGain: this.earMonitorState.vocalVolume,
          interactive: this.stageSlotVisible(slot),
          onSeek: (time: number) => this.seekToPosition(time),
          onVisualReady: () => {
            if (slot === 'mine') this.mineStageReady = true;
            else if (slot === 'folia') this.foliaStageReady = true;
            this.syncDynamicStageReady();
          },
          onImmersiveToggle: (show: boolean) => this.toggleStageControls(show),
          onDegraded: () => {
            this.mineStageReady = false; this.foliaStageReady = false; this.dynamicStageReady = false;
            this.dynamicStageFailed = true; this.mineStageMounted = false; this.foliaStageMounted = false; this.plainStageMounted = true;
            this.syncTimelineStageDark();
            this.notify('图形资源暂不可用，已临时使用纯文字歌词');
          }
        })
          .opacity(this.stageSlotVisible(slot) ? (slot === 'plain' || (slot === 'folia' ? this.foliaStageReady : this.mineStageReady) ? 1 : 0.001) : 0)
          .hitTestBehavior(this.stageSlotVisible(slot) ? HitTestMode.Default : HitTestMode.None)
          .onTouch((event: TouchEvent) => {
            if (this.stageSlotVisible(slot)) this.stageGestureTouch(event);
          })
      }
  }
  @LocalBuilder private rootTabContent() {
    Stack({ alignContent: Alignment.Bottom }) {
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.tab === '发现') {
          Column() { this.discover() }
            .width('100%').height('100%')
            .padding({ left: this.searchOpen ? 20 : 0, right: this.searchOpen ? 20 : 0 })
            .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 16 })).animation({ curve: curves.springMotion(0.46, 0.8) }))
        } else if (this.tab === '随心听') {
          Column() { this.roamView() }
            .width('100%').height('100%')
            .padding({ left: this.wide ? 32 : 20, right: this.wide ? 32 : 20 })
            .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 18 })).animation({ curve: curves.springMotion(0.46, 0.82) }))
        } else if (this.tab === '资料库') {
          Stack({ alignContent: Alignment.TopStart }) {
            if (this.downloadsOpen) {
              DownloadsView({
                onScroll: (offset: number) => this.homeScroll(offset),
                items: this.downloadItems,
                contentTop: this.headerHeight(),
                syncLyricsEnabled: this.downloadSyncLyrics,
                onToggleSyncLyrics: (value: boolean) => {
                  this.downloadSyncLyrics = value;
                  this.downloads.syncLyricsEnabled = value;
                  this.save();
                  this.notify(value ? '已开启：下载音乐同步保存 .lrc 歌词' : '已关闭：下载音乐不同步下歌词', 1800);
                },
                onExport: (item: MusicDownload) => { this.exportDownload(item); },
                onBatchExport: (items: MusicDownload[]) => { this.exportDownloadsBatch(items); },
                onPlay: (song: Song) => this.playSong(song, this.downloadItems.filter((item: MusicDownload) => item.state === 'complete').map((item: MusicDownload) => item.song)),
                onCancel: (id: string) => { this.downloads.cancel(id).catch((error: Error) => { this.error = error.message; }); },
                onPause: (id: string) => { this.downloads.pause(id); },
                onResume: (id: string) => { this.downloads.resume(id); },
                onPrioritize: (id: string) => { this.downloads.prioritize(id); },
                onPauseAll: () => { this.downloads.pauseAll(); },
                onResumeAll: () => { this.downloads.resumeAll(); },
                onRetryFailed: () => { this.downloads.retryFailed(); },
                onDelete: (ids: string[], deleteSourceFile: boolean) => { this.deleteDownloads(ids, deleteSourceFile); }
              })
                .padding({ left: this.wide ? 32 : 20, right: this.wide ? 32 : 20 })
                .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ x: 36 })).animation({ curve: curves.springMotion(0.36, 0.94) }))
            } else {
              this.library()
            }
          }
            .width('100%').height('100%')
            .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 18 })).animation({ curve: curves.springMotion(0.46, 0.82) }))
        } else {
          Column() { this.settingsView() }
            .width('100%').height('100%')
            .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 18 })).animation({ curve: curves.springMotion(0.46, 0.82) }))
        }
      }.width('100%').height('100%')
        .linearGradientBlur(28, { fractionStops: this.topBlurStops(this.topBlurZoneHeight()), direction: GradientDirection.Bottom })
    }.width('100%').height('100%')
      // 全主页面统一（发现 / 随心听 / 资料库 / 设置）与随心听完全一致的手指纵向拖曳切换一栏/两栏：
      // 仅响应真实手指滑动方向，滚到底部或顶部松手回弹绝不误触回切！
      .parallelGesture(
        PanGesture({ direction: PanDirection.Vertical, distance: 8 })
          .onActionStart(() => {
            this.dockPanLastY = 0;
            this.dockPanTravel = 0;
          })
          .onActionUpdate((event: GestureEvent) => {
            if (this.showPlayer || this.secondaryDock() || this.searchOpen) return;
            const dy = event.offsetY - this.dockPanLastY;
            this.dockPanLastY = event.offsetY;
            if (Math.abs(dy) < 0.5) return;
            const travelDelta = -dy;
            if (this.dockPanTravel !== 0 && (travelDelta > 0) !== (this.dockPanTravel > 0)) {
              this.dockPanTravel = 0;
            }
            this.dockPanTravel += travelDelta;
            if (this.dockPanTravel > 36 && !this.dockCollapsed) {
              this.dockPanTravel = 0;
              this.getUIContext().animateTo({ curve: curves.springMotion(0.42, 0.9) }, () => {
                this.dockCollapsed = true;
              });
            } else if (this.dockPanTravel < -36 && this.dockCollapsed) {
              this.dockPanTravel = 0;
              this.getUIContext().animateTo({ curve: curves.springMotion(0.42, 0.9) }, () => {
                this.dockCollapsed = false;
              });
            }
          })
          .onActionEnd(() => {
            this.dockPanLastY = 0;
            this.dockPanTravel = 0;
          })
          .onActionCancel(() => {
            this.dockPanLastY = 0;
            this.dockPanTravel = 0;
          })
      )
  }
  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.showPlayer && !this.commentsOpen) {
        AmbientBackdrop({ playing: this.playing, styleName: this.dynamicStageFailed ? 'off' : this.effectiveStyleName(), coverUrl: this.selected?.coverUrl ?? '', bgImage: this.stageBgImage, bgOpacity: this.stageBgOpacity, bgMode: this.stageBgMode, bgBlur: this.stageBgBlur, bgScale: this.stageBgScale, colorFirst: this.coverColors.first, colorLast: this.coverColors.last, light: this.stageLight() })
      }
      this.playbackStage('mine')
      this.playbackStage('folia')
      this.playbackStage('plain')
      if (!this.showPlayer) {
        Stack() {
          Column().width('100%').height('100%').backgroundColor(INK)
          if (this.pageBgImage) {
            CustomWallpaperLayer({
              bgImage: this.pageBgImage,
              bgMode: this.pageBgMode,
              bgBlur: this.pageBgBlur,
              bgScale: this.pageBgScale,
              bgOpacity: this.pageBgOpacity
            })
            // 深浅色自适应蒙层：浅色模式柔和亮雾保护深字，深色模式沉稳暗纱保护浅字
            Column().width('100%').height('100%')
              .backgroundColor(this.stageLight() ? '#B8F4F6FA' : '#96090B10')
          }
        }.width('100%').height('100%').hitTestBehavior(HitTestMode.Transparent)
      }
      Navigation() {
        this.rootTabContent()
      }.title({ builder: this.header, height: this.headerHeight() }, { barStyle: BarStyle.STACK, backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE })
        .titleMode(NavigationTitleMode.Mini).mode(NavigationMode.Stack).hideBackButton(true).hideToolBar(true)
        .width('100%').height('100%').backgroundColor(Color.Transparent).expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .visibility(this.playerReveal >= 0.99 ? Visibility.None : Visibility.Visible)
        .opacity(Math.max(0, 1 - Math.max(this.playerReveal, this.feedDim()))).hitTestBehavior(this.showPlayer ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.Default)
        .accessibilityLevel(this.showPlayer ? 'no-hide-descendants' : 'auto')
      // 快捷胶囊置于主内容与搜索入口之间：随首页 1:1 滚动（含下拉回弹），上滑到达吸顶线后一镜到底停靠，
      // 保持清晰无顶部渐进模糊，同时始终位于搜索入口与底栏之下。
      if (this.tab === '发现' && !this.showPlayer && !this.searchOpen && !this.feedSection && !this.openedPlaylist && this.homeFeed && this.hasVisibleHomeChips()) {
        StickyHomeChipsHost({
          offsetModel: this.homeChipsOffset,
          active: this.homeChipAnchor,
          hiddenSectionsJson: this.hiddenHomeSectionsJson,
          wide: this.wide,
          stickyHostY: this.homeChipsStickyHostY(),
          slotRestHostY: this.homeChipsSlotRestHostY(),
          revealOpacity: Math.max(0, 1 - Math.max(this.playerReveal, this.feedDim())),
          onChip: (anchor: string) => this.onHomeChip(anchor)
        })
      }
      // 曲库与音乐平台账号顶部平台切换胶囊：置顶固定在顶栏下方、渐进模糊之上，滚动内容从下方平滑穿过。
      if (this.tab === '资料库' && !this.showPlayer && !this.openedPlaylist && !this.downloadsOpen && !this.feedSection) {
        LibraryPlatformChipsBar({
          platformTab: this.libraryPlatformTab,
          wide: this.wide,
          onSelectPlatformTab: (tab: string) => { this.libraryPlatformTab = tab; }
        })
          .width('100%')
          .position({ x: 0, y: this.headerHeight() + 6 - LIBRARY_CHIPS_VERTICAL_PAD })
          .hitTestBehavior(HitTestMode.None)
          .opacity(Math.max(0, 1 - Math.max(this.playerReveal, this.feedDim())))
      }
      if (this.tab === '设置' && !this.showPlayer && !this.sourcesOpen && !this.feedSection && (this.settingsPanel === 'accounts' || this.settingsPanel === 'huawei')) {
        AccountsPlatformChipsBar({
          selectedAccountTab: this.selectedAccountTab,
          sideInset: this.wide ? 32 : 20,
          huaweiStatus: this.huaweiStatus,
          accountsStatus: this.accountsStatus,
          onSelect: (id: string) => { this.selectedAccountTab = id; }
        })
          .width('100%')
          .position({ x: 0, y: this.headerHeight() + 6 - ACCOUNTS_CHIPS_VERTICAL_PAD })
          .hitTestBehavior(HitTestMode.None)
          .opacity(Math.max(0, 1 - Math.max(this.playerReveal, this.feedDim())))
      }
      if (this.tab === '发现' && !this.showPlayer) { this.homeSearchEntry() }
      if (this.pageFloatVisible()) {
        this.floatingPageSearchOverlay()
      }
      if (this.error && !this.showSheet) {
        Text(this.error).fontSize(13).fontColor('#FFB4B4').padding(16).width('90%').backgroundColor('#EA202124').borderRadius(16)
          .margin({ bottom: this.selected ? 158 + this.bottomInset : 80 + this.bottomInset }).onClick(() => { this.error = ''; })
      }
      if (this.selected && (this.showPlayer || this.playerReveal > 0.01)) {
        NativePlayer({ song: this.selected, colorFirst: this.coverColors.first, colorLast: this.coverColors.last, audioUrl: this.playbackUrl, wide: this.wide, availableWidth: this.viewportWidth, playing: this.playing, busy: this.resolving, duration: this.duration,
          lines: this.lyrics, styleName: this.styleName, resolvedStyleLabel: this.resolvedStyleLabel(), quality: this.quality, lyricOffset: this.lyricOffset,
          statusInset: this.statusInset, bottomInset: this.bottomInset, leftInset: this.leftInset, rightInset: this.rightInset, gripSide: this.gripSide, stageVisible: this.showPlayer, landscape: this.landscape,
          earMonitorActive: this.earMonitorState.active,
          soundfieldActive: soundfieldIsActive(this.soundfieldState),
          roamMode: this.roamMode,
          onClose: () => { this.showPlayer = false; }, onToggle: () => this.toggle(), onImmersive: () => this.toggleStageControls(false),
          onSoundfield: () => this.openSheet('自组声场'),
          onEarMonitor: () => this.openSheet('耳返监听'),
          onSeek: (time: number) => this.seekToPosition(time), onSelectStyle: (value: string) => { this.styleName = value; this.save(); this.syncHarmonyPcWallpaperState(); },
          onCast: () => { this.openCast(); }, onShare: () => { this.shareCurrent(); } })
          .opacity(this.playerReveal * this.stageControlsReveal)
          .translate({ y: (1 - this.playerReveal) * Math.min(180, this.viewportHeight * 0.22) + (1 - this.stageControlsReveal) * -12 })
          .enabled(this.showPlayer && this.stageControlsVisible)
          .hitTestBehavior(this.stageControlsVisible ? HitTestMode.None : HitTestMode.BLOCK_DESCENDANTS)
          .accessibilityLevel(this.showPlayer && this.stageControlsVisible ? 'auto' : 'no-hide-descendants')
      }
      if (isHarmonyPc() && this.showPlayer && !this.stageControlsVisible) {
        Stack({ alignContent: Alignment.TopEnd }) {
          Button(this.wallpaperMode ? '退出壁纸模式 (Esc)' : '退出沉浸模式 (Esc)')
            .attributeModifier(musicButtonPress)
            .height(34)
            .padding({ left: 14, right: 14 })
            .margin({ top: this.statusInset + 14, right: 20 })
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .backgroundColor('#B810141C')
            .border({ width: 1, color: '#38FFFFFF' })
            .borderRadius(17)
            .opacity(this.pcImmersiveHovered ? 0.96 : 0.22)
            .animation({ duration: 160, curve: Curve.EaseOut })
            .onHover((isHover: boolean) => { this.pcImmersiveHovered = isHover; })
            .onClick(() => {
              this.pcImmersiveHovered = false;
              if (this.wallpaperMode) this.toggleHarmonyPcWallpaper(false);
              else this.stageControlsVisible = true;
            })
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
      }
      if (!this.showPlayer) { this.feedOverlay() }
      DockLayer({ song: this.selected, tab: this.tab, gripSide: this.gripSide, playing: this.playing, busy: this.resolving,
        availableWidth: this.viewportWidth, landscape: this.landscape, searchOpen: this.searchOpen, secondary: this.secondaryDock(),
        detail: this.showPlayer, compact: this.dockCollapsed || this.viewportHeight < 500, mode: this.mode, liked: this.selected ? this.liked(this.selected) : false,
        clock: this.playbackClock,
        onTab: (tab: string) => this.navigateTab(tab),
        onPlayer: () => { if (this.selected) this.showPlayer = true; else { this.tab = '发现'; this.searchOpen = true; this.discoveryCompact = false; } },
        onToggle: () => this.toggle(), onNext: (step: number) => this.advance(step), onQueue: () => this.openSheet('播放队列'),
        onMode: () => this.cycle('mode'), onMore: () => {
          if (this.sleepEndAt > Date.now() && this.sleepMode !== 'off' && this.sleepMode !== 'song') {
            this.sleepRemainingText = this.formatRemaining(this.sleepEndAt - Date.now());
          }
          this.openSheet('更多');
        },
        onExpand: () => this.expandDock(),
        onSeek: (time: number) => this.seekToPosition(time) })
        .width('100%').margin({ bottom: this.bottomInset + 8 })
        .opacity(!this.showPlayer ? 1 : this.stageControlsReveal)
        .translate({ y: !this.showPlayer ? 0 : (1 - this.stageControlsReveal) * 24 })
        .hitTestBehavior(!this.showPlayer || this.stageControlsVisible ? HitTestMode.Default : HitTestMode.BLOCK_DESCENDANTS)
        .enabled(!this.showPlayer || this.stageControlsVisible)
        .accessibilityLevel(!this.showPlayer || this.stageControlsVisible ? 'auto' : 'no-hide-descendants')
      if (this.commentsOpen) {
        CommentsPanel({ song: this.selected, wide: this.wide, light: this.stageLight(), statusInset: this.statusInset, bottomInset: this.bottomInset, onClose: () => { this.commentsOpen = false; } })
          .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 26 })).animation({ curve: curves.springMotion(0.46, 0.84) }))
      }
      // 全部功能独立窗口统一走鸿蒙原生 bindSheet / CustomDialogController（自带全屏遮罩、原生动效与沉浸材质）
      Row().width(0).height(0).hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.scanOpen, this.scanSheet(), {
          height: SheetSize.LARGE, width: this.wide ? 580 : '100%', preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
          showClose: false, dragBar: true,
          onWillDismiss: (action: DismissSheetAction) => { this.closeScanDialog(); action.dismiss(); },
          systemMaterial: musicMenuMaterial()
        })
      Row().width(0).height(0).hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.orderOpen, this.orderSheet(), {
          height: SheetSize.LARGE, width: this.wide ? 580 : '100%', preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
          showClose: false, dragBar: true,
          onWillDismiss: (action: DismissSheetAction) => { this.orderOpen = false; action.dismiss(); },
          systemMaterial: musicMenuMaterial()
        })
      Row().width(0).height(0).hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.editPlaylistOpen, this.editPlaylistSheet(), {
          height: SheetSize.LARGE, width: this.wide ? 580 : '100%', preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
          showClose: false, dragBar: true,
          onWillDismiss: (action: DismissSheetAction) => { this.editPlaylistOpen = false; action.dismiss(); },
          systemMaterial: musicMenuMaterial()
        })
      Row().width(0).height(0).hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.addToPlaylistOpen, this.addToPlaylistSheet(), {
          height: SheetSize.LARGE, width: this.wide ? 580 : '100%', preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
          showClose: false, dragBar: true,
          onWillDismiss: (action: DismissSheetAction) => {
            if (this.addToPlaylistPlatform && action.reason === DismissReason.PRESS_BACK) {
              this.addToPlaylistPlatform = '';
              return;
            }
            this.addToPlaylistOpen = false;
            this.addToPlaylistPlatform = '';
            action.dismiss();
            this.maybeReturnToParentSheet();
          },
          onDisappear: () => { if (!this.addToPlaylistOpen) { this.addToPlaylistTarget = null; this.addToPlaylistPlatform = ''; } },
          systemMaterial: musicMenuMaterial()
        })
      Row().width(0).height(0).hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.platformSwitchOpen, this.platformSwitchSheet(), {
          height: SheetSize.LARGE, width: this.wide ? 580 : '100%', preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
          showClose: false, dragBar: true,
          onWillDismiss: (action: DismissSheetAction) => { this.platformSwitchOpen = false; action.dismiss(); this.maybeReturnToParentSheet(); },
          onDisappear: () => { if (!this.platformSwitchOpen) { this.switchTargetSong = null; this.switchTargetScope = ''; } },
          systemMaterial: musicMenuMaterial()
        })
      Row().width(0).height(0).hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.queueOrderOpen, this.queueOrderSheet(), {
          height: SheetSize.LARGE, width: this.wide ? 580 : '100%', preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
          showClose: false, dragBar: true,
          onWillDismiss: (action: DismissSheetAction) => { this.queueOrderOpen = false; action.dismiss(); this.maybeReturnToParentSheet(); },
          systemMaterial: musicMenuMaterial()
        })
      Row().width(0).height(0).hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.moreAudioFxOpen, this.moreAudioFxSheet(), {
          height: SheetSize.LARGE, width: this.wide ? 560 : '100%', preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
          showClose: false, dragBar: true,
          onWillDismiss: (action: DismissSheetAction) => { this.moreAudioFxOpen = false; action.dismiss(); this.maybeReturnToParentSheet(); },
          systemMaterial: musicMenuMaterial()
        })
      Row().width(0).height(0).hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.moreSleepOpen, this.moreSleepSheet(), {
          height: SheetSize.FIT_CONTENT, width: this.wide ? 480 : '100%', preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
          showClose: false, dragBar: true,
          onWillDismiss: (action: DismissSheetAction) => { this.moreSleepOpen = false; action.dismiss(); this.maybeReturnToParentSheet(); },
          systemMaterial: musicMenuMaterial()
        })
      Row().width(0).height(0).hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.colorPickerOpen, this.colorPickerSheet(), {
          height: SheetSize.FIT_CONTENT, width: this.wide ? 480 : '100%', preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
          showClose: false, dragBar: true,
          onWillDismiss: (action: DismissSheetAction) => { this.colorPickerOpen = false; action.dismiss(); },
          onDisappear: () => { if (!this.colorPickerOpen) this.colorPickerTarget = ''; },
          systemMaterial: musicMenuMaterial()
        })
      Row().width(0).height(0).hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.batchDownloadOpen, this.batchDownloadSheet(), {
          height: SheetSize.LARGE, width: this.wide ? 580 : '100%', preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
          showClose: false, dragBar: true,
          onWillDismiss: (action: DismissSheetAction) => { this.batchDownloadOpen = false; action.dismiss(); },
          onDisappear: () => { if (!this.batchDownloadOpen) this.batchDownloadSongs = null; },
          systemMaterial: musicMenuMaterial()
        })
      Row().width(0).height(0).hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.batchCollectOpen, this.batchCollectSheet(), {
          height: SheetSize.LARGE, width: this.wide ? 580 : '100%', preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
          showClose: false, dragBar: true,
          onWillDismiss: (action: DismissSheetAction) => { this.batchCollectOpen = false; action.dismiss(); },
          onDisappear: () => { if (!this.batchCollectOpen) this.batchCollectSongs = null; },
          systemMaterial: musicMenuMaterial()
        })
      Row().width(0).height(0).hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.coverPickerOpen, this.coverPickerSheet(), {
          height: SheetSize.LARGE, width: this.wide ? 580 : '100%', preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
          showClose: false, dragBar: true,
          onWillDismiss: (action: DismissSheetAction) => { this.coverPickerOpen = false; action.dismiss(); },
          onDisappear: () => { if (!this.coverPickerOpen) this.coverPickerPlaylist = null; },
          systemMaterial: musicMenuMaterial()
        })
      Row().width(0).height(0).hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.libraryDiyOpen, this.libraryDiySheet(), {
          height: SheetSize.LARGE, width: this.wide ? 580 : '100%', preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
          showClose: false, dragBar: true,
          onWillDismiss: (action: DismissSheetAction) => { this.libraryDiyOpen = false; action.dismiss(); },
          systemMaterial: musicMenuMaterial()
        })
      Row().width(0).height(0).hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.blockedArtistsOpen, this.blockedArtistsSheet(), {
          height: SheetSize.MEDIUM, width: this.wide ? 540 : '100%', preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
          showClose: false, dragBar: true,
          onWillDismiss: (action: DismissSheetAction) => { this.blockedArtistsOpen = false; action.dismiss(); },
          systemMaterial: musicMenuMaterial()
        })
      Row().width(0).height(0).hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.pendingBlockArtistOpen, this.pickBlockArtistSheet(), {
          height: SheetSize.FIT_CONTENT, width: this.wide ? 480 : '100%', preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
          showClose: false, dragBar: true,
          onWillDismiss: (action: DismissSheetAction) => { this.pendingBlockArtistOpen = false; action.dismiss(); },
          systemMaterial: musicMenuMaterial()
        })
      Row().width(0).height(0).hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.accountWebLoginOpen, this.accountWebLoginSheetBuilder(), {
          height: SheetSize.LARGE, width: this.wide ? 580 : '100%', preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
          showClose: false, dragBar: false, enableOutsideInteractive: false,
          onWillDismiss: (action: DismissSheetAction) => { this.closeAccountWebLoginSheet(); action.dismiss(); },
          onDisappear: () => { if (!this.accountWebLoginOpen) this.closeAccountWebLoginSheet(); },
          systemMaterial: musicMenuMaterial()
        })
      if (this.lanHandoffEnabled && !this.wallpaperMode && this.handoffIslandExpanded) {
        // 展开态岛外任意点击或滑动即刻将灵动岛平滑收拢回静息胶囊，同时透明放行下层操作（零二次点击成本）。
        Column()
          .width('100%').height('100%')
          .backgroundColor('#14000000')
          .transition(TransitionEffect.OPACITY.animation({ duration: 180 }))
          .position({ x: 0, y: 0 })
          .zIndex(84)
          .hitTestBehavior(HitTestMode.Transparent)
          .onTouch((ev: TouchEvent) => {
            if (ev.type === TouchType.Down) {
              const pt = ev.touches && ev.touches.length > 0 ? ev.touches[0] : null;
              const tx = pt ? pt.x : -1;
              const ty = pt ? pt.y : -1;
              this.handoffFoldSeq += 1;
              this.handoffFoldSignal = `${this.handoffFoldSeq}:${tx.toFixed(1)}:${ty.toFixed(1)}`;
            }
          })
      }
      if (this.lanHandoffEnabled && !this.wallpaperMode) {
        HandoffIsland({
          peers: this.lanHandoffPeers,
          openForSelection: this.handoffPicking,
          foldSignal: this.handoffFoldSignal,
          viewportWidth: this.viewportWidth,
          statusInset: this.statusInset,
          landscape: this.landscape,
          isPc: isHarmonyPc(),
          cutoutLeft: this.cutoutTopLeft,
          cutoutTop: this.cutoutTopTop,
          cutoutWidth: this.cutoutTopWidth,
          cutoutHeight: this.cutoutTopHeight,
          light: this.stageLight(),
          islandAlign: this.islandAlign,
          islandWidthDelta: this.islandWidthDelta,
          islandHeightDelta: this.islandHeightDelta,
          islandOffsetX: this.islandOffsetX,
          islandOffsetY: this.islandOffsetY,
          tuningPreview: this.islandPreviewActive || this.settingsPanel === 'sync',
          onAccept: (peer: LanDevice) => { this.acceptLanHandoff(peer).catch(() => {}); },
          onDismiss: (peers: LanDevice[]) => { this.dismissLanHandoff(peers); },
          onActiveChanged: (active: boolean) => { this.syncIslandStatusBar(active); },
          onExpandedChanged: (expanded: boolean) => { this.handoffIslandExpanded = expanded; },
        }).position({ x: 0, y: 0 }).zIndex(85).hitTestBehavior(HitTestMode.None)
      }
      if (this.roamIpodMode) {
        this.roamIpodOverlay()
      }
      if (this.soundfieldState.pendingInvite !== null) {
        SoundfieldInviteDialog({
          state: this.soundfieldState,
          onRespond: (accept: boolean) => { this.soundfield.respondInvite(accept); },
        }).zIndex(90)
      }
      Web({ src: $rawfile('lx-runtime/index.html'), controller: this.controller }).width(1).height(1).opacity(0).javaScriptAccess(true)
        .javaScriptProxy({ object: this.host, name: '__lxNative', methodList: ['onInited', 'onResult', 'httpRequest'], controller: this.controller })
        .onRenderExited(() => {
          this.hostReady = false;
          if (!this.disposed) {
            setTimeout(() => {
              if (!this.disposed) { try { this.controller.refresh(); } catch (_) {} }
            }, 600);
          }
        })
        .onPageEnd(() => { this.host.attach(this.controller); this.hostReady = true; this.restorePlaybackIfReady(); if (this.selected && !this.lyrics.length) { this.loadLyrics(this.songInfo(this.selected), this.selected, this.playToken); } this.restoreSource(); this.consumeSharedPlaylist(); this.refreshHomeFeed().catch(()=>{}); if (!isStoreEdition()) { setTimeout(() => { if (!this.disposed) this.checkAppUpdate(true).catch(() => {}); }, 5500); } })
    }.width('100%').height('100%').backgroundColor(INK).expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .onAreaChange((_oldArea: Area, area: Area) => {
        const nextW = Number(area.width);
        const nextH = Number(area.height);
        if (nextW <= 0 || nextH <= 0) return;
        const nextWide = nextW >= 700;
        const nextLandscape = nextW > nextH;
        // 原子同步宽窄/横竖屏/安全区，消除 64ms 拆帧错位与旋转弹簧滞后。
        this.dockReady = true;
        if (nextWide !== this.wide) this.wide = nextWide;
        if (nextLandscape !== this.landscape) this.landscape = nextLandscape;
        if (Math.abs(this.viewportWidth - nextW) >= 1) this.viewportWidth = nextW;
        if (Math.abs(this.viewportHeight - nextH) >= 1) this.viewportHeight = nextH;
        if (this.mainWindow) this.refreshAvoidInsets(this.mainWindow);
        this.syncStageControls();
        if (nextH < 500) this.searchMorph = 1;
        else if (!this.discoveryCompact) this.searchMorph = 0;
        if (!this.mainWindow) this.configureWindow();
      })
      .onTouch((event: TouchEvent) => this.stageGestureTouch(event))
      .onKeyEvent((event: KeyEvent) => this.handleKeyShortcut(event))
      .onMouse((event: MouseEvent) => {
        if (event.action === MouseAction.Release && event.button === MouseButton.Back) {
          this.dismissTopView();
        }
      })
      .bindSheet($$this.showSheet, this.sheetContent(), { height: (this.sheet === '播放队列' || this.sheet === '更多' || this.sheet === '耳返监听' || this.sheet === '自组声场') ? SheetSize.LARGE : SheetSize.FIT_CONTENT,
        width: this.wide ? 580 : '100%', preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
        showClose: false, dragBar: true,
        onWillDismiss: (action: DismissSheetAction) => { this.returnSheetAfterSub = ''; action.dismiss(); },
        systemMaterial: musicMenuMaterial() })
  }
}

@Component
struct RoamLikeBall {
  @Prop liked: boolean = false;
  @Prop diameter: number = 46;
  @StorageProp('lxmineBoostImmersive') private boostImmersive: boolean = false;
  @State private pressed: boolean = false;
  action: () => void = () => {};

  @Builder private content() {
    // 图标和材质共用一个形变节点。实心红心保留 SVG 原色，空心图标跟随主题。
    Button({ type: ButtonType.Circle }) {
      if (this.liked) {
        Image($r('app.media.ic_heart_fill'))
          .width(this.diameter >= 38 ? 20 : 18).height(this.diameter >= 38 ? 20 : 18)
      } else {
        Image($r('app.media.ic_heart'))
          .width(this.diameter >= 38 ? 20 : 18).height(this.diameter >= 38 ? 20 : 18)
          .fillColor(TEXT)
      }
    }
      .width(this.diameter).height(this.diameter).margin({ left: 16, top: 16 }).padding(0)
      .backgroundColor(Color.Transparent).stateEffect(false).buttonStyle(ButtonStyleMode.NORMAL)
      .systemMaterial(musicMaterial())
      .accessibilityText(this.liked ? '取消收藏' : '我喜欢')
      .scale({ x: this.pressed ? MATERIAL_PRESS_SCALE : 1, y: this.pressed ? MATERIAL_PRESS_SCALE : 1 })
      .onTouch((event: TouchEvent) => {
        if (event.type !== TouchType.Down && event.type !== TouchType.Up && event.type !== TouchType.Cancel) return;
        this.getUIContext().animateTo({ curve: curves.springMotion(0.36, 0.9) }, () => { this.pressed = event.type === TouchType.Down; });
      })
      .onClick(() => this.action())
  }

  build() {
    if (this.boostImmersive) {
      HdsExquisiteCircle({
        diameter: this.diameter,
        icon: this.liked ? $r('app.media.ic_heart_fill') : $r('app.media.ic_heart'),
        tint: !this.liked,
        label: this.liked ? '取消收藏' : '我喜欢',
        action: () => this.action()
      })
    } else {
      Stack({ alignContent: Alignment.TopStart }) {
        Navigation() { Column() {} }
          .title({ builder: this.content, height: this.diameter + 32 }, { barStyle: BarStyle.STACK, backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE })
          .titleMode(NavigationTitleMode.Mini).hideBackButton(true).hideToolBar(true).mode(NavigationMode.Stack)
          .width(this.diameter + 32).height(this.diameter + 32).backgroundColor(Color.Transparent).clip(false)
          .position({ x: -16, y: -16 }).hitTestBehavior(HitTestMode.Transparent)
      }.width(this.diameter).height(this.diameter).clip(false)
    }
  }
}

@Component
struct RoamIpodLockBall {
  @Prop locked: boolean = false;
  @Prop diameter: number = 38;
  @StorageProp('lxmineBoostImmersive') private boostImmersive: boolean = false;
  @State private pressed: boolean = false;
  action: () => void = () => {};

  @Builder private content() {
    Button({ type: ButtonType.Circle }) {
      Image(this.locked ? $r('app.media.ic_lock') : $r('app.media.ic_unlock'))
        .width(this.diameter >= 38 ? 20 : 18)
        .height(this.diameter >= 38 ? 20 : 18)
        .fillColor(this.locked ? ACCENT : TEXT)
    }
      .width(this.diameter).height(this.diameter).margin({ left: 16, top: 16 }).padding(0)
      .backgroundColor(Color.Transparent).stateEffect(false).buttonStyle(ButtonStyleMode.NORMAL)
      .systemMaterial(musicMaterial())
      .accessibilityText(this.locked ? '解除锁屏' : '锁屏')
      .scale({ x: this.pressed ? MATERIAL_PRESS_SCALE : 1, y: this.pressed ? MATERIAL_PRESS_SCALE : 1 })
      .onTouch((event: TouchEvent) => {
        if (event.type !== TouchType.Down && event.type !== TouchType.Up && event.type !== TouchType.Cancel) return;
        this.getUIContext().animateTo({ curve: curves.springMotion(0.36, 0.9) }, () => { this.pressed = event.type === TouchType.Down; });
      })
      .onClick(() => this.action())
  }

  build() {
    if (this.boostImmersive) {
      HdsExquisiteCircle({
        diameter: this.diameter,
        icon: this.locked ? $r('app.media.ic_lock') : $r('app.media.ic_unlock'),
        label: this.locked ? '解除锁屏' : '锁屏',
        selected: this.locked,
        action: () => this.action()
      })
    } else {
      Stack({ alignContent: Alignment.TopStart }) {
        Navigation() { Column() {} }
          .title({ builder: this.content, height: this.diameter + 32 }, { barStyle: BarStyle.STACK, backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE })
          .titleMode(NavigationTitleMode.Mini).hideBackButton(true).hideToolBar(true).mode(NavigationMode.Stack)
          .width(this.diameter + 32).height(this.diameter + 32).backgroundColor(Color.Transparent).clip(false)
          .position({ x: -16, y: -16 }).hitTestBehavior(HitTestMode.Transparent)
      }.width(this.diameter).height(this.diameter).clip(false)
    }
  }
}
