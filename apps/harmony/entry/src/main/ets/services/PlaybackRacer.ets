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
  actualQuality?: string;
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
  preferredPlatform?: string;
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
  const prefPlat = normalizeAccountPlatform(params.preferredPlatform ?? '');
  const accResolver = params.accountResolver;
  const lxResolver = params.lxResolver;

  const altByPlatform = new Map<string, Song>();
  if (nativePlatform.length > 0 && !params.preferCrossPlatform) altByPlatform.set(nativePlatform, params.song);
  const rawAlts = params.song.altSongs ?? [];
  for (let i = 0; i < rawAlts.length; i += 1) {
    const alt = rawAlts[i];
    const ap = normalizeAccountPlatform(alt.source ?? '');
    if (ap.length > 0 && !altByPlatform.has(ap)) altByPlatform.set(ap, alt);
  }

  const isPlatEligible = (p: string): boolean =>
    accResolver !== null && p.length > 0 && !excludeSet.has(accountIdFor(p)) && accResolver.isLoggedIn(p);
  const isPlatVip = (p: string): boolean =>
    isPlatEligible(p) && params.accountVipPriority && accResolver !== null && accResolver.isVip(p);

  const prefPlatEligible = prefPlat.length > 0 && isPlatEligible(prefPlat);
  const prefPlatVip = prefPlat.length > 0 && isPlatVip(prefPlat);
  const nativeLoggedIn = nativePlatform.length > 0 && !params.preferCrossPlatform && isPlatEligible(nativePlatform);
  const nativeHasVip = nativeLoggedIn && isPlatVip(nativePlatform);

  const rawOtherVips: string[] = [];
  if (accResolver !== null && params.accountVipPriority) {
    const rawVips = accResolver.vipPlatforms();
    for (let i = 0; i < rawVips.length; i++) {
      const norm = normalizeAccountPlatform(rawVips[i]);
      if (!norm) continue;
      if (norm === nativePlatform && !params.preferCrossPlatform) continue;
      if (excludeSet.has(accountIdFor(norm))) continue;
      if (rawOtherVips.indexOf(norm) < 0) rawOtherVips.push(norm);
    }
  }
  const otherVipPlatforms: string[] = [];
  if (prefPlat.length > 0) {
    for (let i = 0; i < rawOtherVips.length; i++) {
      if (rawOtherVips[i] === prefPlat) otherVipPlatforms.push(rawOtherVips[i]);
    }
    for (let i = 0; i < rawOtherVips.length; i++) {
      if (rawOtherVips[i] !== prefPlat) otherVipPlatforms.push(rawOtherVips[i]);
    }
  } else {
    for (let i = 0; i < rawOtherVips.length; i++) otherVipPlatforms.push(rawOtherVips[i]);
  }

  const altLoggedInPlatforms: string[] = [];
  altByPlatform.forEach((_val: Song, p: string) => {
    if (p !== nativePlatform && isPlatEligible(p)) altLoggedInPlatforms.push(p);
  });

  const hasVipLane = nativeHasVip || prefPlatVip || otherVipPlatforms.length > 0;
  const hasAnyAccountLane = hasVipLane || nativeLoggedIn || prefPlatEligible || altLoggedInPlatforms.length > 0;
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
    throw new Error('第三方音源暂不支持该音质或暂不可播放');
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
      const altTarget = altByPlatform.get(preferredBucket);
      if (altTarget) {
        pinnedHit = await accResolver.resolveNative(preferredBucket, altTarget, pinnedQ, params.excludeUrls, params.forceResolve)
          .then((hit: RacePlaybackHit | null) => (isValidRaceHit(hit) ? hit : null))
          .catch(() => null);
      }
      if (!pinnedHit) {
        pinnedHit = await accResolver.resolveCrossPlatform([preferredBucket], params.song, pinnedQ, params.excludeUrls, params.forceResolve)
          .then((hit: RacePlaybackHit | null) => (isValidRaceHit(hit) ? hit : null))
          .catch(() => null);
      }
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

  const runAccountLane = async (): Promise<RacePlaybackHit | null> => {
    if (!hasAnyAccountLane || accResolver === null) return null;
    const runDirectFor = async (plat: string): Promise<RacePlaybackHit | null> => {
      if (!isPlatEligible(plat)) return null;
      const target = altByPlatform.get(plat);
      if (!target) return null;
      const hit = await accResolver.resolveNative(plat, target, qFor(plat), params.excludeUrls, params.forceResolve)
        .then((h: RacePlaybackHit | null) => (isValidRaceHit(h) ? h : null))
        .catch(() => null);
      if (!hit) return null;
      if (plat !== nativePlatform && !hit.switched) {
        return {
          url: hit.url,
          origin: hit.origin,
          sourceId: hit.sourceId,
          sourceName: hit.sourceName,
          switched: true,
          switchedPlatform: plat,
          matchedSong: hit.matchedSong ?? target,
          trial: hit.trial,
          actualQuality: hit.actualQuality,
        };
      }
      return hit;
    };
    const runPlatformPreferDirect = async (plat: string): Promise<RacePlaybackHit | null> => {
      if (!isPlatEligible(plat)) return null;
      if (altByPlatform.has(plat)) return runDirectFor(plat);
      return accResolver.resolveCrossPlatform([plat], params.song, qFor(plat), params.excludeUrls, params.forceResolve)
        .then((h: RacePlaybackHit | null) => (isValidRaceHit(h) ? h : null))
        .catch(() => null);
    };
    const runNative = (): Promise<RacePlaybackHit | null> => {
      if (!nativeLoggedIn) return Promise.resolve(null);
      return accResolver.resolveNative(nativePlatform, params.song, qFor(nativePlatform), params.excludeUrls, params.forceResolve)
        .then((hit: RacePlaybackHit | null) => (isValidRaceHit(hit) ? hit : null))
        .catch(() => null);
    };
    const runCrossList = async (platforms: string[]): Promise<RacePlaybackHit | null> => {
      if (!platforms.length) return null;
      const searchPlats: string[] = [];
      for (let i = 0; i < platforms.length; i += 1) {
        const p = platforms[i];
        if (altByPlatform.has(p)) {
          const directHit = await runDirectFor(p);
          if (isValidRaceHit(directHit)) return directHit;
        } else {
          searchPlats.push(p);
        }
      }
      if (!searchPlats.length) return null;
      return accResolver.resolveCrossPlatform(searchPlats, params.song, qFor(searchPlats[0]), params.excludeUrls, params.forceResolve)
        .then((hit: RacePlaybackHit | null) => (isValidRaceHit(hit) ? hit : null))
        .catch(() => null);
    };
    const runAltLoggedIn = async (skipPlat: string): Promise<RacePlaybackHit | null> => {
      for (let i = 0; i < altLoggedInPlatforms.length; i += 1) {
        const p = altLoggedInPlatforms[i];
        if (p === skipPlat) continue;
        const hit = await runDirectFor(p);
        if (isValidRaceHit(hit)) return hit;
      }
      return null;
    };

    if (prefPlatEligible && prefPlat !== nativePlatform) {
      const prefHit = await runPlatformPreferDirect(prefPlat);
      if (isValidRaceHit(prefHit)) return prefHit;
      const remainingVips = otherVipPlatforms.filter((p: string) => p !== prefPlat);
      if (nativeHasVip) {
        const nh = await runNative();
        if (isValidRaceHit(nh)) return nh;
        if (remainingVips.length > 0) {
          const ch = await runCrossList(remainingVips);
          if (isValidRaceHit(ch)) return ch;
        }
        return runAltLoggedIn(prefPlat);
      }
      if (remainingVips.length > 0 && nativeLoggedIn) {
        const hit = await firstValidHit([runNative(), runCrossList(remainingVips)]);
        if (isValidRaceHit(hit)) return hit;
        return runAltLoggedIn(prefPlat);
      }
      if (remainingVips.length > 0) {
        const ch = await runCrossList(remainingVips);
        if (isValidRaceHit(ch)) return ch;
      }
      if (nativeLoggedIn) {
        const nh = await runNative();
        if (isValidRaceHit(nh)) return nh;
      }
      return runAltLoggedIn(prefPlat);
    }

    if (nativeHasVip) {
      const nh = await runNative();
      if (isValidRaceHit(nh)) return nh;
      if (otherVipPlatforms.length > 0) {
        const ch = await runCrossList(otherVipPlatforms);
        if (isValidRaceHit(ch)) return ch;
      }
      return runAltLoggedIn(nativePlatform);
    }
    if (otherVipPlatforms.length > 0 && nativeLoggedIn) {
      const hit = await firstValidHit([runNative(), runCrossList(otherVipPlatforms)]);
      if (isValidRaceHit(hit)) return hit;
      return runAltLoggedIn(nativePlatform);
    }
    if (otherVipPlatforms.length > 0) {
      const ch = await runCrossList(otherVipPlatforms);
      if (isValidRaceHit(ch)) return ch;
      return runAltLoggedIn(nativePlatform);
    }
    if (nativeLoggedIn) {
      const nh = await runNative();
      if (isValidRaceHit(nh)) return nh;
      return runAltLoggedIn(nativePlatform);
    }
    return runAltLoggedIn('');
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

  const useOfficialPriority = params.accountVipPriority && (hasVipLane || ((nativeLoggedIn || prefPlatEligible || altLoggedInPlatforms.length > 0) && params.vipGraceMs === undefined));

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
