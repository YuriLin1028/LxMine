'use strict';

const QUALITY_BUCKETS = ['hw', 'tx', 'wy', 'kg', 'kw', 'lx'];

const QUALITY_BUCKET_LABELS = {
  hw: '华为音乐',
  tx: 'QQ 音乐',
  wy: '网易云音乐',
  kg: '酷狗音乐',
  kw: '酷我音乐',
  lx: '第三方音源',
};

const QUALITY_CATALOG = {
  hw: [
    { value: '128k', label: '标准 128k', shortLabel: '标准', minTier: 0 },
    { value: '320k', label: '高清 HQ', shortLabel: '高清', minTier: 1 },
    { value: 'flac', label: '无损 SQ', shortLabel: '无损', minTier: 1 },
    { value: 'flac24bit', label: 'Hi-Res 无损', shortLabel: 'Hi-Res', minTier: 1 },
    { value: 'spatial', label: '空间音频', shortLabel: '空间音频', minTier: 3 },
    { value: 'ultrahd', label: '超高清音频', shortLabel: '超高清', minTier: 3 },
  ],
  tx: [
    { value: '128k', label: '标准品质', shortLabel: '标准', minTier: 0 },
    { value: '320k', label: 'HQ 高品质', shortLabel: 'HQ', minTier: 1 },
    { value: 'flac', label: 'SQ 无损', shortLabel: 'SQ无损', minTier: 1 },
    { value: 'flac24bit', label: 'Hi-Res', shortLabel: 'Hi-Res', minTier: 2 },
    { value: 'master', label: '臻品母带', shortLabel: '母带', minTier: 2 },
  ],
  wy: [
    { value: '128k', label: '标准', shortLabel: '标准', minTier: 0 },
    { value: '320k', label: '极高 (HQ)', shortLabel: '极高', minTier: 0 },
    { value: 'flac', label: '无损 (SQ)', shortLabel: '无损', minTier: 1 },
    { value: 'flac24bit', label: 'Hi-Res', shortLabel: 'Hi-Res', minTier: 1 },
    { value: 'jyeffect', label: '高清臻音', shortLabel: '臻音', minTier: 2 },
    { value: 'sky', label: '沉浸环绕声', shortLabel: '环绕声', minTier: 2 },
    { value: 'jymaster', label: '超清母带', shortLabel: '母带', minTier: 2 },
  ],
  kg: [
    { value: '128k', label: '标准音质', shortLabel: '标准', minTier: 0 },
    { value: '320k', label: '高品 320k', shortLabel: '高品', minTier: 1 },
    { value: 'flac', label: '无损 FLAC', shortLabel: '无损', minTier: 1 },
    { value: 'flac24bit', label: 'Hi-Res / 蝰蛇母带', shortLabel: '母带', minTier: 2 },
  ],
  kw: [
    { value: '128k', label: '标准音质', shortLabel: '标准', minTier: 0 },
    { value: '320k', label: '超品 320k', shortLabel: '超品', minTier: 1 },
    { value: 'flac', label: '无损 FLAC', shortLabel: '无损', minTier: 1 },
    { value: 'flac24bit', label: '至臻母带', shortLabel: '母带', minTier: 2 },
  ],
  lx: [
    { value: '128k', label: '标准 128k', shortLabel: '标准', minTier: 0 },
    { value: '320k', label: '高品质 320k', shortLabel: '高品质', minTier: 0 },
    { value: 'flac', label: '无损 FLAC', shortLabel: '无损', minTier: 0 },
    { value: 'flac24bit', label: 'Hi-Res 无损', shortLabel: 'Hi-Res', minTier: 0 },
  ],
};

function normalizeQualityBucket(raw) {
  const s = String(raw || '').trim().toLowerCase();
  if (s === 'hw' || s === 'huawei' || s === 'account:hw') return 'hw';
  if (s === 'tx' || s === 'qq' || s === 'qqmusic' || s === 'account:tx') return 'tx';
  if (s === 'wy' || s === 'netease' || s === 'cloud' || s === 'account:wy') return 'wy';
  if (s === 'kg' || s === 'kugou' || s === 'account:kg') return 'kg';
  if (s === 'kw' || s === 'kuwo' || s === 'account:kw') return 'kw';
  return 'lx';
}

function qualityOptionsFor(bucket, maxTier = 99) {
  const b = normalizeQualityBucket(bucket);
  const all = QUALITY_CATALOG[b] || QUALITY_CATALOG.lx;
  if (maxTier == null || !Number.isFinite(Number(maxTier)) || Number(maxTier) >= 99) return all;
  const cap = Math.max(0, Number(maxTier));
  const filtered = all.filter((o) => (o.minTier || 0) <= cap);
  return filtered.length ? filtered : [all[0]];
}

function normalizeQualityValue(bucket, raw, fallback = 'flac') {
  const opts = qualityOptionsFor(bucket);
  const v = String(raw || '').trim().toLowerCase();
  const alias = v === 'lossless' ? 'flac'
    : (v === 'hires' ? 'flac24bit'
      : (v === 'uhd' ? 'ultrahd'
        : (v === 'exhigh' || v === 'hq' ? '320k'
          : (v === 'standard' ? '128k' : v))));
  if (opts.some((o) => o.value === alias)) return alias;
  const fb = String(fallback || 'flac').trim().toLowerCase();
  if (opts.some((o) => o.value === fb)) return fb;
  return opts[Math.min(2, opts.length - 1)].value;
}

function clampQualityForTier(bucket, raw, maxTier = 99, fallback = '128k') {
  const allowed = qualityOptionsFor(bucket, maxTier);
  const norm = normalizeQualityValue(bucket, raw, fallback);
  if (allowed.some((o) => o.value === norm)) return norm;
  return allowed[allowed.length - 1].value;
}

function normalizeQualityPrefs(raw, legacyQuality = 'flac') {
  const src = raw && typeof raw === 'object' ? raw : {};
  const base = String(legacyQuality || 'flac').trim().toLowerCase() || 'flac';
  const out = {};
  for (const b of QUALITY_BUCKETS) {
    out[b] = normalizeQualityValue(b, src[b] != null ? src[b] : base, base);
  }
  return out;
}

function qualityForBucket(prefs, bucket, fallback = 'flac') {
  const b = normalizeQualityBucket(bucket);
  const raw = prefs && typeof prefs === 'object' ? prefs[b] : '';
  return normalizeQualityValue(b, raw || fallback, fallback);
}

function qualityLabelFor(bucket, value) {
  const opts = qualityOptionsFor(bucket);
  const norm = normalizeQualityValue(bucket, value);
  const hit = opts.find((o) => o.value === norm) || opts[0];
  return hit ? hit.label : '无损 FLAC';
}

function isLosslessQuality(value) {
  const v = String(value || '').trim().toLowerCase();
  return v === 'flac' || v === 'flac24bit' || v === 'hires' || v === 'lossless' ||
    v === 'ultrahd' || v === 'spatial' || v === 'master' || v === 'jyeffect' || v === 'sky' || v === 'jymaster';
}

function inferActualQualityFromStream(bucket, reportedQuality, url, contentType, totalBytes, durationMs) {
  const b = normalizeQualityBucket(bucket);
  const rep = normalizeQualityValue(b, reportedQuality || '128k', '128k');
  const u = String(url || '').trim().toLowerCase();
  const pathPart = u.split('?')[0].split('#')[0];
  const ct = String(contentType || '').trim().toLowerCase();
  const bytes = Number(totalBytes) || 0;
  const dur = Number(durationMs) || 0;
  const kbps = (bytes > 0 && dur >= 15000) ? Math.round((bytes * 8) / dur) : 0;

  const isLosslessExt = /\.(flac|wav|alac|ape|aiff)$/.test(pathPart) || ct.includes('audio/flac') || ct.includes('audio/x-flac') || ct.includes('audio/wav');
  const isSpatialHw = b === 'hw' && rep === 'spatial' && (u.includes('vivid') || u.includes('spatial') || u.includes('atmos') || /\.(mp4|m4a|ec3|eac3)$/.test(pathPart));
  const isLossyExt = !isSpatialHw && (/\.(mp3|m4a|aac|ogg|opus|wma)$/.test(pathPart) || ct.includes('audio/mpeg') || ct.includes('audio/mp3') || ct.includes('audio/aac') || ct.includes('audio/mp4') || ct.includes('audio/ogg'));

  if (isLossyExt || (!isLosslessExt && !isSpatialHw && kbps >= 20 && kbps < 450)) {
    if (kbps >= 230) return '320k';
    if (kbps > 0 && kbps < 230) return '128k';
    if (/320k|m800|[-_]320[-_]|hq\b|exhigh/.test(u) || rep === '320k') return '320k';
    return '128k';
  }
  if (isLosslessExt) {
    if (!isLosslessQuality(rep)) {
      return 'flac';
    }
    if ((rep === 'ultrahd' || rep === 'master' || rep === 'jymaster' || rep === 'flac24bit') && kbps > 0 && kbps < 1050) {
      return 'flac';
    }
    return rep;
  }
  return rep;
}

function readFlacInfo(b) {
  if (b.length < 42 || b[0] !== 102 || b[1] !== 76 || b[2] !== 97 || b[3] !== 67 ||
      (b[4] & 127) !== 0 || b[5] !== 0 || b[6] !== 0 || b[7] !== 34) return null;
  const sampleRate = b[18] * 4096 + b[19] * 16 + (b[20] >> 4);
  const bits = ((b[20] & 1) << 4) + (b[21] >> 4) + 1;
  if (sampleRate === 0 || bits < 4) return null;
  let samples = b[21] & 15;
  for (let i = 22; i <= 25; i++) samples = samples * 256 + b[i];
  return { sampleRate, bits, durationMs: Math.round(samples * 1000 / sampleRate) };
}

module.exports = {
  readFlacInfo,
  QUALITY_BUCKETS,
  QUALITY_BUCKET_LABELS,
  QUALITY_CATALOG,
  normalizeQualityBucket,
  qualityOptionsFor,
  normalizeQualityValue,
  clampQualityForTier,
  normalizeQualityPrefs,
  qualityForBucket,
  qualityLabelFor,
  isLosslessQuality,
  inferActualQualityFromStream,
};
