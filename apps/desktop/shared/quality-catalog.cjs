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
    { value: '128k', label: '标准 128k', shortLabel: '标准' },
    { value: '320k', label: '高清 HQ', shortLabel: '高清' },
    { value: 'flac', label: '无损 SQ', shortLabel: '无损' },
    { value: 'flac24bit', label: 'Hi-Res 无损', shortLabel: 'Hi-Res' },
    { value: 'spatial', label: '空间音频', shortLabel: '空间音频' },
  ],
  tx: [
    { value: '128k', label: '标准品质', shortLabel: '标准' },
    { value: '320k', label: 'HQ 高品质', shortLabel: 'HQ' },
    { value: 'flac', label: 'SQ 无损', shortLabel: 'SQ无损' },
    { value: 'flac24bit', label: 'Hi-Res', shortLabel: 'Hi-Res' },
    { value: 'master', label: '臻品母带', shortLabel: '母带' },
  ],
  wy: [
    { value: '128k', label: '标准', shortLabel: '标准' },
    { value: '320k', label: '极高 (HQ)', shortLabel: '极高' },
    { value: 'flac', label: '无损 (SQ)', shortLabel: '无损' },
    { value: 'flac24bit', label: 'Hi-Res', shortLabel: 'Hi-Res' },
    { value: 'jyeffect', label: '高清臻音', shortLabel: '臻音' },
    { value: 'sky', label: '沉浸环绕声', shortLabel: '环绕声' },
    { value: 'jymaster', label: '超清母带', shortLabel: '母带' },
  ],
  kg: [
    { value: '128k', label: '标准音质', shortLabel: '标准' },
    { value: '320k', label: '高品 320k', shortLabel: '高品' },
    { value: 'flac', label: '无损 FLAC', shortLabel: '无损' },
    { value: 'flac24bit', label: 'Hi-Res / 蝰蛇母带', shortLabel: '母带' },
  ],
  kw: [
    { value: '128k', label: '标准音质', shortLabel: '标准' },
    { value: '320k', label: '超品 320k', shortLabel: '超品' },
    { value: 'flac', label: '无损 FLAC', shortLabel: '无损' },
    { value: 'flac24bit', label: '至臻母带', shortLabel: '母带' },
  ],
  lx: [
    { value: '128k', label: '标准 128k', shortLabel: '标准' },
    { value: '320k', label: '高品质 320k', shortLabel: '高品质' },
    { value: 'flac', label: '无损 FLAC', shortLabel: '无损' },
    { value: 'flac24bit', label: 'Hi-Res 无损', shortLabel: 'Hi-Res' },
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

function qualityOptionsFor(bucket) {
  const b = normalizeQualityBucket(bucket);
  return QUALITY_CATALOG[b] || QUALITY_CATALOG.lx;
}

function normalizeQualityValue(bucket, raw, fallback = 'flac') {
  const opts = qualityOptionsFor(bucket);
  const v = String(raw || '').trim().toLowerCase();
  const alias = v === 'lossless' ? 'flac'
    : (v === 'hires' ? 'flac24bit'
      : (v === 'exhigh' || v === 'hq' ? '320k'
        : (v === 'standard' ? '128k' : v)));
  if (opts.some((o) => o.value === alias)) return alias;
  const fb = String(fallback || 'flac').trim().toLowerCase();
  if (opts.some((o) => o.value === fb)) return fb;
  return opts[Math.min(2, opts.length - 1)].value;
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
    v === 'spatial' || v === 'master' || v === 'jyeffect' || v === 'sky' || v === 'jymaster';
}

module.exports = {
  QUALITY_BUCKETS,
  QUALITY_BUCKET_LABELS,
  QUALITY_CATALOG,
  normalizeQualityBucket,
  qualityOptionsFor,
  normalizeQualityValue,
  normalizeQualityPrefs,
  qualityForBucket,
  qualityLabelFor,
  isLosslessQuality,
};
