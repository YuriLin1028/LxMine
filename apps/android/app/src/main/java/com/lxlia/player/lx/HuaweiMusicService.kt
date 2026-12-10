package com.lxlia.player.lx

import android.content.Context
import com.lxlia.player.model.FeedPlaylist
import com.lxlia.player.model.Song

data class HuaweiMusicConfig(
    val syncFavorites: Boolean = true,
    val syncPlaylists: Boolean = true,
    val syncRecent: Boolean = true,
    val autoSyncOnLogin: Boolean = true,
    val mergeFavorites: Boolean = false,
    val mergeRecent: Boolean = false,
)
data class HuaweiMembership(
    val isVip: Boolean = false,
    val isSvip: Boolean = false,
    val isSuperDiamond: Boolean = false,
    val tier: Int = 0,
    val planName: String = "非会员 / 免费用户",
    val expireMs: Long = 0L,
    val expireText: String = "",
    val summaryText: String = "非会员（可正常同步歌单与收藏）",
    val updatedAt: Long = 0L,
)
data class HuaweiSyncStats(
    val favoriteCount: Int = 0,
    val ownedPlaylistCount: Int = 0,
    val savedPlaylistCount: Int = 0,
    val recentCount: Int = 0,
    val syncedLists: Int = 0,
    val syncedTracks: Int = 0,
    val lastSyncAt: Long = 0L,
    val warnings: List<String> = emptyList(),
)
data class HuaweiSyncedPlaylistData(
    val portableId: String,
    val remoteId: String,
    val hwKind: String,
    val name: String,
    val coverUrl: String,
    val tracks: List<Song>,
)
data class HuaweiStatusSnapshot(
    val configured: Boolean = false,
    val digestConfigured: Boolean = false,
    val loggedIn: Boolean = false,
    val authPending: Boolean = false,
    val syncing: Boolean = false,
    val config: HuaweiMusicConfig = HuaweiMusicConfig(),
    val snsUserId: String = "",
    val displayName: String = "",
    val membership: HuaweiMembership? = null,
    val syncStats: HuaweiSyncStats? = null,
    val favoriteCount: Int = 0,
    val recentCount: Int = 0,
    val hasSavedCredential: Boolean = false,
    val savedAccountMasked: String = "",
    val autoReloginEnabled: Boolean = false,
    val sessionUpdatedAt: Long = 0L,
    val lastError: String = "",
)

data class HuaweiHomeFeedSlice(
    val recommend: List<FeedPlaylist> = emptyList(),
    val hot: List<FeedPlaylist> = emptyList(),
    val charts: List<FeedPlaylist> = emptyList(),
    val newSongs: List<Song> = emptyList(),
)

/** Public build. No networking, credential collection, or account persistence. */
object HuaweiMusicService {
    private const val unavailable = "此版本未安装华为音乐接入模块"
    private var settings = HuaweiMusicConfig()
    fun init(context: Context) = Unit
    fun isDigestConfigured() = false
    fun isLoggedIn() = false
    fun isVipEntitled() = false
    fun needsSessionRefresh() = false
    fun effectiveFavorites(): List<Song> = emptyList()
    fun effectiveRecent(): List<Song> = emptyList()
    fun status() = HuaweiStatusSnapshot(config = settings, lastError = unavailable)
    fun saveConfig(next: HuaweiMusicConfig): HuaweiStatusSnapshot {
        settings = next
        return status()
    }
    suspend fun refreshMembership(): HuaweiMembership = error(unavailable)
    suspend fun syncLibrary(): Pair<HuaweiStatusSnapshot, List<HuaweiSyncedPlaylistData>> = error(unavailable)
    fun toggleLocalHuaweiFavorite(song: Song, forceWant: Boolean? = null) = false
    suspend fun toggleHuaweiFavoriteBidirectional(song: Song, forceWant: Boolean? = null) = Triple(false, false, unavailable)
    suspend fun createOwnedPlaylist(name: String): Triple<HuaweiSyncedPlaylistData?, Boolean, String> = Triple(null, false, unavailable)
    suspend fun deleteOwnedPlaylist(playListId: String) = false to unavailable
    suspend fun changeOwnedPlaylistSong(playListId: String, song: Song, add: Boolean) = false to unavailable
    suspend fun resolvePlaybackUrl(song: Song, quality: String, excludeUrls: List<String> = emptyList()): ResolvedPlaybackHit? = null
    suspend fun favoriteExists(songCode: String) = false to false
    fun searchSongsSync(keyword: String, page: Int = 1, limit: Int = 40) = SearchResult(warning = unavailable, hasMore = false)
    fun searchEntitiesSync(kind: String, keyword: String, page: Int = 1, limit: Int = 30) = CatalogueResult(warning = unavailable, hasMore = false)
    suspend fun entityTracks(id: String, kind: String): List<Song> = emptyList()
    fun buildHomeFeedSliceSync(): HuaweiHomeFeedSlice? = null
    fun logout(clearSavedCredential: Boolean = true) = status()
}
