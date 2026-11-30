'use strict';

// Cross-platform Multi-Device Spatial Soundfield math, DSP & binary wire protocol.
// Shared contract mirrored identically in Android (SoundfieldMath.kt) and HarmonyOS (SoundfieldMath.ets).

const SOUNDFIELD_PORT = 41236;
const PROTOCOL_ID = 'lxmine-soundfield/1';
const MAGIC_CTRL = Buffer.from('LXSF', 'ascii');
const MAGIC_PCM = Buffer.from('LXPA', 'ascii');
const PCM_HEADER_BYTES = 24;
const DEFAULT_SAMPLE_RATE = 48000;
const PCM_PACKET_FRAMES = 320; // 6.67ms @ 48kHz stereo = 1280B + 24B header = 1304B (< 1400B MTU, zero fragmentation)
const PCM_FLAG_PROBE = 1; // Silent internal 48kHz stereo quality probe packet (never played to speakers)
const TARGET_LEAD_MS = 180; // Shared master/slave scheduling lead time for jitter-free LAN sync

const ROLES = ['auto', 'full', 'left', 'right', 'center', 'sub', 'surround'];

const ROLE_LABELS = {
  auto: '自动空间',
  full: '全频立体声',
  left: '左声道 L',
  right: '右声道 R',
  center: '中置人声 C',
  sub: '低音增强 Sub',
  surround: '环绕氛围 S',
};

const ROLE_SHORT = {
  auto: '自动',
  full: '全频',
  left: 'L',
  right: 'R',
  center: 'C',
  sub: 'Sub',
  surround: '环绕',
};

const PRESETS = [
  { id: 'auto', label: '自动空间', desc: '按画布方位与距离自动分配声道与延迟' },
  { id: 'stereo20', label: '立体声 2.0', desc: '双设备精准分担左右声道' },
  { id: 'desktop21', label: '桌面 2.1', desc: '主设备立体声 + 辅助设备补强低频/中置' },
  { id: 'surround', label: '影院环绕', desc: '前左右 + 后场环绕沉浸铺满房间' },
  { id: 'party', label: '派对全向', desc: '全部设备全频同响，拉满大声压' },
];

function clamp(v, lo, hi) {
  return Math.max(lo, Math.min(hi, v));
}

function hashSessionId(sid) {
  const s = String(sid || '');
  let h = 2166136261 >>> 0;
  for (let i = 0; i < s.length; i++) {
    h ^= s.charCodeAt(i);
    h = Math.imul(h, 16777619) >>> 0;
  }
  return h >>> 0;
}

/**
 * Derive spatial channel routing & Haas acoustic distance delay from normalized 2D coordinates.
 * Listener sits at (0, 0); x in [-1, 1] (left..right), y in [-1, 1] (front..rear).
 */
function resolveSpatialWeights(role, x, y, maxRadius = 1.0) {
  const nx = clamp(Number(x) || 0, -1, 1);
  const ny = clamp(Number(y) || 0, -1, 1);
  const r = Math.hypot(nx, ny);
  const effectiveRole = ROLES.includes(role) ? role : 'auto';

  // Closer speakers wait slightly longer so wavefronts reach the listener simultaneously.
  // Normalized radius 0..1 maps to 0.3m..3.0m (span 2.7m -> max ~7.9ms @ 343 m/s).
  const safeMax = Math.max(0.2, Math.min(1.42, Number(maxRadius) || 1.0));
  const distDiffMeters = Math.max(0, (safeMax - r) * 2.7);
  const autoHaasDelayMs = effectiveRole === 'full' ? 0 : Math.round(clamp((distDiffMeters / 0.343) * 10, 0, 120)) / 10;

  let ll = 1, lr = 0, rl = 0, rr = 1;
  let subLowPass = false;
  let badge = ROLE_SHORT[effectiveRole] || '自动';

  if (effectiveRole === 'full') {
    ll = 1; lr = 0; rl = 0; rr = 1;
  } else if (effectiveRole === 'left') {
    ll = 1; lr = 0; rl = 1; rr = 0;
  } else if (effectiveRole === 'right') {
    ll = 0; lr = 1; rl = 0; rr = 1;
  } else if (effectiveRole === 'center') {
    ll = 0.65; lr = 0.65; rl = 0.65; rr = 0.65;
  } else if (effectiveRole === 'sub') {
    ll = 0.72; lr = 0.72; rl = 0.72; rr = 0.72;
    subLowPass = true;
  } else if (effectiveRole === 'surround') {
    ll = 0.62; lr = -0.38; rl = -0.38; rr = 0.62;
  } else {
    // 'auto' spatial pan by 2D position
    const pan = clamp(nx * 1.18, -1, 1);
    const angle = ((pan + 1) * Math.PI) / 4; // 0..pi/2
    const wL = Math.cos(angle);
    const wR = Math.sin(angle);
    if (ny > 0.28) {
      // Rear surround zone: blend directional pan with tasteful side decorrelation
      ll = wL * 0.85 + 0.18;
      lr = wR * 0.55 - 0.18;
      rl = wL * 0.55 - 0.18;
      rr = wR * 0.85 + 0.18;
      badge = nx < -0.18 ? 'SL' : (nx > 0.18 ? 'SR' : 'S');
    } else if (Math.abs(nx) < 0.16 && ny < -0.12) {
      // Front center zone
      ll = 0.78; lr = 0.36; rl = 0.36; rr = 0.78;
      badge = 'C';
    } else if (nx <= -0.35) {
      // Left-biased stereo / mono focus
      ll = Math.min(1, wL * 1.15);
      lr = wR * 0.35;
      rl = Math.min(1, wL * 1.05);
      rr = wR * 0.45;
      badge = 'L';
    } else if (nx >= 0.35) {
      ll = wL * 0.45;
      lr = Math.min(1, wR * 1.05);
      rl = wL * 0.35;
      rr = Math.min(1, wR * 1.15);
      badge = 'R';
    } else {
      ll = wL * 1.12;
      lr = wR * 0.28;
      rl = wL * 0.28;
      rr = wR * 1.12;
      badge = '全频';
    }
  }

  return {
    role: effectiveRole,
    badge,
    ll, lr, rl, rr,
    subLowPass,
    autoHaasDelayMs,
  };
}

/**
 * Apply preset positions & roles to an ordered list of nodes (index 0 is typically Master).
 */
function layoutForPreset(presetId, count) {
  const n = Math.max(1, Number(count) || 1);
  if (presetId === 'party') {
    const out = [];
    for (let i = 0; i < n; i++) {
      const a = (i / n) * Math.PI * 2 - Math.PI / 2;
      out.push({ x: clamp(Math.cos(a) * 0.55, -0.85, 0.85), y: clamp(Math.sin(a) * 0.55, -0.85, 0.85), role: 'full' });
    }
    return out;
  }
  if (presetId === 'stereo20') {
    if (n === 1) return [{ x: 0, y: -0.55, role: 'full' }];
    const out = [
      { x: -0.62, y: -0.48, role: 'left' },
      { x: 0.62, y: -0.48, role: 'right' },
    ];
    for (let i = 2; i < n; i++) {
      const side = i % 2 === 0 ? -0.55 : 0.55;
      out.push({ x: side, y: 0.48, role: 'surround' });
    }
    return out;
  }
  if (presetId === 'desktop21') {
    if (n === 1) return [{ x: 0, y: -0.55, role: 'full' }];
    if (n === 2) {
      return [
        { x: 0, y: -0.52, role: 'full' },
        { x: 0, y: 0.42, role: 'sub' },
      ];
    }
    const out = [
      { x: -0.58, y: -0.50, role: 'left' },
      { x: 0.58, y: -0.50, role: 'right' },
      { x: 0, y: 0.45, role: 'sub' },
    ];
    for (let i = 3; i < n; i++) {
      out.push({ x: 0, y: -0.65, role: 'center' });
    }
    return out;
  }
  if (presetId === 'surround') {
    const slots = [
      { x: -0.64, y: -0.54, role: 'left' },
      { x: 0.64, y: -0.54, role: 'right' },
      { x: -0.66, y: 0.54, role: 'surround' },
      { x: 0.66, y: 0.54, role: 'surround' },
      { x: 0, y: -0.68, role: 'center' },
      { x: 0, y: 0.66, role: 'sub' },
    ];
    const out = [];
    for (let i = 0; i < n; i++) out.push(slots[i % slots.length]);
    return out;
  }
  // 'auto'
  const autoSlots = [
    { x: -0.56, y: -0.48, role: 'auto' },
    { x: 0.56, y: -0.48, role: 'auto' },
    { x: -0.58, y: 0.46, role: 'auto' },
    { x: 0.58, y: 0.46, role: 'auto' },
    { x: 0, y: -0.64, role: 'auto' },
    { x: 0, y: 0.62, role: 'auto' },
  ];
  const out = [];
  for (let i = 0; i < n; i++) out.push(autoSlots[i % autoSlots.length]);
  return out;
}

/**
 * Lightweight 2nd-order Butterworth low-pass state for Sub-Bass (130Hz) extraction.
 */
function createSubFilterState(sampleRate = DEFAULT_SAMPLE_RATE, cutoffHz = 130) {
  const fs = Math.max(8000, Number(sampleRate) || DEFAULT_SAMPLE_RATE);
  const w0 = (2 * Math.PI * cutoffHz) / fs;
  const cw = Math.cos(w0);
  const sw = Math.sin(w0);
  const alpha = sw / (2 * 0.70710678);
  const a0 = 1 + alpha;
  return {
    sampleRate: fs,
    b0: ((1 - cw) / 2) / a0,
    b1: (1 - cw) / a0,
    b2: ((1 - cw) / 2) / a0,
    a1: (-2 * cw) / a0,
    a2: (1 - alpha) / a0,
    z1: 0,
    z2: 0,
  };
}

function softClipSample(x) {
  if (x > 0.85) return 0.85 + 0.14 * Math.tanh((x - 0.85) / 0.14);
  if (x < -0.85) return -0.85 + 0.14 * Math.tanh((x + 0.85) / 0.14);
  return x;
}

/**
 * Process interleaved Int16LE stereo PCM buffer through spatial weights + gain + optional Sub LP.
 * Returns { buffer: Buffer, rms: number }.
 */
function processNodePcmInt16(srcInt16, frameCount, weights, gain, subState) {
  const out = Buffer.allocUnsafe(frameCount * 4);
  const g = clamp(Number(gain) || 1, 0, 1.5);
  const { ll, lr, rl, rr, subLowPass } = weights;
  let sumSq = 0;
  for (let i = 0; i < frameCount; i++) {
    const lIn = srcInt16[i * 2] / 32768;
    const rIn = srcInt16[i * 2 + 1] / 32768;
    let oL;
    let oR;
    if (subLowPass && subState) {
      const mono = (lIn + rIn) * 0.7071;
      const y = subState.b0 * mono + subState.z1;
      subState.z1 = subState.b1 * mono - subState.a1 * y + subState.z2;
      subState.z2 = subState.b2 * mono - subState.a2 * y;
      const boosted = softClipSample(y * 1.45 * g);
      oL = boosted;
      oR = boosted;
    } else {
      oL = softClipSample((lIn * ll + rIn * lr) * g);
      oR = softClipSample((lIn * rl + rIn * rr) * g);
    }
    sumSq += (oL * oL + oR * oR) * 0.5;
    out.writeInt16LE(clamp(Math.round(oL * 32767), -32768, 32767), i * 4);
    out.writeInt16LE(clamp(Math.round(oR * 32767), -32768, 32767), i * 4 + 2);
  }
  const rms = frameCount > 0 ? Math.sqrt(sumSq / frameCount) : 0;
  return { buffer: out, rms };
}

function encodeCtrlPacket(obj) {
  const json = Buffer.from(JSON.stringify(obj), 'utf8');
  return Buffer.concat([MAGIC_CTRL, json]);
}

function decodeCtrlPacket(buf) {
  if (!buf || buf.length < 6) return null;
  if (buf[0] !== 0x4C || buf[1] !== 0x58 || buf[2] !== 0x53 || buf[3] !== 0x46) return null;
  try {
    return JSON.parse(buf.subarray(4).toString('utf8'));
  } catch {
    return null;
  }
}

function encodePcmPacket(sessionHash, seq, playAtMasterMs, sampleRate, channels, flags, pcmBuffer) {
  const pkt = Buffer.allocUnsafe(PCM_HEADER_BYTES + pcmBuffer.length);
  MAGIC_PCM.copy(pkt, 0);
  pkt.writeUInt32LE(sessionHash >>> 0, 4);
  pkt.writeUInt32LE(seq >>> 0, 8);
  pkt.writeDoubleLE(Number(playAtMasterMs) || 0, 12);
  pkt.writeUInt16LE(clamp(Number(sampleRate) || DEFAULT_SAMPLE_RATE, 8000, 65535), 20);
  pkt.writeUInt8(channels === 1 ? 1 : 2, 22);
  pkt.writeUInt8(flags & 0xFF, 23);
  pcmBuffer.copy(pkt, PCM_HEADER_BYTES);
  return pkt;
}

function decodePcmPacket(buf) {
  if (!buf || buf.length <= PCM_HEADER_BYTES) return null;
  if (buf[0] !== 0x4C || buf[1] !== 0x58 || buf[2] !== 0x50 || buf[3] !== 0x41) return null;
  return {
    sessionHash: buf.readUInt32LE(4),
    seq: buf.readUInt32LE(8),
    playAtMasterMs: buf.readDoubleLE(12),
    sampleRate: buf.readUInt16LE(20),
    channels: buf.readUInt8(22) === 1 ? 1 : 2,
    flags: buf.readUInt8(23),
    pcm: buf.subarray(PCM_HEADER_BYTES),
  };
}

/**
 * Generate a Hann-windowed linear chirp (1200Hz -> 3600Hz, 90ms) for acoustic calibration,
 * or a pleasant dual-harmonic chime (220ms) for speaker location identification.
 */
function generateChirpFloat32(sampleRate = DEFAULT_SAMPLE_RATE, kind = 'calibrate') {
  const fs = Math.max(8000, Number(sampleRate) || DEFAULT_SAMPLE_RATE);
  if (kind === 'locate') {
    const durSec = 0.24;
    const len = Math.floor(fs * durSec);
    const out = new Float32Array(len);
    for (let i = 0; i < len; i++) {
      const t = i / fs;
      const env = Math.sin(Math.PI * Math.min(1, t / 0.015)) * Math.exp(-t * 14);
      const tone = Math.sin(2 * Math.PI * 880 * t) * 0.65 + Math.sin(2 * Math.PI * 1318.5 * t) * 0.35;
      out[i] = tone * env * 0.62;
    }
    return out;
  }
  const durSec = 0.09;
  const len = Math.floor(fs * durSec);
  const out = new Float32Array(len);
  const f0 = 1200;
  const f1 = 3600;
  const k = (f1 - f0) / durSec;
  for (let i = 0; i < len; i++) {
    const t = i / fs;
    const win = 0.5 * (1 - Math.cos((2 * Math.PI * i) / Math.max(1, len - 1)));
    const phase = 2 * Math.PI * (f0 * t + 0.5 * k * t * t);
    out[i] = Math.sin(phase) * win * 0.75;
  }
  return out;
}

/**
 * Normalized cross-correlation peak finder for acoustic calibration.
 * Downsamples by `step` (4x -> 12kHz) for ultra-fast <3ms execution on mobile/desktop.
 * Returns { offsetMs, snr, peakRms }.
 */
function detectChirpArrival(recording, sampleRate = DEFAULT_SAMPLE_RATE, step = 4) {
  const fs = Math.max(8000, Number(sampleRate) || DEFAULT_SAMPLE_RATE);
  const tplFull = generateChirpFloat32(fs, 'calibrate');
  const s = Math.max(1, step | 0);
  const tplLen = Math.floor(tplFull.length / s);
  const recLen = Math.floor((recording?.length || 0) / s);
  if (tplLen < 16 || recLen <= tplLen + 8) return { offsetMs: 0, snr: 0, peakRms: 0 };

  const tpl = new Float32Array(tplLen);
  let tplEnergy = 0;
  for (let i = 0; i < tplLen; i++) {
    const v = tplFull[i * s];
    tpl[i] = v;
    tplEnergy += v * v;
  }
  const tplNorm = Math.sqrt(tplEnergy) || 1;

  const rec = new Float32Array(recLen);
  for (let i = 0; i < recLen; i++) rec[i] = recording[i * s];

  let bestScore = 0;
  let bestIdx = 0;
  let sumScore = 0;
  let count = 0;
  let bestEnergy = 0;

  for (let i = 0; i <= recLen - tplLen; i++) {
    let dot = 0;
    let segEnergy = 0;
    for (let j = 0; j < tplLen; j++) {
      const rv = rec[i + j];
      dot += rv * tpl[j];
      segEnergy += rv * rv;
    }
    const denom = tplNorm * (Math.sqrt(segEnergy) + 1e-5);
    const score = Math.abs(dot) / denom;
    sumScore += score;
    count++;
    if (score > bestScore) {
      bestScore = score;
      bestIdx = i;
      bestEnergy = segEnergy;
    }
  }

  const avgScore = count > 0 ? sumScore / count : 0.001;
  const snr = bestScore / Math.max(0.01, avgScore);
  const offsetMs = ((bestIdx * s) / fs) * 1000;
  const peakRms = Math.sqrt(bestEnergy / tplLen);
  return { offsetMs, snr, peakRms, score: bestScore };
}

/**
 * Generate a deterministic phase-continuous quadrature 1000Hz stereo Int16LE test probe (L=sin, R=cos).
 * Sent with PCM_FLAG_PROBE (flags=1) during self-check barrier so peers silently verify 48kHz integrity,
 * stereo separation, zero byte-corruption and zero static before playback resumes.
 */
function generateProbePcmInt16(frameCount = PCM_PACKET_FRAMES, sampleRate = DEFAULT_SAMPLE_RATE, seq = 0) {
  const frames = Math.max(16, Math.round(Number(frameCount) || PCM_PACKET_FRAMES));
  const fs = Math.max(8000, Math.round(Number(sampleRate) || DEFAULT_SAMPLE_RATE));
  const baseIdx = ((Number(seq) || 0) & 0xFFFF) * frames;
  const amp = 0.45;
  const out = Buffer.allocUnsafe(frames * 4);
  for (let i = 0; i < frames; i++) {
    const phase = (2 * Math.PI * 1000 * (baseIdx + i)) / fs;
    const sL = clamp(Math.round(Math.sin(phase) * amp * 32767), -32768, 32767);
    const sR = clamp(Math.round(Math.cos(phase) * amp * 32767), -32768, 32767);
    out.writeInt16LE(sL, i * 4);
    out.writeInt16LE(sR, i * 4 + 2);
  }
  return out;
}

/**
 * Verify a received silent probe packet for exact 48kHz stereo PCM fidelity & zero noise/static.
 */
function verifyProbePcmInt16(pcmBytes, sampleRate, channels, seq = 0) {
  const buf = Buffer.isBuffer(pcmBytes)
    ? pcmBytes
    : (pcmBytes && pcmBytes.buffer ? Buffer.from(pcmBytes.buffer, pcmBytes.byteOffset || 0, pcmBytes.byteLength || 0) : null);
  if (!buf || sampleRate !== DEFAULT_SAMPLE_RATE || channels !== 2 || buf.length !== PCM_PACKET_FRAMES * 4) {
    return { ok: false, correlation: 0, snrDb: -99, rms: 0 };
  }
  const frames = PCM_PACKET_FRAMES;
  const baseIdx = ((Number(seq) || 0) & 0xFFFF) * frames;
  const amp = 0.45;
  let dot = 0;
  let sigEnergy = 0;
  let expEnergy = 0;
  let errEnergy = 0;
  let maxAbs = 0;
  for (let i = 0; i < frames; i++) {
    const l = buf.readInt16LE(i * 4) / 32768;
    const r = buf.readInt16LE(i * 4 + 2) / 32768;
    const phase = (2 * Math.PI * 1000 * (baseIdx + i)) / DEFAULT_SAMPLE_RATE;
    const eL = Math.sin(phase) * amp;
    const eR = Math.cos(phase) * amp;
    dot += l * eL + r * eR;
    sigEnergy += l * l + r * r;
    expEnergy += eL * eL + eR * eR;
    const dL = l - eL;
    const dR = r - eR;
    errEnergy += dL * dL + dR * dR;
    const aL = Math.abs(l);
    const aR = Math.abs(r);
    if (aL > maxAbs) maxAbs = aL;
    if (aR > maxAbs) maxAbs = aR;
  }
  const correlation = dot / (Math.sqrt(sigEnergy * expEnergy) + 1e-9);
  const snrDb = 10 * Math.log10((expEnergy + 1e-9) / (errEnergy + 1e-9));
  const rms = Math.sqrt(sigEnergy / (frames * 2));
  const ok = correlation >= 0.96 && snrDb >= 24 && rms >= 0.25 && rms <= 0.45 && maxAbs <= 0.92;
  return { ok, correlation, snrDb, rms };
}

module.exports = {
  SOUNDFIELD_PORT,
  PROTOCOL_ID,
  PCM_HEADER_BYTES,
  DEFAULT_SAMPLE_RATE,
  PCM_PACKET_FRAMES,
  PCM_FLAG_PROBE,
  TARGET_LEAD_MS,
  ROLES,
  ROLE_LABELS,
  ROLE_SHORT,
  PRESETS,
  clamp,
  hashSessionId,
  resolveSpatialWeights,
  layoutForPreset,
  createSubFilterState,
  softClipSample,
  processNodePcmInt16,
  encodeCtrlPacket,
  decodeCtrlPacket,
  encodePcmPacket,
  decodePcmPacket,
  generateChirpFloat32,
  detectChirpArrival,
  generateProbePcmInt16,
  verifyProbePcmInt16,
};
