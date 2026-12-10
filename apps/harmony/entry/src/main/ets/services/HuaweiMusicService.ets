import { common } from '@kit.AbilityKit';
import { Song } from '../model/Song';
export interface HuaweiMusicConfig {
  syncFavorites: boolean;
  syncPlaylists: boolean;
  syncRecent: boolean;
  autoSyncOnLogin: boolean;
  mergeFavorites: boolean;
  mergeRecent: boolean;
}

export interface HuaweiMembership {
  isVip: boolean;
  isSvip?: boolean;
  isSuperDiamond?: boolean;
  tier?: number;
  planName: string;
  expireMs: number;
  expireText: string;
  summaryText: string;
  updatedAt: number;
}

export interface HuaweiSyncStats {
  favoriteCount: number;
  ownedPlaylistCount: number;
  savedPlaylistCount: number;
  recentCount: number;
  syncedLists: number;
  syncedTracks: number;
  lastSyncAt: number;
  warnings: string[];
}

export interface HuaweiStatusSnapshot {
  configured: boolean;
  digestConfigured: boolean;
  loggedIn: boolean;
  authPending: boolean;
  syncing: boolean;
  config: HuaweiMusicConfig;
  snsUserId: string;
  displayName: string;
  membership: HuaweiMembership | null;
  syncStats: HuaweiSyncStats | null;
  favoriteCount: number;
  recentCount: number;
  hasSavedCredential: boolean;
  savedAccountMasked: string;
  autoReloginEnabled: boolean;
  sessionUpdatedAt: number;
  lastError: string;
}

export interface HuaweiSyncedPlaylistData {
  portableId: string;
  remoteId: string;
  hwKind: string;
  name: string;
  coverUrl: string;
  tracks: Song[];
}

export interface HuaweiSyncResult {
  status: HuaweiStatusSnapshot;
  playlists: HuaweiSyncedPlaylistData[];
}

export interface HuaweiSearchEntity {
  id: string;
  source: string;
  kind: string;
  name: string;
  artist: string;
  cover: string;
  count: number;
}

export interface HuaweiSearchSongsResult {
  items: Song[];
  total: number;
  hasMore: boolean;
}

export interface HuaweiSearchEntitiesResult {
  items: HuaweiSearchEntity[];
  total: number;
  hasMore: boolean;
}

export interface HuaweiFeedPlaylistItem {
  id: string;
  name: string;
  cover: string;
  count: number;
  playCount: number;
  source: string;
  kind: string;
}

export interface HuaweiHomeFeedSlice {
  recommend: HuaweiFeedPlaylistItem[];
  hot: HuaweiFeedPlaylistItem[];
  charts: HuaweiFeedPlaylistItem[];
  newSongs: Song[];
}
interface FavoriteExistsResult {
  exist: boolean;
  checked: boolean;
}

export interface HuaweiBidirectionalFavResult {
  added: boolean;
  cloudSynced: boolean;
  note: string;
}

export interface HuaweiCreatePlaylistResult {
  playlist: HuaweiSyncedPlaylistData | null;
  cloudSynced: boolean;
  note: string;
}

export interface HuaweiCloudOpResult {
  cloudSynced: boolean;
  note: string;
}

export interface HuaweiPlayUrlResult {
  url: string;
  isVip: boolean;
  isSuperDiamond?: boolean;
  actualQuality?: string;
}

export function defaultHuaweiConfig(): HuaweiMusicConfig {
  return { syncFavorites: false, syncPlaylists: false, syncRecent: false,
    autoSyncOnLogin: false, mergeFavorites: false, mergeRecent: false };
}
const unavailable: string = '此版本未安装华为音乐接入模块';
class HuaweiMusicController {
  private settings: HuaweiMusicConfig = defaultHuaweiConfig();
  async init(context: common.UIAbilityContext): Promise<void> {}
  isDigestConfigured(): boolean { return false; }
  isLoggedIn(): boolean { return false; }
  isVipEntitled(): boolean { return false; }
  needsSessionRefresh(): boolean { return false; }
  effectiveFavorites(): Song[] { return []; }
  effectiveRecent(): Song[] { return []; }
  status(): HuaweiStatusSnapshot {
    return { configured: false, digestConfigured: false, loggedIn: false, authPending: false,
      syncing: false, config: this.settings, snsUserId: '', displayName: '', membership: null,
      syncStats: null, favoriteCount: 0, recentCount: 0, hasSavedCredential: false,
      savedAccountMasked: '', autoReloginEnabled: false, sessionUpdatedAt: 0, lastError: unavailable };
  }
  async saveConfig(next: HuaweiMusicConfig): Promise<HuaweiStatusSnapshot> {
    this.settings = next;
    return this.status();
  }
  async refreshMembership(): Promise<HuaweiMembership> { throw new Error(unavailable); }
  async syncLibrary(): Promise<HuaweiSyncResult> { throw new Error(unavailable); }
  async toggleFavoriteBidirectional(song: Song, forceWant?: boolean): Promise<HuaweiBidirectionalFavResult> {
    return { added: false, cloudSynced: false, note: unavailable };
  }
  async createOwnedPlaylist(name: string): Promise<HuaweiCreatePlaylistResult> {
    return { playlist: null, cloudSynced: false, note: unavailable };
  }
  async deleteOwnedPlaylist(playListId: string): Promise<HuaweiCloudOpResult> {
    return { cloudSynced: false, note: unavailable };
  }
  async changeOwnedPlaylistSong(playListId: string, song: Song, add: boolean): Promise<HuaweiCloudOpResult> {
    return { cloudSynced: false, note: unavailable };
  }
  async resolvePlaybackUrl(song: Song, quality: string, excludeUrls: string[] = []): Promise<HuaweiPlayUrlResult | null> { return null; }
  async favoriteExists(songCode: string): Promise<FavoriteExistsResult> { return { exist: false, checked: false }; }
  async searchSongs(keyword: string, page: number = 1, limit: number = 40): Promise<HuaweiSearchSongsResult> {
    return { items: [], total: 0, hasMore: false };
  }
  async searchEntities(kind: string, keyword: string, page: number = 1, limit: number = 30): Promise<HuaweiSearchEntitiesResult> {
    return { items: [], total: 0, hasMore: false };
  }
  async entityTracks(id: string, kind: string): Promise<Song[]> { return []; }
  async songDetailCover(songCode: string): Promise<string> { return ''; }
  async buildHomeFeedSlice(): Promise<HuaweiHomeFeedSlice | null> { return null; }
  async logout(clearSavedCredential: boolean = true): Promise<HuaweiStatusSnapshot> { return this.status(); }
}
export const huaweiMusic = new HuaweiMusicController();
