import { buffer } from '@kit.ArkTS';

// 跨端自组声场空间数学、低音分频、声学校准啁啾与二进制协议编解码（与 Windows/Android 严格一致）。

export const SOUNDFIELD_PORT: number = 41236;
export const SOUNDFIELD_PROTOCOL: string = 'lxmine-soundfield/1';
export const PCM_HEADER_BYTES: number = 24;
export const DEFAULT_SAMPLE_RATE: number = 48000;
export const PCM_PACKET_FRAMES: number = 320;
export const PCM_FLAG_PROBE: number = 1;
export const TARGET_LEAD_MS: number = 180;

export const SOUNDFIELD_ROLES: string[] = ['auto', 'full', 'left', 'right', 'center', 'sub', 'surround'];

export interface SoundfieldPresetSpec {
  id: string;
  label: string;
  desc: string;
}

export const SOUNDFIELD_PRESETS: SoundfieldPresetSpec[] = [
  { id: 'auto', label: '自动空间', desc: '按画布方位与距离自动分配声道与延迟' },
  { id: 'stereo20', label: '立体声 2.0', desc: '双设备精准分担左右声道' },
  { id: 'desktop21', label: '桌面 2.1', desc: '主设备立体声 + 辅助设备补强低频/中置' },
  { id: 'surround', label: '影院环绕', desc: '前左右 + 后场环绕沉浸铺满房间' },
  { id: 'party', label: '派对全向', desc: '全部设备全频同响，拉满大声压' },
];

export interface SpatialWeights {
  role: string;
  badge: string;
  ll: number;
  lr: number;
  rl: number;
  rr: number;
  subLowPass: boolean;
  autoHaasDelayMs: number;
}

export interface LayoutSlot {
  x: number;
  y: number;
  role: string;
}

export interface DecodedPcmPacket {
  sessionHash: number;
  seq: number;
  playAtMasterMs: number;
  sampleRate: number;
  channels: number;
  flags: number;
  pcm: Uint8Array;
}

export interface ChirpDetection {
  offsetMs: number;
  snr: number;
  peakRms: number;
  score: number;
}

export interface ProbeCheckResult {
  ok: boolean;
  correlation: number;
  snrDb: number;
  rms: number;
}

export function roleLabel(role: string): string {
  if (role === 'full') return '全频立体声';
  if (role === 'left') return '左声道 L';
  if (role === 'right') return '右声道 R';
  if (role === 'center') return '中置人声 C';
  if (role === 'sub') return '低音增强 Sub';
  if (role === 'surround') return '环绕氛围 S';
  return '自动空间';
}

export function roleShort(role: string): string {
  if (role === 'full') return '全频';
  if (role === 'left') return 'L';
  if (role === 'right') return 'R';
  if (role === 'center') return 'C';
  if (role === 'sub') return 'Sub';
  if (role === 'surround') return '环绕';
  return '自动';
}

export function clampNum(v: number, lo: number, hi: number): number {
  return Math.max(lo, Math.min(hi, v));
}

export function hashSessionId(sid: string): number {
  let h = 2166136261 >>> 0;
  for (let i = 0; i < sid.length; i++) {
    h ^= sid.charCodeAt(i);
    h = Math.imul(h, 16777619) >>> 0;
  }
  return h >>> 0;
}

export function resolveSpatialWeights(role: string, x: number, y: number, maxRadius: number = 1.0): SpatialWeights {
  const nx = clampNum(x, -1, 1);
  const ny = clampNum(y, -1, 1);
  const r = Math.hypot(nx, ny);
  const effRole = SOUNDFIELD_ROLES.includes(role) ? role : 'auto';
  const safeMax = clampNum(maxRadius || 1.0, 0.2, 1.42);
  const distDiffMeters = Math.max(0, (safeMax - r) * 2.7);
  const autoHaas = effRole === 'full' ? 0 : Math.round(clampNum((distDiffMeters / 0.343) * 10, 0, 120)) / 10;

  let ll = 1; let lr = 0; let rl = 0; let rr = 1;
  let subLp = false;
  let badge = roleShort(effRole);

  if (effRole === 'full') {
    ll = 1; lr = 0; rl = 0; rr = 1;
  } else if (effRole === 'left') {
    ll = 1; lr = 0; rl = 1; rr = 0;
  } else if (effRole === 'right') {
    ll = 0; lr = 1; rl = 0; rr = 1;
  } else if (effRole === 'center') {
    ll = 0.65; lr = 0.65; rl = 0.65; rr = 0.65;
  } else if (effRole === 'sub') {
    ll = 0.72; lr = 0.72; rl = 0.72; rr = 0.72;
    subLp = true;
  } else if (effRole === 'surround') {
    ll = 0.62; lr = -0.38; rl = -0.38; rr = 0.62;
  } else {
    const pan = clampNum(nx * 1.18, -1, 1);
    const angle = ((pan + 1) * Math.PI) / 4;
    const wL = Math.cos(angle);
    const wR = Math.sin(angle);
    if (ny > 0.28) {
      ll = wL * 0.85 + 0.18; lr = wR * 0.55 - 0.18;
      rl = wL * 0.55 - 0.18; rr = wR * 0.85 + 0.18;
      badge = nx < -0.18 ? 'SL' : (nx > 0.18 ? 'SR' : 'S');
    } else if (Math.abs(nx) < 0.16 && ny < -0.12) {
      ll = 0.78; lr = 0.36; rl = 0.36; rr = 0.78;
      badge = 'C';
    } else if (nx <= -0.35) {
      ll = Math.min(1, wL * 1.15); lr = wR * 0.35;
      rl = Math.min(1, wL * 1.05); rr = wR * 0.45;
      badge = 'L';
    } else if (nx >= 0.35) {
      ll = wL * 0.45; lr = Math.min(1, wR * 1.05);
      rl = wL * 0.35; rr = Math.min(1, wR * 1.15);
      badge = 'R';
    } else {
      ll = wL * 1.12; lr = wR * 0.28;
      rl = wL * 0.28; rr = wR * 1.12;
      badge = '全频';
    }
  }
  return { role: effRole, badge, ll, lr, rl, rr, subLowPass: subLp, autoHaasDelayMs: autoHaas };
}

export function layoutForPreset(presetId: string, count: number): LayoutSlot[] {
  const n = Math.max(1, count);
  const out: LayoutSlot[] = [];
  if (presetId === 'party') {
    for (let i = 0; i < n; i++) {
      const a = (i / n) * Math.PI * 2 - Math.PI / 2;
      out.push({ x: clampNum(Math.cos(a) * 0.55, -0.85, 0.85), y: clampNum(Math.sin(a) * 0.55, -0.85, 0.85), role: 'full' });
    }
    return out;
  }
  if (presetId === 'stereo20') {
    if (n === 1) return [{ x: 0, y: -0.55, role: 'full' }];
    out.push({ x: -0.62, y: -0.48, role: 'left' });
    out.push({ x: 0.62, y: -0.48, role: 'right' });
    for (let i = 2; i < n; i++) out.push({ x: i % 2 === 0 ? -0.55 : 0.55, y: 0.48, role: 'surround' });
    return out;
  }
  if (presetId === 'desktop21') {
    if (n === 1) return [{ x: 0, y: -0.55, role: 'full' }];
    if (n === 2) return [{ x: 0, y: -0.52, role: 'full' }, { x: 0, y: 0.42, role: 'sub' }];
    out.push({ x: -0.58, y: -0.50, role: 'left' });
    out.push({ x: 0.58, y: -0.50, role: 'right' });
    out.push({ x: 0, y: 0.45, role: 'sub' });
    for (let i = 3; i < n; i++) out.push({ x: 0, y: -0.65, role: 'center' });
    return out;
  }
  if (presetId === 'surround') {
    const slots: LayoutSlot[] = [
      { x: -0.64, y: -0.54, role: 'left' },
      { x: 0.64, y: -0.54, role: 'right' },
      { x: -0.66, y: 0.54, role: 'surround' },
      { x: 0.66, y: 0.54, role: 'surround' },
      { x: 0, y: -0.68, role: 'center' },
      { x: 0, y: 0.66, role: 'sub' },
    ];
    for (let i = 0; i < n; i++) out.push(slots[i % slots.length]);
    return out;
  }
  const autoSlots: LayoutSlot[] = [
    { x: -0.56, y: -0.48, role: 'auto' },
    { x: 0.56, y: -0.48, role: 'auto' },
    { x: -0.58, y: 0.46, role: 'auto' },
    { x: 0.58, y: 0.46, role: 'auto' },
    { x: 0, y: -0.64, role: 'auto' },
    { x: 0, y: 0.62, role: 'auto' },
  ];
  for (let i = 0; i < n; i++) out.push(autoSlots[i % autoSlots.length]);
  return out;
}

export function encodeCtrlPacket(jsonStr: string): ArrayBuffer {
  const payload = buffer.from(jsonStr, 'utf-8');
  const out = new Uint8Array(4 + payload.length);
  out[0] = 0x4C; out[1] = 0x58; out[2] = 0x53; out[3] = 0x46; // LXSF
  for (let i = 0; i < payload.length; i++) out[4 + i] = payload[i];
  return out.buffer;
}

export function decodeCtrlPacket(raw: ArrayBuffer): string | null {
  const bytes = new Uint8Array(raw);
  if (bytes.length < 6) return null;
  if (bytes[0] !== 0x4C || bytes[1] !== 0x58 || bytes[2] !== 0x53 || bytes[3] !== 0x46) return null;
  try {
    return buffer.from(bytes.slice(4)).toString('utf-8');
  } catch (_) {
    return null;
  }
}

export function decodePcmPacket(raw: ArrayBuffer): DecodedPcmPacket | null {
  if (raw.byteLength <= PCM_HEADER_BYTES) return null;
  const view = new DataView(raw);
  if (view.getUint8(0) !== 0x4C || view.getUint8(1) !== 0x58 || view.getUint8(2) !== 0x50 || view.getUint8(3) !== 0x41) {
    return null;
  }
  const sessionHash = view.getUint32(4, true);
  const seq = view.getUint32(8, true);
  const playAtMasterMs = view.getFloat64(12, true);
  const sampleRate = view.getUint16(20, true);
  const channels = view.getUint8(22) === 1 ? 1 : 2;
  const flags = view.getUint8(23);
  const pcm = new Uint8Array(raw, PCM_HEADER_BYTES);
  return { sessionHash, seq, playAtMasterMs, sampleRate, channels, flags, pcm };
}

export function generateChirpFloat(sampleRate: number = DEFAULT_SAMPLE_RATE, kind: string = 'calibrate'): Float32Array {
  const fs = Math.max(8000, sampleRate);
  if (kind === 'locate') {
    const dur = 0.24;
    const len = Math.floor(fs * dur);
    const out = new Float32Array(len);
    for (let i = 0; i < len; i++) {
      const t = i / fs;
      const env = Math.sin(Math.PI * Math.min(1, t / 0.015)) * Math.exp(-t * 14);
      const tone = Math.sin(2 * Math.PI * 880 * t) * 0.65 + Math.sin(2 * Math.PI * 1318.5 * t) * 0.35;
      out[i] = tone * env * 0.62;
    }
    return out;
  }
  const dur = 0.09;
  const len = Math.floor(fs * dur);
  const out = new Float32Array(len);
  const f0 = 1200;
  const f1 = 3600;
  const k = (f1 - f0) / dur;
  for (let i = 0; i < len; i++) {
    const t = i / fs;
    const win = 0.5 * (1 - Math.cos((2 * Math.PI * i) / Math.max(1, len - 1)));
    const phase = 2 * Math.PI * (f0 * t + 0.5 * k * t * t);
    out[i] = Math.sin(phase) * win * 0.75;
  }
  return out;
}

export function detectChirpArrival(recording: Float32Array, sampleRate: number = DEFAULT_SAMPLE_RATE, step: number = 4): ChirpDetection {
  const fs = Math.max(8000, sampleRate);
  const tplFull = generateChirpFloat(fs, 'calibrate');
  const s = Math.max(1, Math.floor(step));
  const tplLen = Math.floor(tplFull.length / s);
  const recLen = Math.floor(recording.length / s);
  if (tplLen < 16 || recLen <= tplLen + 8) {
    return { offsetMs: 0, snr: 0, peakRms: 0, score: 0 };
  }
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
    const score = Math.abs(dot) / (tplNorm * (Math.sqrt(segEnergy) + 1e-5));
    sumScore += score;
    count++;
    if (score > bestScore) {
      bestScore = score;
      bestIdx = i;
      bestEnergy = segEnergy;
    }
  }
  const avg = count > 0 ? sumScore / count : 0.001;
  const snr = bestScore / Math.max(0.01, avg);
  const offsetMs = ((bestIdx * s) / fs) * 1000;
  const peakRms = Math.sqrt(bestEnergy / tplLen);
  return { offsetMs, snr, peakRms, score: bestScore };
}

export function verifyProbePcmInt16(
  pcmBytes: Uint8Array,
  sampleRate: number,
  channels: number,
  seq: number = 0,
): ProbeCheckResult {
  if (sampleRate !== DEFAULT_SAMPLE_RATE || channels !== 2 || pcmBytes.byteLength !== PCM_PACKET_FRAMES * 4) {
    return { ok: false, correlation: 0, snrDb: -99, rms: 0 };
  }
  const frames = PCM_PACKET_FRAMES;
  const baseIdx = (seq & 0xFFFF) * frames;
  const amp = 0.45;
  const dv = new DataView(pcmBytes.buffer, pcmBytes.byteOffset, pcmBytes.byteLength);
  let dot = 0;
  let sigEnergy = 0;
  let expEnergy = 0;
  let errEnergy = 0;
  let maxAbs = 0;
  for (let i = 0; i < frames; i++) {
    const l = dv.getInt16(i * 4, true) / 32768;
    const r = dv.getInt16(i * 4 + 2, true) / 32768;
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
