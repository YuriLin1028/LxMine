'use strict';

/**
 * Shared VIP-Prioritized Concurrent Playback Racing Arbitrator.
 *
 * Strategy:
 * 1. Inspect the track's native platform and all logged-in accounts' verified VIP status.
 * 2. Launch the Account Lane (native VIP -> cross-platform VIP / native free) AND
 *    the LX Third-Party Source Lane CONCURRENTLY at t = 0 so fallback has zero extra latency.
 * 3. Arbitration:
 *    - When user has verified VIP (`hasVipLane = true` & `accountVipPriority = true`):
 *      * If Account Lane resolves with a verified full-length URL first -> return immediately!
 *      * If Account Lane settles with null/error first -> immediately return/await LX Lane!
 *      * If LX Lane resolves first -> wait at most `vipGraceMs` (default 900ms) OR until Account
 *        Lane settles (whichever comes first). If Account Lane succeeds in that window, prefer
 *        the VIP account URL; otherwise immediately return the already-ready LX result smoothly!
 *    - When user does NOT have verified VIP (`hasVipLane = false`):
 *      * Race Account Lane (ordinary free tracks only, strict trial rejection) head-to-head
 *        against LX Lane (`firstValid`), returning whichever produces a verified full-length URL
 *        first with 0ms artificial delay.
 */

const { qualityForBucket } = require('./quality-catalog.cjs');

const PLAYBACK_ACCOUNT_PLATFORMS = ['hw', 'tx', 'wy', 'kg', 'kw'];

function normalizeAccountPlatform(raw) {
  const value = String(raw || '').trim().toLowerCase();
  if (value === 'hw' || value === 'huawei') return 'hw';
  if (value === 'wy' || value === 'netease' || value === 'cloud') return 'wy';
  if (value === 'tx' || value === 'qq' || value === 'qqmusic') return 'tx';
  if (value === 'kg' || value === 'kugou') return 'kg';
  if (value === 'kw' || value === 'kuwo') return 'kw';
  return '';
}

function isValidPlayableHit(hit) {
  return Boolean(
    hit &&
    typeof hit === 'object' &&
    typeof hit.url === 'string' &&
    /^https?:\/\//i.test(hit.url.trim()) &&
    hit.trial !== true
  );
}

function accountIdFor(platform) {
  return platform ? `account:${platform}` : '';
}

/**
 * Resolves the first promise that yields a valid playable hit; if all settle
 * invalid/rejected, returns null.
 */
function firstValidHit(promises) {
  const list = (Array.isArray(promises) ? promises : []).filter(Boolean);
  if (!list.length) return Promise.resolve(null);
  return new Promise((resolve) => {
    let settled = false;
    let remaining = list.length;
    for (const p of list) {
      Promise.resolve(p).then(
        (hit) => {
          if (!settled && isValidPlayableHit(hit)) {
            settled = true;
            resolve(hit);
            return;
          }
          remaining -= 1;
          if (!settled && remaining <= 0) resolve(null);
        },
        () => {
          remaining -= 1;
          if (!settled && remaining <= 0) resolve(null);
        }
      );
    }
  });
}

function waitWithTimeout(promise, ms) {
  const budget = Math.max(0, Number(ms) || 0);
  if (budget <= 0) return Promise.resolve(null);
  return new Promise((resolve) => {
    let done = false;
    const timer = setTimeout(() => {
      if (!done) {
        done = true;
        resolve(null);
      }
    }, budget);
    if (typeof timer.unref === 'function') timer.unref();
    Promise.resolve(promise).then(
      (value) => {
        if (!done) {
          done = true;
          clearTimeout(timer);
          resolve(isValidPlayableHit(value) ? value : null);
        }
      },
      () => {
        if (!done) {
          done = true;
          clearTimeout(timer);
          resolve(null);
        }
      }
    );
  });
}

async function raceAccountAndLx({
  song,
  quality = '128k',
  options = {},
  accountResolver = null,
  lxResolver = null,
}) {
  const opts = options && typeof options === 'object' ? options : {};
  const excludeSet = new Set(Array.isArray(opts.excludeSourceIds) ? opts.excludeSourceIds.map(String) : []);
  const accountVipPriority = opts.accountVipPriority !== false;
  const preferCross = opts.preferCrossPlatform === true;
  const rawPreferred = String(opts.preferredBucket || '').trim().toLowerCase();
  const preferredBucket = rawPreferred === 'lx' ? 'lx' : normalizeAccountPlatform(rawPreferred);
  const preferredPlatform = normalizeAccountPlatform(opts.preferredPlatform || '');

  const nativePlatform = normalizeAccountPlatform(song && (song.lxSource || song.source || song.provider));
  const nativeAccountId = accountIdFor(nativePlatform);

  const altByPlatform = new Map();
  if (song && !preferCross && nativePlatform) altByPlatform.set(nativePlatform, song);
  if (song && Array.isArray(song.altSongs)) {
    for (const alt of song.altSongs) {
      if (!alt || typeof alt !== 'object') continue;
      const ap = normalizeAccountPlatform(alt.lxSource || alt.source || alt.provider);
      if (ap && !altByPlatform.has(ap)) altByPlatform.set(ap, alt);
    }
  }

  const hasAccountSupport = Boolean(accountResolver && typeof accountResolver.isLoggedIn === 'function');
  const isPlatEligible = (p) => Boolean(hasAccountSupport && p && !excludeSet.has(accountIdFor(p)) && accountResolver.isLoggedIn(p));
  const isPlatVip = (p) => Boolean(isPlatEligible(p) && accountVipPriority && typeof accountResolver.isVip === 'function' && accountResolver.isVip(p));

  const preferredPlatformEligible = Boolean(preferredPlatform && isPlatEligible(preferredPlatform));
  const preferredPlatformVip = Boolean(preferredPlatform && isPlatVip(preferredPlatform));
  const nativeLoggedIn = Boolean(nativePlatform && !preferCross && isPlatEligible(nativePlatform));
  const nativeHasVip = Boolean(nativeLoggedIn && isPlatVip(nativePlatform));

  const rawOtherVips = (hasAccountSupport && accountVipPriority && typeof accountResolver.vipPlatforms === 'function')
    ? accountResolver.vipPlatforms().filter((p) => {
        const norm = normalizeAccountPlatform(p);
        if (!norm) return false;
        if (norm === nativePlatform && !preferCross) return false;
        return !excludeSet.has(accountIdFor(norm));
      })
    : [];
  const otherVipPlatforms = preferredPlatform
    ? [
        ...rawOtherVips.filter((p) => normalizeAccountPlatform(p) === preferredPlatform),
        ...rawOtherVips.filter((p) => normalizeAccountPlatform(p) !== preferredPlatform),
      ]
    : rawOtherVips;

  const altLoggedInPlatforms = Array.from(altByPlatform.keys()).filter((p) => p !== nativePlatform && isPlatEligible(p));

  const hasVipLane = nativeHasVip || preferredPlatformVip || otherVipPlatforms.length > 0;
  const hasAnyAccountLane = hasVipLane || nativeLoggedIn || preferredPlatformEligible || altLoggedInPlatforms.length > 0;
  const hasLxSources = Boolean(lxResolver && typeof lxResolver.hasSources === 'function' && lxResolver.hasSources());
  const qualityPrefs = opts.qualityPrefs && typeof opts.qualityPrefs === 'object' ? opts.qualityPrefs : null;
  const qualityFor = (bucket) => (qualityPrefs ? qualityForBucket(qualityPrefs, bucket, quality) : quality);

  // Explicit lane pinning (e.g., user switched quality in Player More):
  // Stay locked on the active official platform or third-party lane so switching quality never jumps platforms!
  if (preferredBucket === 'lx' && hasLxSources && typeof lxResolver.resolve === 'function') {
    const pinnedLx = await Promise.resolve(lxResolver.resolve(song, qualityFor('lx'), { ...opts, isCancelled: () => false })).catch(() => null);
    if (isValidPlayableHit(pinnedLx)) return pinnedLx;
    throw new Error('第三方音源暂不支持该音质或暂不可播放');
  } else if (preferredBucket && preferredBucket !== 'lx' && hasAccountSupport && !excludeSet.has(accountIdFor(preferredBucket)) && accountResolver.isLoggedIn(preferredBucket)) {
    const pinnedQ = qualityFor(preferredBucket);
    let pinnedHit = null;
    if (preferredBucket === nativePlatform && !preferCross && typeof accountResolver.resolveNative === 'function') {
      pinnedHit = await Promise.resolve(accountResolver.resolveNative(preferredBucket, song, pinnedQ, opts)).catch(() => null);
    } else {
      const altTarget = altByPlatform.get(preferredBucket);
      if (altTarget && typeof accountResolver.resolveNative === 'function') {
        pinnedHit = await Promise.resolve(accountResolver.resolveNative(preferredBucket, altTarget, pinnedQ, opts)).catch(() => null);
      }
      if (!isValidPlayableHit(pinnedHit) && typeof accountResolver.resolveCrossPlatform === 'function') {
        pinnedHit = await Promise.resolve(accountResolver.resolveCrossPlatform([preferredBucket], song, pinnedQ, opts)).catch(() => null);
      }
    }
    if (isValidPlayableHit(pinnedHit)) return pinnedHit;
    if (hasLxSources && typeof lxResolver.resolve === 'function') {
      const lxFallback = await Promise.resolve(lxResolver.resolve(song, qualityFor('lx'), { ...opts, isCancelled: () => false })).catch(() => null);
      if (isValidPlayableHit(lxFallback)) return lxFallback;
    }
    throw new Error('当前通道暂不支持该音质或暂不可播放');
  }

  const safeAccountLane = () => {
    if (!hasAnyAccountLane) return Promise.resolve(null);
    const runDirectFor = (plat) => {
      if (!isPlatEligible(plat) || typeof accountResolver.resolveNative !== 'function') return Promise.resolve(null);
      const target = altByPlatform.get(plat);
      if (!target) return Promise.resolve(null);
      return Promise.resolve(accountResolver.resolveNative(plat, target, qualityFor(plat), opts))
        .then((hit) => {
          if (!isValidPlayableHit(hit)) return null;
          if (plat !== nativePlatform && !hit.switched) {
            return Object.assign({}, hit, { switched: true, switchedPlatform: plat, matchedSong: hit.matchedSong || target });
          }
          return hit;
        })
        .catch(() => null);
    };
    const runPlatformPreferDirect = (plat) => {
      if (!isPlatEligible(plat)) return Promise.resolve(null);
      if (altByPlatform.has(plat) && typeof accountResolver.resolveNative === 'function') {
        return runDirectFor(plat);
      }
      if (typeof accountResolver.resolveCrossPlatform === 'function') {
        return Promise.resolve(accountResolver.resolveCrossPlatform([plat], song, qualityFor(plat), { ...opts, qualityFor })).catch(() => null);
      }
      return Promise.resolve(null);
    };
    const runNative = () => (
      nativeLoggedIn && typeof accountResolver.resolveNative === 'function'
        ? Promise.resolve(accountResolver.resolveNative(nativePlatform, song, qualityFor(nativePlatform), opts)).catch(() => null)
        : Promise.resolve(null)
    );
    const runCrossList = async (platforms) => {
      const list = (Array.isArray(platforms) ? platforms : []).filter(Boolean);
      if (!list.length) return null;
      // First try direct altSongs IDs for any platforms in list (instant, zero search latency)
      const directPlats = list.filter((p) => altByPlatform.has(p));
      for (const p of directPlats) {
        const hit = await runDirectFor(p);
        if (isValidPlayableHit(hit)) return hit;
      }
      const searchPlats = list.filter((p) => !altByPlatform.has(p));
      if (!searchPlats.length || typeof accountResolver.resolveCrossPlatform !== 'function') return null;
      return Promise.resolve(accountResolver.resolveCrossPlatform(searchPlats, song, qualityFor(searchPlats[0]), { ...opts, qualityFor })).catch(() => null);
    };
    const runAltLoggedIn = async (skipPlat) => {
      for (const p of altLoggedInPlatforms) {
        if (p === skipPlat) continue;
        const hit = await runDirectFor(p);
        if (isValidPlayableHit(hit)) return hit;
      }
      return null;
    };

    // If user explicitly configured a preferred playback platform and is logged in to it,
    // try that platform FIRST (direct altSong if available, else cross-platform match),
    // then seamlessly fall back to native/other VIP/direct alternates.
    if (preferredPlatformEligible && preferredPlatform !== nativePlatform) {
      return (async () => {
        const prefHit = await runPlatformPreferDirect(preferredPlatform);
        if (isValidPlayableHit(prefHit)) return prefHit;
        const remainingVips = otherVipPlatforms.filter((p) => normalizeAccountPlatform(p) !== preferredPlatform);
        if (nativeHasVip) {
          const nh = await runNative();
          if (isValidPlayableHit(nh)) return nh;
          if (remainingVips.length) {
            const ch = await runCrossList(remainingVips);
            if (isValidPlayableHit(ch)) return ch;
          }
          return runAltLoggedIn(preferredPlatform);
        }
        if (remainingVips.length > 0 && nativeLoggedIn) {
          const hit = await firstValidHit([runNative(), runCrossList(remainingVips)]);
          if (isValidPlayableHit(hit)) return hit;
          return runAltLoggedIn(preferredPlatform);
        }
        if (remainingVips.length > 0) {
          const ch = await runCrossList(remainingVips);
          if (isValidPlayableHit(ch)) return ch;
        }
        if (nativeLoggedIn) {
          const nh = await runNative();
          if (isValidPlayableHit(nh)) return nh;
        }
        return runAltLoggedIn(preferredPlatform);
      })();
    }

    if (nativeHasVip) {
      // Native VIP first; if restricted/unavailable on native platform, seamlessly try other VIP platforms, then direct alternates.
      return runNative().then((hit) => {
        if (isValidPlayableHit(hit)) return hit;
        if (otherVipPlatforms.length > 0) return runCrossList(otherVipPlatforms).then((ch) => (isValidPlayableHit(ch) ? ch : runAltLoggedIn(nativePlatform)));
        return runAltLoggedIn(nativePlatform);
      });
    }
    if (otherVipPlatforms.length > 0 && nativeLoggedIn) {
      // Ordinary native account + VIP on another platform: launch concurrently, prefer whichever valid official hit resolves first.
      return firstValidHit([runNative(), runCrossList(otherVipPlatforms)]).then((hit) => (isValidPlayableHit(hit) ? hit : runAltLoggedIn(nativePlatform)));
    }
    if (otherVipPlatforms.length > 0) {
      return runCrossList(otherVipPlatforms).then((hit) => (isValidPlayableHit(hit) ? hit : runAltLoggedIn(nativePlatform)));
    }
    if (nativeLoggedIn) {
      return runNative().then((hit) => (isValidPlayableHit(hit) ? hit : runAltLoggedIn(nativePlatform)));
    }
    return runAltLoggedIn('');
  };

  let lxCancelled = false;
  const lxOpts = { ...opts, isCancelled: () => lxCancelled };
  const safeLxLane = () => {
    if (!hasLxSources || typeof lxResolver.resolve !== 'function') return Promise.resolve(null);
    return Promise.resolve(lxResolver.resolve(song, qualityFor('lx'), lxOpts)).catch(() => null);
  };

  // Pure single-lane fast paths
  if (!hasAnyAccountLane) {
    const lxHit = await safeLxLane();
    if (isValidPlayableHit(lxHit)) return lxHit;
    throw new Error('暂未找到可用完整音源');
  }
  if (!hasLxSources) {
    const accHit = await safeAccountLane();
    if (isValidPlayableHit(accHit)) return accHit;
    throw new Error('当前账号暂无法播放此曲目，请检查会员权限或导入更多音源');
  }

  // Prefer official account when accountVipPriority is enabled (both VIP and ordinary logged-in accounts).
  // Keep explicit vipGraceMs on non-VIP backward-compatible with strict head-to-head race tests.
  const useOfficialPriority = accountVipPriority && (hasVipLane || ((nativeLoggedIn || preferredPlatformEligible || altLoggedInPlatforms.length > 0) && opts.vipGraceMs == null));

  // Case B: Third-party priority (accountVipPriority === false) or explicit non-VIP head-to-head race.
  if (!useOfficialPriority) {
    const accountPromise = safeAccountLane().then((hit) => (isValidPlayableHit(hit) ? hit : null));
    const lxPromise = safeLxLane().then((hit) => (isValidPlayableHit(hit) ? hit : null));
    const winner = await firstValidHit([accountPromise, lxPromise]);
    lxCancelled = true;
    if (isValidPlayableHit(winner)) return winner;
    throw new Error('暂未找到可用完整音源');
  }

  // Case A: Official-source priority -> give Official Account lane a crisp head-start BEFORE spawning
  // dozens of third-party LX scripts; if official hits VIP/copyright/offline restriction it fast-fails
  // in ~80-250ms, immediately cancelling the head-start and launching LX with zero wasted wait!
  const isVipRefreshing = Boolean(
    hasVipLane &&
    hasAccountSupport &&
    typeof accountResolver.needsRefresh === 'function' &&
    (
      (nativeHasVip && accountResolver.needsRefresh(nativePlatform)) ||
      otherVipPlatforms.some((p) => accountResolver.needsRefresh(p))
    )
  );
  const defaultGrace = hasVipLane ? (isVipRefreshing ? 6000 : 3600) : 1800;
  const vipGraceMs = opts.vipGraceMs != null ? Math.max(0, Number(opts.vipGraceMs) || 0) : defaultGrace;
  const defaultHeadStart = opts.vipGraceMs != null
    ? 0
    : (hasVipLane ? (isVipRefreshing ? 2200 : 1400) : 850);
  const headStartMs = opts.vipHeadStartMs != null
    ? Math.max(0, Math.min(vipGraceMs, Number(opts.vipHeadStartMs) || 0))
    : Math.min(vipGraceMs, defaultHeadStart);

  let accountSettled = false;
  let accountResult = null;
  const accountPromise = safeAccountLane().then((hit) => {
    accountSettled = true;
    accountResult = isValidPlayableHit(hit) ? hit : null;
    return accountResult;
  });

  if (headStartMs > 0) {
    await new Promise((resolve) => {
      let done = false;
      const timer = setTimeout(() => {
        if (!done) {
          done = true;
          resolve();
        }
      }, headStartMs);
      if (typeof timer.unref === 'function') timer.unref();
      accountPromise.then(() => {
        if (!done) {
          done = true;
          clearTimeout(timer);
          resolve();
        }
      });
    });
    if (accountSettled) {
      if (isValidPlayableHit(accountResult)) {
        lxCancelled = true;
        return accountResult;
      }
      // VIP account settled empty/offline fast (e.g. 80ms) -> immediately fall back to LX lane!
      const lxHit = await safeLxLane().then((hit) => (isValidPlayableHit(hit) ? hit : null));
      if (isValidPlayableHit(lxHit)) return lxHit;
      throw new Error('暂未找到可用完整音源');
    }
  }

  // Head-start elapsed (or headStartMs === 0) while VIP is still in-flight: launch LX lane concurrently!
  const lxPromise = safeLxLane().then((hit) => (isValidPlayableHit(hit) ? hit : null));
  const remainingGraceMs = Math.max(0, vipGraceMs - headStartMs);

  const first = await Promise.race([
    accountPromise.then((hit) => ({ lane: 'account', hit })),
    lxPromise.then((hit) => ({ lane: 'lx', hit })),
  ]);

  if (first.lane === 'account') {
    if (isValidPlayableHit(first.hit)) {
      lxCancelled = true;
      return first.hit;
    }
    // Account VIP lane failed/rejected early -> immediately return already-racing LX lane!
    const lxHit = await lxPromise;
    if (isValidPlayableHit(lxHit)) return lxHit;
    throw new Error('暂未找到可用完整音源');
  }

  // LX lane settled first!
  if (isValidPlayableHit(first.hit)) {
    // Give VIP Account lane the remaining grace window to finish (resolves early if account fails!).
    const accountHit = await waitWithTimeout(accountPromise, remainingGraceMs);
    if (isValidPlayableHit(accountHit)) {
      lxCancelled = true;
      return accountHit;
    }
    return first.hit;
  }

  // LX lane failed -> wait for Account VIP lane.
  const accountHit = await accountPromise;
  if (isValidPlayableHit(accountHit)) return accountHit;
  throw new Error('暂未找到可用完整音源');
}

module.exports = {
  PLAYBACK_ACCOUNT_PLATFORMS,
  normalizeAccountPlatform,
  isValidPlayableHit,
  accountIdFor,
  firstValidHit,
  raceAccountAndLx,
};
