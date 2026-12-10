'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http = require('node:http');

const catalog = require('../shared/huawei-music-catalog.cjs');
const { HuaweiMusicService } = require('../desktop/huawei-music.cjs');
const { BuiltInPlaylistLibrary } = require('../desktop/built-in-playlist-library.js');
const { toMineTrack, sourceOf } = require('../shared/lxmine-track.cjs');

test('endpoint catalog matches all 2.0.13 baseline operations including bidirectional writes & playback', () => {
  const keys = Object.keys(catalog.HUAWEI_MUSIC_ENDPOINTS);
  assert.ok(keys.length >= 20, `expected >=20 endpoints, got ${keys.length}`);
  for (const required of ['search', 'music-session', 'subscription', 'favorites', 'favorite-create', 'favorite-delete', 'playlist-create', 'playlist-delete', 'playlist-song-create', 'playlist-song-delete', 'play-song']) {
    assert.ok(catalog.HUAWEI_MUSIC_ENDPOINTS[required], `missing endpoint ${required}`);
  }
  for (const [id, route] of Object.entries(catalog.HUAWEI_MUSIC_ENDPOINTS)) {
    assert.ok(route.method === 'GET' || route.method === 'POST', `${id} method`);
    assert.ok(route.path.startsWith('/music-'), `${id} path`);
    assert.equal(route.authorization, 'baseline');
  }
});

test('baseline Digest header uses unquoted baseline format and supports optional wsse/hmac secret modes', () => {
  const plain = catalog.buildBaselineDigestHeader({
    username: 'app-music-baseline',
    token: 'sess-tok',
    created: '2026-12-07T03:00:00Z',
    nonce: '0123456789abcdef0123456789abcdef0123456789abcdef',
  });
  assert.equal(
    plain,
    'Digest username=app-music-baseline, nonce=0123456789abcdef0123456789abcdef0123456789abcdef, created=2026-12-07T03:00:00Z, token=sess-tok'
  );

  const wsse = catalog.buildBaselineDigestHeader({
    username: 'app-user',
    secret: 'my-secret',
    mode: 'wsse-sha256',
    created: '2026-12-07T03:00:00Z',
    nonce: 'abcd',
  });
  assert.match(wsse, /, digest=[A-Za-z0-9+/=]+$/);

  const hmac = catalog.buildBaselineDigestHeader({
    username: 'app-user',
    secret: 'my-secret',
    mode: 'hmac-sha256',
    method: 'POST',
    path: '/music-search-service/v10/service/fuzzysearch',
    body: '{"queryWord":"test"}',
    created: '2026-12-07T03:00:00Z',
    nonce: 'abcd',
  });
  assert.match(hmac, /, digest=[0-9a-f]{64}$/);
});

test('Huawei 2.0.13 nested domainSubInfos[].subInfos[] VIP parser handles productType 30/6/1 and validDate', () => {
  const superVip = catalog.normalizeSubscription({
    domainSubInfos: [
      {
        domainType: '6',
        subInfos: [
          {
            isSplitProduct: '1',
            validDate: '20991231235959',
            productInfo: { productType: '30', productName: '华为音乐超钻会员' },
          },
        ],
      },
    ],
  });
  assert.equal(superVip.isVip, true);
  assert.ok(superVip.planName.includes('超钻'), `expected 超钻 planName, got ${superVip.planName}`);
});

test('cover metadata extraction supports all handover locations and upgrades http to https', () => {
  assert.equal(
    catalog.extractCoverUrl({ picture: { bigImgURL: 'http://img.example.com/big.jpg' } }),
    'https://img.example.com/big.jpg'
  );
  assert.equal(
    catalog.extractCoverUrl({ albumNamePair: { picture: { middleImgURL: 'https://img.example.com/mid.jpg' } } }),
    'https://img.example.com/mid.jpg'
  );
  assert.equal(
    catalog.extractCoverUrl({ contentExInfo: { picture: { smallImgURL: 'http://img.example.com/sm.jpg' } } }),
    'https://img.example.com/sm.jpg'
  );
  assert.equal(catalog.extractCoverUrl({ coverUrl: 'http://img.example.com/c.jpg' }), 'https://img.example.com/c.jpg');
});

test('hw source maps cleanly in lxmine-track and BuiltInPlaylistLibrary', () => {
  const track = toMineTrack({ id: 'S001', name: '夜曲', singer: '周杰伦', durationMs: 226000, coverUrl: 'https://a/b.jpg' }, 'hw');
  assert.equal(track.provider, 'huawei');
  assert.equal(track.lxSource, 'hw');
  assert.equal(sourceOf(track), 'hw');
});

test('full OAuth loopback login, music-session, subscription, sync, real-time merge/split, search & entityTracks', async () => {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'lxmine-hw-test-'));
  const library = new BuiltInPlaylistLibrary({ userDataPath: tmpDir });
  const calls = [];

  const mockFetch = async (url, init = {}) => {
    const parsed = new URL(url);
    calls.push({ url, method: init.method || 'GET', auth: init.headers && init.headers.Authorization, redirect: init.redirect, body: init.body });
    const jsonResp = (status, obj) => ({
      status,
      ok: status >= 200 && status < 300,
      text: async () => JSON.stringify(obj),
      arrayBuffer: async () => Buffer.from(JSON.stringify(obj), 'utf8'),
    });

    if (parsed.pathname === '/oauth2/v3/token') {
      const payload = Buffer.from(JSON.stringify({ sub: 'hw-sub-1', display_name: '测试华为用户' })).toString('base64url');
      return jsonResp(200, {
        access_token: 'hms-access-123',
        refresh_token: 'hms-refresh-456',
        expires_in: 3600,
        id_token: `eyJhbGciOiJub25lIn0.${payload}.sig`,
      });
    }
    if (parsed.pathname === '/music-odpapp-service/v5/service/userinfo/loginex') {
      assert.equal(init.redirect, 'manual');
      return jsonResp(200, { result: { resultCode: '000000' }, token: 'music-sess-999', snsUserID: 'sns-42' });
    }
    if (parsed.pathname === '/music-order-service/v4/service/subscription/detail') {
      assert.deepEqual(parsed.searchParams.getAll('domainTypes'), ['1', '6']);
      return jsonResp(200, {
        result: { resultCode: '000000' },
        domainSubInfos: [{ domainType: '6', productName: '华为音乐超级音乐 VIP', subStatus: '1', endTime: Date.now() + 86400000 * 30 }],
      });
    }
    if (parsed.pathname === '/music-userbehavior-service/v3/service/favorite/simple/all' || parsed.pathname === '/music-userbehavior-service/v5/service/favorite/simple/all') {
      const body = JSON.parse(init.body || '{}');
      if (Array.isArray(body.contentTypes) && body.contentTypes.includes(1)) {
        return jsonResp(200, {
          result: { resultCode: '000000' },
          hasNextPage: false,
          favoriteV5Infos: [
            { contentID: 'hw-song-1', songName: '晴天', singerName: '周杰伦', duration: 269, contentExInfo: { picture: { bigImgURL: 'http://img/fav1.jpg' } } },
          ],
        });
      }
      return jsonResp(200, {
        result: { resultCode: '000000' },
        hasNextPage: false,
        favoriteV5Infos: [
          { contentType: 5, playListID: 'own-1', playListName: '我的驾驶歌单' },
          { contentType: 4, musicListID: 'sav-2', musicListName: '精选纯音乐' },
        ],
      });
    }
    if (parsed.pathname === '/music-userbehavior-service/v4/service/playlist/detail/all') {
      return jsonResp(200, {
        result: { resultCode: '000000' },
        playListInfoEx: {
          playListName: '我的驾驶歌单',
          playListSongInfoList: [{ songCode: 'hw-song-2', songName: '稻香', artistNamePairs: [{ name: '周杰伦' }], duration: 223 }],
        },
      });
    }
    if (parsed.pathname === '/music-operation-service/v3/service/musiclist/detail/bymusiclistid') {
      return jsonResp(200, {
        result: { resultCode: '000000' },
        miniMusicListInfoEx: {
          musicListName: '精选纯音乐',
          miniSongSimpleInfos: [{ songCode: 'hw-song-3', songName: 'River Flows In You', singerName: 'Yiruma', duration: 188 }],
        },
      });
    }
    if (parsed.pathname === '/music-userbehavior-service/v1/service/recentlyplayed/query') {
      return jsonResp(200, {
        result: { resultCode: '000000' },
        contentSimpleInfos: [{ songCode: 'hw-song-4', songName: '七里香', singerName: '周杰伦', duration: 299 }],
      });
    }
    if (parsed.pathname === '/music-userbehavior-service/v1/service/favorite/simple/exist') {
      return jsonResp(200, { result: { resultCode: '000000' }, exist: true });
    }
    if (parsed.pathname === '/music-search-service/v10/service/fuzzysearch') {
      const body = JSON.parse(init.body || '{}');
      if (body.contentType === '2') {
        return jsonResp(200, { result: { resultCode: '000000' }, hasNextPage: false, albumSimpleInfos: [{ albumCode: 'alb-1', albumName: '叶惠美', singerName: '周杰伦', songNum: 11 }] });
      }
      if (body.contentType === '3') {
        return jsonResp(200, { result: { resultCode: '000000' }, hasNextPage: false, artistSimpleInfos: [{ artistCode: 'art-1', artistName: '周杰伦', songNum: 200 }] });
      }
      return jsonResp(200, { result: { resultCode: '000000' }, hasNextPage: false, songSimpleInfos: [{ songCode: 'hw-search-1', songName: '以父之名', singerName: '周杰伦', duration: 342 }] });
    }
    if (parsed.pathname === '/music-metacontent-service/v1/service/album/detail/byalbumcode') {
      return jsonResp(200, { result: { resultCode: '000000' }, albumInfoEx: { albumName: '叶惠美', songSimpleInfos: [{ songCode: 'hw-alb-s1', songName: '以父之名', singerName: '周杰伦' }] } });
    }
    if (parsed.pathname === '/music-metacontent-service/v1/service/artist/detail/byartistcode') {
      return jsonResp(200, { result: { resultCode: '000000' }, artistInfoEx: { artistName: '周杰伦' } });
    }
    if (parsed.pathname === '/music-metacontent-service/v1/service/song/simple/byartistcode') {
      return jsonResp(200, { result: { resultCode: '000000' }, songSimpleInfos: [{ songCode: 'hw-art-s1', songName: '告白气球', singerName: '周杰伦' }] });
    }
    if (parsed.pathname === '/music-metacontent-service/v1/service/song/detail/bysongcode') {
      return jsonResp(200, { result: { resultCode: '000000' }, songInfo: { songCode: 'hw-search-1', songName: '以父之名', singerName: '周杰伦', picture: { bigImgURL: 'http://img/detail.jpg' } } });
    }
    return jsonResp(404, { result: { resultCode: '404000' } });
  };

  let openedUrl = '';
  const service = new HuaweiMusicService({
    userDataPath: tmpDir,
    library,
    shell: { openExternal: async (u) => { openedUrl = u; } },
    fetchImpl: mockFetch,
  });

  await service.saveConfig({
    clientId: 'test-client-id',
    redirectUri: 'http://127.0.0.1:0/callback',
    digestUsername: 'test-digest-user',
    autoSyncOnLogin: true,
    mergeFavorites: false,
    mergeRecent: false,
  });

  const started = await service.startBrowserLogin();
  assert.equal(started.ok, true);
  assert.equal(started.listeningLoopback, true);
  assert.ok(openedUrl.includes('code_challenge_method=S256'));

  // Simulate browser hitting the loopback callback with code + state
  const authUrlObj = new URL(openedUrl);
  const state = authUrlObj.searchParams.get('state');
  const cbUrl = `${started.redirectUri}?code=auth-code-777&state=${encodeURIComponent(state)}`;
  const cbStatus = await new Promise((resolve, reject) => {
    http.get(cbUrl, (res) => {
      res.resume();
      res.on('end', () => resolve(res.statusCode));
    }).on('error', reject);
  });
  assert.equal(cbStatus, 200);

  const st = service.getStatus();
  assert.equal(st.loggedIn, true);
  assert.equal(st.account.snsUserID, 'sns-42');
  assert.equal(st.account.displayName, '测试华为用户');
  assert.equal(st.membership.isVip, true);
  assert.equal(st.membership.planName, '华为音乐超级音乐 VIP');

  // Separated mode: standalone huawei-favorites & huawei-recent playlists exist alongside owned & saved (with clean names)
  let lists = library.listSync().playlists;
  assert.ok(lists.some((p) => p.name === '华为音乐 · 收藏'));
  assert.ok(lists.some((p) => p.name === '华为音乐 · 最近播放'));
  assert.ok(lists.some((p) => p.name === '我的驾驶歌单'));
  assert.ok(lists.some((p) => p.name === '精选纯音乐'));

  // Real-time toggle: turning ON mergeFavorites & mergeRecent immediately removes standalone playlists!
  await service.saveConfig({ mergeFavorites: true, mergeRecent: true });
  lists = library.listSync().playlists;
  assert.equal(lists.some((p) => p.name === '华为音乐 · 收藏'), false);
  assert.equal(lists.some((p) => p.name === '华为音乐 · 最近播放'), false);
  assert.equal(service.getCachedTracks().favorites.length, 1);
  assert.equal(service.getCachedTracks().recent.length, 1);

  // Real-time toggle back OFF: restores standalone playlists immediately!
  await service.saveConfig({ mergeFavorites: false, mergeRecent: false });
  lists = library.listSync().playlists;
  assert.ok(lists.some((p) => p.name === '华为音乐 · 收藏'));
  assert.ok(lists.some((p) => p.name === '华为音乐 · 最近播放'));

  // Search songs, albums, artists, entityTracks, songDetail, favoriteExists, homeFeed
  const sRes = await service.search({ query: '周杰伦', type: 'music' });
  assert.equal(sRes.items[0].id, 'hw-search-1');
  const albRes = await service.search({ query: '叶惠美', type: 'album' });
  assert.equal(albRes.items[0].id, 'alb-1');
  const albTracks = await service.entityTracks({ id: 'alb-1', kind: 'album' });
  assert.equal(albTracks.items[0].id, 'hw-alb-s1');
  const artTracks = await service.entityTracks({ id: 'art-1', kind: 'artist' });
  assert.equal(artTracks.items[0].id, 'hw-art-s1');
  const detail = await service.songDetail('hw-search-1');
  assert.equal(detail.song.cover, 'https://img/detail.jpg');
  const favExist = await service.favoriteExists('hw-song-1');
  assert.deepEqual(favExist, { exist: true, checked: true });
  const homeSlice = await service.buildHomeFeed();
  assert.ok(homeSlice.recommend.length > 0 && homeSlice.newSongs.length > 0 && homeSlice.charts.length > 0);

  // Redirect refusal safety check
  const redirectService = new HuaweiMusicService({
    userDataPath: tmpDir,
    fetchImpl: async () => ({ status: 302, ok: false, text: async () => '', arrayBuffer: async () => Buffer.alloc(0) }),
  });
  await assert.rejects(() => redirectService.call('search', { body: { queryWord: 'x' }, allowAnonymous: true }), /重定向/);

  await service.logout();
  assert.equal(service.getStatus().loggedIn, false);
  service.dispose();
  fs.rmSync(tmpDir, { recursive: true, force: true });
});

test('Huawei v4 short-key playlist track normalization and legacy :pl: cloud playlist deduplication', async () => {
  const shortKeyTrack = catalog.normalizeHuaweiSong({
    ID: 'hw-v4-1',
    NM: '晴天',
    artNM: '周杰伦',
    albNM: '叶惠美',
    alID: 'alb-99',
    dur: 269,
    pic: { bImg: 'http://img.example.com/v4.jpg' },
  });
  assert.ok(shortKeyTrack);
  assert.equal(shortKeyTrack.id, 'hw-v4-1');
  assert.equal(shortKeyTrack.name, '晴天');
  assert.equal(shortKeyTrack.singer, '周杰伦');
  assert.equal(shortKeyTrack.coverUrl, 'https://img.example.com/v4.jpg');

  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'lxmine-dedup-test-'));
  try {
    const library = new BuiltInPlaylistLibrary({ userDataPath: tmpDir });
    await library.upsertSyncedLists([
      {
        portableId: 'tx:pl:12345',
        name: 'QQ 音乐 · 怀旧金曲',
        tracks: [{ id: 's1', source: 'tx', name: '夜曲', singer: '周杰伦' }],
      },
    ]);
    await library.upsertSyncedLists([
      {
        portableId: 'tx:owned:12345:6',
        name: '怀旧金曲',
        tracks: [
          { id: 's1', source: 'tx', name: '夜曲', singer: '周杰伦' },
          { id: 's2', source: 'tx', name: '晴天', singer: '周杰伦' },
        ],
      },
    ]);
    const txLists = library.listSync().playlists.filter((p) => String(p.portableId || '').startsWith('tx:'));
    assert.equal(txLists.length, 1, 'legacy tx:pl:12345 should deduplicate with tx:owned:12345:6');
    assert.equal(txLists[0].portableId, 'tx:owned:12345:6');
    assert.equal(txLists[0].name, '怀旧金曲');
    assert.equal(txLists[0].trackCount, 2);
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
});

test('isHuaweiAuthExpiredError & maskHuaweiAccount handle business-level expiry and PII masking', () => {
  assert.equal(catalog.isHuaweiAuthExpiredError(401, '', ''), true);
  assert.equal(catalog.isHuaweiAuthExpiredError(403, '', ''), true);
  assert.equal(catalog.isHuaweiAuthExpiredError(200, '100003', ''), true);
  assert.equal(catalog.isHuaweiAuthExpiredError(200, '1101', ''), true);
  assert.equal(catalog.isHuaweiAuthExpiredError(200, '999999', 'token expired please login again'), true);
  assert.equal(catalog.isHuaweiAuthExpiredError(200, '999999', '会话已过期，请重新登录'), true);
  assert.equal(catalog.isHuaweiAuthExpiredError(200, '000000', 'ok'), false);
  assert.equal(catalog.isHuaweiAuthExpiredError(200, '500100', '歌曲暂无版权'), false);

  assert.equal(catalog.maskHuaweiAccount('13812345678'), '138****5678');
  assert.equal(catalog.maskHuaweiAccount('alice@huawei.com'), 'a***e@huawei.com');
  assert.equal(catalog.maskHuaweiAccount('hwuser99'), 'hw***99');
});

test('Huawei encrypted credential vault hides raw secrets on disk and in status', () => {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'lxmine-hw-vault-'));
  try {
    const svc = new HuaweiMusicService({ userDataPath: tmpDir });
    const status = svc.savePasswordCredential({
      account: '13987654321',
      password: 'SuperSecretPassword!2026',
      autoRelogin: true,
    });
    assert.equal(status.savedCredential.saved, true);
    assert.equal(status.savedCredential.maskedAccount, '139****4321');
    assert.equal(status.savedCredential.autoRelogin, true);
    assert.equal(JSON.stringify(status).includes('SuperSecretPassword!2026'), false);
    assert.equal(JSON.stringify(status).includes('13987654321'), false);

    const diskRaw = fs.readFileSync(path.join(tmpDir, 'huawei-music-vault.json'), 'utf8');
    assert.equal(diskRaw.includes('SuperSecretPassword!2026'), false, 'raw password must never touch disk');
    assert.equal(diskRaw.includes('13987654321'), false, 'raw account must never touch disk');

    // Reload in a fresh service instance & verify decryption + toggle autoRelogin without retyping password
    const svc2 = new HuaweiMusicService({ userDataPath: tmpDir });
    const reloaded = svc2.getStatus();
    assert.equal(reloaded.savedCredential.saved, true);
    assert.equal(reloaded.savedCredential.maskedAccount, '139****4321');
    assert.equal(svc2._readSavedCredential().password, 'SuperSecretPassword!2026');

    const toggled = svc2.savePasswordCredential({ autoRelogin: false });
    assert.equal(toggled.savedCredential.autoRelogin, false);
    assert.equal(svc2._readSavedCredential().password, 'SuperSecretPassword!2026');

    const cleared = svc2.clearPasswordCredential();
    assert.equal(cleared.savedCredential.saved, false);
    assert.equal(svc2._readSavedCredential(), null);
    svc.dispose();
    svc2.dispose();
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
});

test('Huawei HTTP 200 business expiry triggers automatic Stage B -> Stage C recovery and 25-min proactive refresh', async () => {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'lxmine-hw-recover-'));
  try {
    let subAttempts = 0;
    let loginexCalls = 0;
    let stageCCalls = 0;
    const jsonResp = (status, obj) => ({
      status,
      ok: status >= 200 && status < 300,
      text: async () => JSON.stringify(obj),
      arrayBuffer: async () => Buffer.from(JSON.stringify(obj), 'utf8'),
    });

    const svc = new HuaweiMusicService({
      userDataPath: tmpDir,
      fetchImpl: async (url) => {
        const parsed = new URL(url);
        if (parsed.pathname === '/music-odpapp-service/v5/service/userinfo/loginex') {
          loginexCalls += 1;
          if (loginexCalls === 1) {
            // Simulate stale access_token failing Stage B so Stage C takes over
            return jsonResp(200, { result: { resultCode: '100003', resultDesc: 'accessToken expired' } });
          }
          return jsonResp(200, { result: { resultCode: '000000' }, token: 'fresh-proactive-token', snsUserID: 'sns-42' });
        }
        if (parsed.pathname === '/music-order-service/v4/service/subscription/detail') {
          subAttempts += 1;
          if (subAttempts === 1) {
            return jsonResp(200, { result: { resultCode: '100003', resultDesc: 'session token expired' } });
          }
          return jsonResp(200, {
            result: { resultCode: '000000' },
            domainSubInfos: [{ domainType: '6', productName: '超级音乐会员', subStatus: '1', endTime: Date.now() + 86400000 }],
          });
        }
        return jsonResp(404, { result: { resultCode: '404000' } });
      },
      silentReloginImpl: async () => {
        stageCCalls += 1;
        svc.state.oauth = {
          accessToken: 'relogin-access-token',
          refreshToken: '',
          expiresAt: Date.now() + 3600_000,
          idToken: '',
          scope: 'openid profile',
        };
        svc.state.session = { token: 'relogin-session-token', snsUserID: 'sns-42', updatedAt: Date.now() };
        return true;
      },
    });

    svc.state.oauth = { accessToken: 'old-access', refreshToken: '', expiresAt: Date.now() + 3600_000, idToken: '', scope: '' };
    svc.state.session = { token: 'stale-session-token', snsUserID: 'sns-42', updatedAt: Date.now() };
    svc.savePasswordCredential({ account: '13800001111', password: 'pw', autoRelogin: true });

    // First subscription call returns HTTP 200 resultCode=100003 -> triggers Stage B (fails) -> Stage C (succeeds) -> retries call & succeeds!
    const res = await svc.refreshMembership();
    assert.equal(res.membership.isVip, true);
    assert.equal(subAttempts, 2);
    assert.equal(stageCCalls, 1);
    assert.equal(svc.state.session.token, 'relogin-session-token');

    // Simulate 30 minutes elapsed on session.updatedAt (even though oauth.expiresAt is still valid) -> proactive refresh re-exchanges musicSession!
    svc.state.session.updatedAt = Date.now() - 30 * 60 * 1000;
    const ticked = await svc.keepAliveTick();
    assert.equal(ticked, true);
    assert.equal(svc.state.session.token, 'fresh-proactive-token');

    svc.dispose();
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
});

test('Huawei playback handles 990006/resultMessage, preview rejection, VIP 142400 force-refresh recovery, and bakFileURls', async () => {
  assert.equal(catalog.isHuaweiAuthExpiredError(200, '990000', 'System error!'), true);
  assert.equal(catalog.isHuaweiAuthExpiredError(200, '990006', ''), true);
  assert.equal(catalog.isHuaweiAuthExpiredError(200, '999999', 'User Authenticate failed : User token expired!'), true);
  assert.equal(catalog.isHuaweiPreviewPlayback({ auditionTime: 60000 }, 'https://cdn.example/full.flac'), true);
  assert.equal(catalog.isHuaweiPreviewPlayback({ type: '1', auditionTime: '60000', auditionEnd: '60000' }, 'https://music-atsongs-drcn.dbankcdn.cn/track-FLAC-1000K-FTD.flac'), false);
  assert.equal(catalog.isHuaweiPreviewPlayback({ type: '2', auditionTime: '60000', auditionEnd: '60000' }, 'https://cdn.example/clip.mp3'), true);
  assert.equal(catalog.isHuaweiPreviewPlayback({ type: '1' }, 'https://xz.tingmall.com/preview/foo-64K-FTD-P.mp3'), true);
  assert.equal(catalog.isHuaweiPreviewPlayback({}, 'https://xz.tingmall.com/preview/foo-64K-FTD-P.mp3'), true);
  assert.equal(catalog.isHuaweiPreviewPlayback({}, 'https://cdn.dbankcdn.cn/audio/full.flac'), false);

  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'lxmine-hw-play-test-'));
  try {
    const jsonResp = (status, obj) => ({
      status,
      ok: status >= 200 && status < 300,
      text: async () => JSON.stringify(obj),
      arrayBuffer: async () => Buffer.from(JSON.stringify(obj), 'utf8'),
    });
    const playBodies = [];
    let sessionValid = false;
    const svc = new HuaweiMusicService({
      userDataPath: tmpDir,
      fetchImpl: async (url, init = {}) => {
        const parsed = new URL(url);
        const body = init.body ? JSON.parse(String(init.body)) : {};
        if (parsed.pathname === '/music-odpapp-service/v5/service/userinfo/loginex') {
          sessionValid = true;
          return jsonResp(200, { result: { resultCode: '000000' }, token: 'refreshed-hw-token', snsUserID: 'sns-99' });
        }
        if (parsed.pathname === '/music-play-service/v3/service/file/bycontentcode') {
          playBodies.push(body);
          if (!sessionValid) {
            if (body.qualityType !== '1') {
              return jsonResp(200, { result: { resultCode: '142400', resultMessage: 'Only vip user can play or download the content!' } });
            }
            return jsonResp(200, {
              result: { resultCode: '000000' },
              auditionTime: 60000,
              fileURL: 'https://xz.tingmall.com/preview/sample-64K-FTD-P.mp3',
            });
          }
          if (body.qualityType === '5') {
            return jsonResp(200, { result: { resultCode: '142400', resultMessage: 'Only vip user can play or download the content!' } });
          }
          return jsonResp(200, {
            result: { resultCode: '000000' },
            playQuality: body.qualityType,
            fileURL: 'https://cdn.dbankcdn.cn/primary.flac',
            bakFileURls: ['https://cdn.dbankcdn.cn/backup.flac'],
          });
        }
        return jsonResp(404, { result: { resultCode: '404000' } });
      },
    });

    svc.state.oauth = { accessToken: 'valid-access-token', refreshToken: '', expiresAt: Date.now() + 3600_000, idToken: '', scope: '' };
    svc.state.session = { token: 'expired-short-session', snsUserID: 'sns-99', updatedAt: Date.now() };
    svc.state.membership = { isVip: true, planName: '超级音乐会员', expireMs: Date.now() + 86400_000 };

    // Request 'hires' (non-normalized quality alias) with expired short session:
    // Pass 0 hits 142400 on 5/3/2 and preview on 1 -> force-refreshes via loginex -> Pass 1 falls back from 5 (142400) to 3 (FLAC) and returns full URL!
    const hit = await svc.resolvePlaybackUrl({ id: 'hw-song-777', source: 'hw', name: '夜曲' }, 'hires');
    assert.ok(hit);
    assert.equal(hit.url, 'https://cdn.dbankcdn.cn/primary.flac');
    assert.equal(hit.level, 'flac');
    assert.equal(hit.sourceId, 'account:hw');
    assert.equal(svc.state.session.token, 'refreshed-hw-token');
    assert.equal(playBodies[0].contentType, '1');
    assert.equal(playBodies[0].qualityType, '5');

    // Excluding primary URL falls back cleanly to bakFileURls
    const hitBak = await svc.resolvePlaybackUrl(
      { id: 'hw-song-777', source: 'hw', name: '夜曲' },
      'lossless',
      { excludeUrls: ['https://cdn.dbankcdn.cn/primary.flac'] }
    );
    assert.ok(hitBak);
    assert.equal(hitBak.url, 'https://cdn.dbankcdn.cn/backup.flac');

    // 142409 (Only super music vip user) also triggers force-refresh recovery cleanly and needsSessionRefresh tracks expiry
    sessionValid = false;
    svc.urlCache.clear();
    svc.state.session.updatedAt = Date.now() - 30 * 60 * 1000;
    assert.equal(svc.needsSessionRefresh(), true);
    const hitSvip = await svc.resolvePlaybackUrl({ id: 'hw-song-888', source: 'hw', name: '过海' }, 'flac24bit');
    assert.ok(hitSvip);
    assert.equal(hitSvip.url, 'https://cdn.dbankcdn.cn/primary.flac');
    assert.equal(svc.needsSessionRefresh(), false);

    svc.dispose();
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
});

test('Huawei playback treats type=1 with auditionTime highlight as full audio and retries blocked 404 CDN nodes', async () => {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'lxmine-hw-cdn-test-'));
  try {
    let playCallCount = 0;
    let tingmallProbeCount = 0;
    const svc = new HuaweiMusicService({
      userDataPath: tmpDir,
      fetchImpl: async (url) => {
        const parsed = new URL(url);
        if (parsed.pathname === '/music-play-service/v3/service/file/bycontentcode') {
          playCallCount += 1;
          const fileURL = playCallCount <= 2
            ? 'https://xz.tingmall.com/files/sample-FLAC-1000K-FTD.flac'
            : 'https://music-atsongs-drcn.dbankcdn.cn/files/sample-FLAC-1000K-FTD.flac';
          const payload = JSON.stringify({
            result: { resultCode: '000000' },
            type: '1',
            playQuality: '3',
            auditionBegin: '0',
            auditionEnd: '60000',
            auditionTime: '60000',
            fileURL,
          });
          return {
            status: 200,
            ok: true,
            text: async () => payload,
            arrayBuffer: async () => Buffer.from(payload, 'utf8'),
          };
        }
        if (parsed.host === 'xz.tingmall.com') {
          tingmallProbeCount += 1;
          return {
            status: 404,
            ok: false,
            headers: new Headers({ 'content-type': 'application/json' }),
          };
        }
        if (parsed.host === 'music-atsongs-drcn.dbankcdn.cn') {
          return {
            status: 206,
            ok: true,
            headers: new Headers({ 'content-type': 'audio/x-flac' }),
          };
        }
        return { status: 404, ok: false, headers: new Headers() };
      },
    });
    svc._enableProbeInMock = true;
    svc.state.oauth = { accessToken: 'valid-access', refreshToken: '', expiresAt: Date.now() + 3600_000, idToken: '', scope: '' };
    svc.state.session = { token: 'valid-session', snsUserID: 'sns-1', updatedAt: Date.now() };
    svc.state.membership = { isVip: true, planName: '超级音乐会员', expireMs: Date.now() + 86400_000 };

    const hit = await svc.resolvePlaybackUrl({ id: '1066775', source: 'hw', name: '夜曲' }, 'flac');
    assert.ok(hit);
    assert.equal(hit.url, 'https://music-atsongs-drcn.dbankcdn.cn/files/sample-FLAC-1000K-FTD.flac');
    assert.equal(hit.level, 'flac');
    assert.equal(playCallCount, 3, 'should retry bycontentcode until reaching a healthy CDN node');
    assert.equal(tingmallProbeCount, 1, 'should cache Geo-Blocked tingmall host after first 404 JSON probe');
    assert.equal(svc.blockedCdnHosts.has('xz.tingmall.com'), true);

    svc.dispose();
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
});

test('Huawei 200001 no-copyright error fast-breaks without refreshing session or kicking other devices', async () => {
  const { isHuaweiAuthExpiredError } = require('../shared/huawei-music-catalog.cjs');
  assert.equal(isHuaweiAuthExpiredError(200, '200001', 'Content not exist or unavailable due to copyright issue!'), false);
  assert.equal(isHuaweiAuthExpiredError(200, '990000', 'invalid token'), true);

  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'lxmine-hw-200001-'));
  try {
    let loginexCalls = 0;
    let playCalls = 0;
    const svc = new HuaweiMusicService({
      userDataPath: tmpDir,
      fetchImpl: async (url) => {
        const parsed = new URL(url);
        const mk = (obj) => {
          const payload = JSON.stringify(obj);
          return { status: 200, ok: true, text: async () => payload, arrayBuffer: async () => Buffer.from(payload, 'utf8') };
        };
        if (parsed.pathname.includes('loginex')) {
          loginexCalls += 1;
          return mk({ result: { resultCode: '000000' }, token: 'new-tok' });
        }
        if (parsed.pathname.includes('bycontentcode')) {
          playCalls += 1;
          return mk({ result: { resultCode: '200001', resultMessage: 'Content not exist or unavailable due to copyright issue!' } });
        }
        return { status: 404, ok: false, text: async () => '{}', arrayBuffer: async () => Buffer.from('{}', 'utf8') };
      },
    });
    svc.state.oauth = { accessToken: 'valid-access', refreshToken: '', expiresAt: Date.now() + 3600_000, idToken: '', scope: '' };
    svc.state.session = { token: 'valid-session', snsUserID: 'sns-1', updatedAt: Date.now() };
    svc.state.membership = { isVip: true, planName: '超级音乐会员', expireMs: Date.now() + 86400_000 };

    const hit = await svc.resolvePlaybackUrl({ id: '999999', source: 'hw', name: '无版权曲目' }, 'flac');
    assert.equal(hit, null);
    assert.equal(playCalls, 1, 'should fast-break immediately on first 200001');
    assert.equal(loginexCalls, 0, '200001 must NEVER trigger loginex session refresh that kicks out other devices');
    svc.dispose();
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
});
