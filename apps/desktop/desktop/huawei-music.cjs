'use strict';

// Offline adapter for the public build. It never reads files or starts a login.
const unavailable = '此版本未安装华为音乐接入模块';
class HuaweiMusicService {
  constructor() { this.settings = { mergeFavorites: false, mergeRecent: false }; }
  getStatus() {
    return { configured: false, digestConfigured: false, loggedIn: false, authPending: false,
      syncing: false, account: null, membership: null, syncStats: null, lastError: unavailable,
      config: { ...this.settings } };
  }
  async saveConfig(patch = {}) {
    for (const k of ['mergeFavorites', 'mergeRecent']) {
      if (typeof patch[k] === 'boolean') this.settings[k] = patch[k];
    }
    return this.getStatus();
  }
  isVipEntitled() { return false; }
  needsSessionRefresh() { return false; }
  async resolvePlaybackUrl() { return null; }
  async buildHomeFeed() { return null; }
  async search() { return { items: [], total: 0, hasMore: false }; }
  async songDetail() { return null; }
  async entityTracks() { return []; }
  getCachedTracks() { return { favorites: [], recent: [] }; }
  async favoriteExists() { return { exist: false, checked: false }; }
  async refreshMembership() { throw new Error(unavailable); }
  async syncLibrary() { throw new Error(unavailable); }
  async toggleHuaweiFavoriteLocal() { throw new Error(unavailable); }
  async createOwnedPlaylist() { throw new Error(unavailable); }
  async deleteOwnedPlaylist() { throw new Error(unavailable); }
  async changeOwnedPlaylistSong() { throw new Error(unavailable); }
  async logout() { return this.getStatus(); }
  dispose() {}
}
module.exports = { HuaweiMusicService };
