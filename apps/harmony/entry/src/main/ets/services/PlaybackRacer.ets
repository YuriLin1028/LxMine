import { Song } from '../model/Song';

export interface RacePlaybackHit {
  url: string;
  origin: string; // 'account' | 'lx'
  sourceId: string;
  sourceName: string;
  switched: boolean;
  switchedPlatform?: string;
  matchedSong?: Song;
  trial?: boolean;
}

export interface AccountPlaybackResolver {
  isLoggedIn: (platform: string) => boolean;
  isVip: (platform: string) => boolean;
  vipPlatforms: () => string[];
  needsRefresh?: (platform: string) => boolean;
  resolveNative: (platform: string, song: Song, quality: string, excludeUrls: string[], forceResolve: boolean) => Promise<RacePlaybackHit | null>;
  resolveCrossPlatform: (platforms: string[], song: Song, quality: string, excludeUrls: string[], forceResolve: boolean) => Promise<RacePlaybackHit | null>;
}

export interface LxPlaybackResolver {
  hasSources: () => boolean;
  resolve: (
    song: Song,
    quality: string,
    excludeSourceIds: string[],
    excludeUrls: string[],
    raceAll: boolean,
    forceResolve: boolean,
    preferCrossPlatform: boolean
  ) => Promise<RacePlaybackHit | null>;
}

export interface RaceAccountAndLxParams {
  song: Song;
  quality: string;
  qualityPrefs?: Record<string, string>;
  preferredBucket?: string;
  excludeSourceIds: string[];
  excludeUrls: string[];
  raceAll: boolean;
  forceResolve: boolean;
  preferCrossPlatform: boolean;
  accountVipPriority: boolean;
  vipGraceMs?: number;
  accountResolver: AccountPlaybackResolver | null;
  lxResolver: LxPlaybackResolver | null;
}

interface LaneOutcome {
  lane: string;
  hit: RacePlaybackHit | null;
}

export function normalizeAccountPlatform(raw: string): string {
  const value = (raw || '').trim().toLowerCase();
  if (value === 'hw' || value === 'huawei') return 'hw';
  if (value === 'wy' || value === 'netease' || value === 'cloud') return 'wy';
  if (value === 'tx' || value === 'qq' || value === 'qqmusic' || value === 'tencent') return 'tx';
  if (value === 'kg' || value === 'kugou') return 'kg';
  if (value === 'kw' || value === 'kuwo') return 'kw';
  return '';
}

export function accountIdFor(platform: string): string {
  return platform ? `account:${platform}` : '';
}

export function isValidRaceHit(hit: RacePlaybackHit | null | undefined): boolean {
  if (!hit || hit.trial === true) return false;
  const u = (hit.url || '').trim();
  return u.startsWith('http://') || u.startsWith('https://');
}

function firstValidHit(promises: Promise<RacePlaybackHit | null>[]): Promise<RacePlaybackHit | null> {
  if (!promises.length) return Promise.resolve(null);
  return new Promise<RacePlaybackHit | null>((resolve) => {
    let settled = false;
    let remaining = promises.length;
    for (let i = 0; i < promises.length; i++) {
      promises[i].then((hit: RacePlaybackHit | null) => {
        if (!settled && isValidRaceHit(hit)) {
          settled = true;
          resolve(hit);
          return;
        }
        remaining -= 1;
        if (!settled && remaining <= 0) resolve(null);
      }).catch(() => {
        remaining -= 1;
        if (!settled && remaining <= 0) resolve(null);
      });
    }
  });
}

function waitHitWithTimeout(promise: Promise<RacePlaybackHit | null>, ms: number): Promise<RacePlaybackHit | null> {
  const budget = Math.max(0, ms);
  if (budget <= 0) return Promise.resolve(null);
  return new Promise<RacePlaybackHit | null>((resolve) => {
    let done = false;
    const timer = setTimeout(() => {
      if (!done) {
        done = true;
        resolve(null);
      }
    }, budget);
    promise.then((hit: RacePlaybackHit | null) => {
      if (!done) {
        done = true;
        clearTimeout(timer);
        resolve(isValidRaceHit(hit) ? hit : null);
      }
    }).catch(() => {
      if (!done) {
        done = true;
        clearTimeout(timer);
        resolve(null);
      }
    });
  });
}

export async function raceAccountAndLx(params: RaceAccountAndLxParams): Promise<RacePlaybackHit> {
  const excludeSet = new Set<string>(params.excludeSourceIds);
  const nativePlatform = normalizeAccountPlatform(params.song.source ?? '');
  const nativeAccountId = accountIdFor(nativePlatform);
  const accResolver = params.accountResolver;
  const lxResolver = params.lxResolver;

  const nativeLoggedIn = accResolver !== null &&
    nativePlatform.length > 0 &&
    !params.preferCrossPlatform &&
    !excludeSet.has(nativeAccountId) &&
    accResolver.isLoggedIn(nativePlatform);
  const nativeHasVip = nativeLoggedIn && params.accountVipPriority && accResolver !== null && accResolver.isVip(nativePlatform);

  const otherVipPlatforms: string[] = [];
  if (accResolver !== null && params.accountVipPriority) {
    const rawVips = accResolver.vipPlatforms();
    for (let i = 0; i < rawVips.length; i++) {
      const norm = normalizeAccountPlatform(rawVips[i]);
      if (!norm) continue;
      if (norm === nativePlatform && !params.preferCrossPlatform) continue;
      if (excludeSet.has(accountIdFor(norm))) continue;
      if (otherVipPlatforms.indexOf(norm) < 0) otherVipPlatforms.push(norm);
    }
  }

  const hasVipLane = nativeHasVip || otherVipPlatforms.length > 0;
  const hasAnyAccountLane = hasVipLane || nativeLoggedIn;
  const hasLxSources = lxResolver !== null && lxResolver.hasSources();
  const qFor = (bucket: string): string => {
    const prefs = params.qualityPrefs;
    if (prefs && typeof prefs[bucket] === 'string' && prefs[bucket].trim().length > 0) {
      return prefs[bucket].trim();
    }
    return params.quality;
  };
  const rawPreferred = (params.preferredBucket ?? '').trim().toLowerCase();
  const preferredBucket = rawPreferred === 'lx' ? 'lx' : normalizeAccountPlatform(rawPreferred);

  // 切音质等场景显式锁定当前播放通道，严禁跨平台乱跳
  if (preferredBucket === 'lx' && hasLxSources && lxResolver !== null) {
    const pinnedLx = await lxResolver.resolve(
      params.song,
      qFor('lx'),
      params.excludeSourceIds,
      params.excludeUrls,
      params.raceAll,
      params.forceResolve,
      params.preferCrossPlatform
    ).then((hit: RacePlaybackHit | null) => (isValidRaceHit(hit) ? hit : null)).catch(() => null);
    if (pinnedLx && isValidRaceHit(pinnedLx)) return pinnedLx;
  } else if (
    preferredBucket.length > 0 &&
    preferredBucket !== 'lx' &&
    accResolver !== null &&
    !excludeSet.has(accountIdFor(preferredBucket)) &&
    accResolver.isLoggedIn(preferredBucket)
  ) {
    const pinnedQ = qFor(preferredBucket);
    let pinnedHit: RacePlaybackHit | null = null;
    if (preferredBucket === nativePlatform && !params.preferCrossPlatform) {
      pinnedHit = await accResolver.resolveNative(preferredBucket, params.song, pinnedQ, params.excludeUrls, params.forceResolve)
        .then((hit: RacePlaybackHit | null) => (isValidRaceHit(hit) ? hit : null))
        .catch(() => null);
    } else {
      pinnedHit = await accResolver.resolveCrossPlatform([preferredBucket], params.song, pinnedQ, params.excludeUrls, params.forceResolve)
        .then((hit: RacePlaybackHit | null) => (isValidRaceHit(hit) ? hit : null))
        .catch(() => null);
    }
    if (pinnedHit && isValidRaceHit(pinnedHit)) return pinnedHit;
    if (hasLxSources && lxResolver !== null) {
      const lxFallback = await lxResolver.resolve(
        params.song,
        qFor('lx'),
        params.excludeSourceIds,
        params.excludeUrls,
        params.raceAll,
        params.forceResolve,
        params.preferCrossPlatform
      ).then((hit: RacePlaybackHit | null) => (isValidRaceHit(hit) ? hit : null)).catch(() => null);
      if (lxFallback && isValidRaceHit(lxFallback)) return lxFallback;
    }
    throw new Error('当前通道暂不支持该音质或暂不可播放');
  }

  const runAccountLane = (): Promise<RacePlaybackHit | null> => {
    if (!hasAnyAccountLane || accResolver === null) return Promise.resolve(null);
    const runNative = (): Promise<RacePlaybackHit | null> => {
      if (!nativeLoggedIn) return Promise.resolve(null);
      return accResolver.resolveNative(nativePlatform, params.song, qFor(nativePlatform), params.excludeUrls, params.forceResolve)
        .then((hit: RacePlaybackHit | null) => (isValidRaceHit(hit) ? hit : null))
        .catch(() => null);
    };
    const runCross = (): Promise<RacePlaybackHit | null> => {
      if (!otherVipPlatforms.length) return Promise.resolve(null);
      return accResolver.resolveCrossPlatform(otherVipPlatforms, params.song, params.quality, params.excludeUrls, params.forceResolve)
        .then((hit: RacePlaybackHit | null) => (isValidRaceHit(hit) ? hit : null))
        .catch(() => null);
    };
    if (nativeHasVip) {
      return runNative().then((hit: RacePlaybackHit | null) => {
        if (isValidRaceHit(hit)) return hit;
        if (otherVipPlatforms.length > 0) return runCross();
        return null;
      });
    }
    if (otherVipPlatforms.length > 0 && nativeLoggedIn) {
      return firstValidHit([runNative(), runCross()]);
    }
    if (otherVipPlatforms.length > 0) return runCross();
    return runNative();
  };

  const runLxLane = (): Promise<RacePlaybackHit | null> => {
    if (!hasLxSources || lxResolver === null) return Promise.resolve(null);
    return lxResolver.resolve(
      params.song,
      qFor('lx'),
      params.excludeSourceIds,
      params.excludeUrls,
      params.raceAll,
      params.forceResolve,
      params.preferCrossPlatform
    ).then((hit: RacePlaybackHit | null) => (isValidRaceHit(hit) ? hit : null))
      .catch(() => null);
  };

  if (!hasAnyAccountLane) {
    const lxHit = await runLxLane();
    if (lxHit && isValidRaceHit(lxHit)) return lxHit;
    throw new Error('暂未找到可用完整音源');
  }
  if (!hasLxSources) {
    const accHit = await runAccountLane();
    if (accHit && isValidRaceHit(accHit)) return accHit;
    throw new Error('当前账号暂无法播放此曲目，请检查会员权限或导入更多音源');
  }

  const useOfficialPriority = params.accountVipPriority && (hasVipLane || (nativeLoggedIn && params.vipGraceMs === undefined));

  if (!useOfficialPriority) {
    const accountPromise = runAccountLane();
    const lxPromise = runLxLane();
    const winner = await firstValidHit([accountPromise, lxPromise]);
    if (winner && isValidRaceHit(winner)) return winner;
    throw new Error('暂未找到可用完整音源');
  }

  let isVipRefreshing = false;
  if (hasVipLane && accResolver !== null && accResolver.needsRefresh) {
    if (nativeHasVip && accResolver.needsRefresh(nativePlatform)) {
      isVipRefreshing = true;
    } else {
      for (let i = 0; i < otherVipPlatforms.length; i++) {
        if (accResolver.needsRefresh(otherVipPlatforms[i])) {
          isVipRefreshing = true;
          break;
        }
      }
    }
  }
  const defaultGrace = hasVipLane ? (isVipRefreshing ? 6000 : 3600) : 1800;
  const grace = params.vipGraceMs !== undefined ? Math.max(0, params.vipGraceMs) : defaultGrace;
  const defaultHeadStart = params.vipGraceMs !== undefined
    ? 0
    : (hasVipLane ? (isVipRefreshing ? 2200 : 1400) : 850);
  const headStartMs = Math.min(grace, defaultHeadStart);

  let accountSettled = false;
  let accountResult: RacePlaybackHit | null = null;
  const accountPromise = runAccountLane().then((hit: RacePlaybackHit | null): RacePlaybackHit | null => {
    accountSettled = true;
    accountResult = (hit && isValidRaceHit(hit)) ? hit : null;
    return accountResult;
  });

  if (headStartMs > 0) {
    await new Promise<void>((resolve) => {
      let done = false;
      const timer = setTimeout(() => {
        if (!done) {
          done = true;
          resolve();
        }
      }, headStartMs);
      accountPromise.then(() => {
        if (!done) {
          done = true;
          clearTimeout(timer);
          resolve();
        }
      });
    });
    if (accountSettled) {
      if (accountResult && isValidRaceHit(accountResult)) return accountResult;
      const lxHit = await runLxLane();
      if (lxHit && isValidRaceHit(lxHit)) return lxHit;
      throw new Error('暂未找到可用完整音源');
    }
  }

  const lxPromise = runLxLane();
  const remainingGrace = Math.max(0, grace - headStartMs);
  const first: LaneOutcome = await Promise.race([
    accountPromise.then((hit: RacePlaybackHit | null): LaneOutcome => ({ lane: 'account', hit })),
    lxPromise.then((hit: RacePlaybackHit | null): LaneOutcome => ({ lane: 'lx', hit })),
  ]);

  if (first.lane === 'account') {
    if (first.hit && isValidRaceHit(first.hit)) return first.hit;
    const lxHit = await lxPromise;
    if (lxHit && isValidRaceHit(lxHit)) return lxHit;
    throw new Error('暂未找到可用完整音源');
  }

  if (first.hit && isValidRaceHit(first.hit)) {
    const vipHit = await waitHitWithTimeout(accountPromise, remainingGrace);
    if (vipHit && isValidRaceHit(vipHit)) return vipHit;
    return first.hit;
  }

  const accountHit = await accountPromise;
  if (accountHit && isValidRaceHit(accountHit)) return accountHit;
  throw new Error('暂未找到可用完整音源');
}
