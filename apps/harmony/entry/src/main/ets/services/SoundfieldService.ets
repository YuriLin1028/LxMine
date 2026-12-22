import { socket, http } from '@kit.NetworkKit';
import { audio } from '@kit.AudioKit';
import { media } from '@kit.MediaKit';
import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { LanDevice } from './LanDiscovery';
import { Song } from '../model/Song';
import {
  SOUNDFIELD_PORT,
  SOUNDFIELD_PROTOCOL,
  DEFAULT_SAMPLE_RATE,
  PCM_FLAG_PROBE,
  TARGET_LEAD_MS,
  SOUNDFIELD_ROLES,
  SOUNDFIELD_PRESETS,
  SoundfieldPresetSpec,
  SpatialWeights,
  LayoutSlot,
  DecodedPcmPacket,
  ChirpDetection,
  ProbeCheckResult,
  roleLabel,
  clampNum,
  hashSessionId,
  resolveSpatialWeights,
  layoutForPreset,
  encodeCtrlPacket,
  decodeCtrlPacket,
  decodePcmPacket,
  generateChirpFloat,
  detectChirpArrival,
  verifyProbePcmInt16,
} from './SoundfieldMath';

const HARMONY_PCM_LATENCY_MS = 105;
const HARMONY_URL_LATENCY_MS = 125;
const BARRIER_MIN_HOLD_MS = 720;
const BARRIER_ROUND2_CHECK_MS = 920;
const BARRIER_MAX_CAP_MS = 2600;
const BARRIER_SPREAD_LIMIT_MS = 14;
const LAST_SESSION_TTL_MS = 30 * 60 * 1000;
const RING_FRAMES = 32768;
const RING_MASK = RING_FRAMES - 1;

export interface SoundfieldNodeState {
  id: string;
  name: string;
  platform: string;
  isSelf: boolean;
  address: string;
  x: number;
  y: number;
  role: string;
  badge: string;
  roleLabel: string;
  gain: number;
  delayMs: number;
  autoHaasDelayMs: number;
  effectiveDelayMs: number;
  rttMs: number;
  clockOffsetMs: number;
  level: number;
  status: string;
}

export interface SoundfieldSlaveInfo {
  sid: string;
  masterId: string;
  masterName: string;
  masterPlatform: string;
  role: string;
  badge: string;
  roleLabel: string;
  gain: number;
  delayMs: number;
  clockOffsetMs: number;
  rttMs: number;
  playing: boolean;
  song: Song | null;
  songName: string;
  songArtist: string;
  songCover: string;
  posMs: number;
  posAtMasterMs: number;
  lyricLine: string;
  lyricNext: string;
  lyricTrans: string;
  modeKind: string;
}

export interface SoundfieldPendingInvite {
  sid: string;
  masterId: string;
  masterName: string;
  masterPlatform: string;
  role: string;
  roleLabel: string;
  songName: string;
  songArtist: string;
}

export interface SoundfieldPresetNode {
  id: string;
  name: string;
  platform: string;
  isSelf: boolean;
  x: number;
  y: number;
  role: string;
  gain: number;
  delayMs: number;
}

export interface SoundfieldRoomPreset {
  id: string;
  name: string;
  preset: string;
  savedAt: number;
  nodes: SoundfieldPresetNode[];
}

export interface SoundfieldSnapshot {
  mode: string;
  active: boolean;
  sessionId: string;
  leaderId: string;
  preset: string;
  selfId: string;
  selfName: string;
  leadMs: number;
  avgRttMs: number;
  syncState: string;
  syncText: string;
  barrierId: number;
  nodes: SoundfieldNodeState[];
  slave: SoundfieldSlaveInfo | null;
  pendingInvite: SoundfieldPendingInvite | null;
  presets: SoundfieldRoomPreset[];
}

export interface SoundfieldNodePatch {
  x?: number;
  y?: number;
  role?: string;
  gain?: number;
  delayMs?: number;
  dragging?: boolean;
}

export interface SoundfieldLyricWordItem {
  text: string;
  timeMs: number;
  durationMs: number;
}

export interface SoundfieldLyricItem {
  timeMs: number;
  text: string;
  words?: SoundfieldLyricWordItem[];
}

export interface SoundfieldLyricsBundle {
  ok?: boolean;
  sid?: string;
  songKey: string;
  lines: SoundfieldLyricItem[];
  translation: SoundfieldLyricItem[];
  romaji: SoundfieldLyricItem[];
}

export interface SoundfieldPlaybackMeta {
  playing: boolean;
  song: Song | null;
  posMs: number;
  lyricLine: string;
  lyricNext: string;
  lyricTrans: string;
  audioUrl: string;
  fromBarrier?: boolean;
  lyricsBundle?: SoundfieldLyricsBundle | null;
}

interface ClockSample {
  rtt: number;
  offset: number;
}

interface SlaveRecord {
  id: string;
  name: string;
  platform: string;
  address: string;
  x: number;
  y: number;
  role: string;
  gain: number;
  delayMs: number;
  rttMs: number;
  clockOffsetMs: number;
  samples: ClockSample[];
  barrierSamples: ClockSample[];
  barrierLatencyOk: boolean;
  barrierSpreadMs: number;
  level: number;
  status: string;
  wasConnected: boolean;
  lastReinviteAt: number;
  lastSeen: number;
  outputLatencyMs: number;
}

interface PeerMirrorNode {
  id: string;
  name: string;
  platform: string;
  x: number;
  y: number;
  role: string;
  gain: number;
  delayMs: number;
  rttMs: number;
  level: number;
  status: string;
}

interface WireNodeObj {
  id?: string;
  name?: string;
  platform?: string;
  x?: number;
  y?: number;
  role?: string;
  badge?: string;
  roleLabel?: string;
  gain?: number;
  delayMs?: number;
  autoHaasDelayMs?: number;
  effectiveDelayMs?: number;
  rttMs?: number;
  level?: number;
  status?: string;
}

interface SlaveSessionInternal {
  sid: string;
  sessionHash: number;
  masterId: string;
  masterName: string;
  masterPlatform: string;
  masterAddr: string;
  masterHttpPort: number;
  role: string;
  x: number;
  y: number;
  gain: number;
  delayMs: number;
  preset: string;
  clockOffsetMs: number;
  rttMs: number;
  playing: boolean;
  song: Song | null;
  audioUrl: string;
  posMs: number;
  posAtMasterMs: number;
  lyricLine: string;
  lyricNext: string;
  lyricTrans: string;
  modeKind: string;
  syncState: string;
  syncText: string;
  nodes: PeerMirrorNode[];
  lastMasterAt: number;
}

interface PendingInviteInternal {
  sid: string;
  masterId: string;
  masterName: string;
  masterPlatform: string;
  masterAddr: string;
  httpPort: number;
  role: string;
  x: number;
  y: number;
  gain: number;
  delayMs: number;
  preset: string;
  sampleRate: number;
  channels: number;
  playing: boolean;
  posMs: number;
  posAtMasterMs: number;
  audioUrl: string;
  song: Song | null;
  modeKind: string;
  nodes: PeerMirrorNode[];
  createdAt: number;
}

interface LastJoinedSession {
  sid: string;
  masterId: string;
  masterName: string;
  masterPlatform: string;
  masterAddr: string;
  at: number;
}

interface SlavePendingPcmBarrier {
  id: number;
  rendererReady: boolean;
  probePassed: number;
  minSnrDb: number;
  sent: boolean;
  timer: number;
}

interface ActiveBarrier {
  id: number;
  reason: string;
  wantPlaying: boolean;
  targetPosMs: number;
  round: number;
  expectedIds: string[];
  readyIds: Set<string>;
  audioOkIds: Set<string>;
  latencies: Map<string, number>;
  startedAt: number;
  timer: number;
  round2Timer: number;
  commitTimer: number;
}

interface CtrlSongObj {
  source?: string;
  provider?: string;
  id?: string;
  mid?: string;
  songmid?: string;
  copyrightId?: string;
  name?: string;
  singer?: string;
  artist?: string;
  albumName?: string;
  albumId?: string;
  durationMs?: number;
  coverUrl?: string;
  cover?: string;
  hash?: string;
  hashes?: Record<string, string>;
  qualitys?: string[];
  strMediaMid?: string;
  songId?: string;
}

interface CtrlPatchObj {
  x?: number;
  y?: number;
  role?: string;
  gain?: number;
  delayMs?: number;
}

interface CtrlMessage {
  protocol?: string;
  t?: string;
  sid?: string;
  seq?: number;
  t1?: number;
  t2?: number;
  t3?: number;
  leaderId?: string;
  masterId?: string;
  masterName?: string;
  masterPlatform?: string;
  httpPort?: number;
  trustToken?: string;
  slaveId?: string;
  slaveName?: string;
  slavePlatform?: string;
  senderId?: string;
  deviceId?: string;
  targetId?: string;
  role?: string;
  x?: number;
  y?: number;
  gain?: number;
  delayMs?: number;
  clockOffsetMs?: number;
  rttMs?: number;
  sampleRate?: number;
  channels?: number;
  playing?: boolean;
  wantPlaying?: boolean;
  modeKind?: string;
  syncState?: string;
  syncText?: string;
  barrierId?: number;
  targetPosMs?: number;
  startAtMasterMs?: number;
  maxOutputLatencyMs?: number;
  outputLatencyMs?: number;
  seekLatencyMs?: number;
  ready?: boolean;
  warmup?: boolean;
  reconnect?: boolean;
  audioOk?: boolean;
  probePassed?: number;
  minSnrDb?: number;
  probeExpected?: number;
  song?: CtrlSongObj | null;
  posMs?: number;
  posAtMasterMs?: number;
  lyricLine?: string;
  lyricNext?: string;
  lyricTrans?: string;
  url?: string;
  audioUrl?: string;
  playAtMasterMs?: number;
  isHeartbeat?: boolean;
  kind?: string;
  leadMs?: number;
  preset?: string;
  presetId?: string;
  reason?: string;
  baseLatencyMs?: number;
  localGain?: number;
  nodes?: WireNodeObj[];
  action?: string;
  op?: string;
  patch?: CtrlPatchObj;
  dragging?: boolean;
  name?: string;
  platform?: string;
  address?: string;
}

export function emptySoundfieldSnapshot(): SoundfieldSnapshot {
  return {
    mode: 'idle',
    active: false,
    sessionId: '',
    leaderId: '',
    preset: 'auto',
    selfId: '',
    selfName: 'HarmonyOS',
    leadMs: TARGET_LEAD_MS,
    avgRttMs: 0,
    syncState: 'idle',
    syncText: '',
    barrierId: 0,
    nodes: [],
    slave: null,
    pendingInvite: null,
    presets: [],
  };
}

function canonicalSourceCode(raw: string | undefined): string {
  const s = (raw || '').trim().toLowerCase();
  if (s === 'hw' || s === 'huawei') return 'hw';
  if (s === 'wy' || s === 'netease') return 'wy';
  if (s === 'tx' || s === 'qq') return 'tx';
  if (s === 'kw' || s === 'kuwo') return 'kw';
  if (s === 'kg' || s === 'kugou') return 'kg';
  if (s === 'mg' || s === 'migu') return 'mg';
  if (s === 'qishui') return 'qishui';
  if (s === 'local') return 'local';
  return 'wy';
}

function songToWire(song: Song | null): CtrlSongObj | null {
  if (!song) return null;
  const out: CtrlSongObj = {
    source: canonicalSourceCode(song.source),
    id: song.id || '',
    name: song.name || '',
    singer: song.singer || '',
    artist: song.singer || '',
    albumName: song.albumName || '',
    albumId: song.albumId || '',
    durationMs: song.durationMs || 0,
    coverUrl: song.coverUrl || '',
    cover: song.coverUrl || '',
    hash: song.hash || '',
    strMediaMid: song.strMediaMid || '',
    songId: song.songId || '',
  };
  if (song.hashes && Object.keys(song.hashes).length > 0) {
    out.hashes = song.hashes;
  }
  if (song.qualitys && song.qualitys.length > 0) {
    out.qualitys = song.qualitys;
  }
  return out;
}

function wireToSong(obj: CtrlSongObj | null | undefined): Song | null {
  if (!obj) return null;
  const name = (obj.name || '').trim();
  const id = (obj.id || obj.songmid || obj.mid || obj.copyrightId || obj.songId || '').trim();
  if (!name && !id) return null;
  const singer = (obj.singer || obj.artist || '').trim();
  const coverUrl = (obj.coverUrl || obj.cover || '').trim();
  const hashes: Record<string, string> = {};
  if (obj.hashes && typeof obj.hashes === 'object') {
    const keys = Object.keys(obj.hashes);
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      const v = obj.hashes[k];
      if (typeof v === 'string' && v.trim()) hashes[k] = v.trim();
    }
  }
  const qualitys: string[] = [];
  if (Array.isArray(obj.qualitys)) {
    for (let i = 0; i < obj.qualitys.length; i++) {
      const q = obj.qualitys[i];
      if (typeof q === 'string' && q.trim()) qualitys.push(q.trim());
    }
  }
  return {
    source: canonicalSourceCode(obj.source || obj.provider),
    id: id || `sf-${name}`,
    name,
    singer,
    albumName: obj.albumName || '',
    albumId: obj.albumId || '',
    durationMs: Math.max(0, Math.round(obj.durationMs || 0)),
    qualitys,
    coverUrl,
    hash: obj.hash || undefined,
    hashes: Object.keys(hashes).length > 0 ? hashes : undefined,
    strMediaMid: obj.strMediaMid || undefined,
    songId: obj.songId || undefined,
  };
}

function songIdentityKey(song: Song | null): string {
  if (!song) return '';
  return `${song.source}:${song.id}:${song.name}`;
}

function parseWireNodes(raw: WireNodeObj[] | undefined): PeerMirrorNode[] {
  const out: PeerMirrorNode[] = [];
  if (!raw || !Array.isArray(raw)) return out;
  for (const item of raw) {
    if (!item || !item.id) continue;
    out.push({
      id: item.id,
      name: item.name || 'LxMine 设备',
      platform: item.platform || 'unknown',
      x: item.x ?? 0,
      y: item.y ?? 0,
      role: (item.role && SOUNDFIELD_ROLES.includes(item.role)) ? item.role : 'auto',
      gain: clampNum(item.gain ?? 1.0, 0, 1.5),
      delayMs: clampNum(item.delayMs ?? 0, -180, 180),
      rttMs: item.rttMs ?? 0,
      level: item.level ?? 0,
      status: item.status || 'connected',
    });
  }
  return out;
}

export class SoundfieldService {
  private context: common.UIAbilityContext | null = null;
  private udp: socket.UDPSocket | null = null;
  private started: boolean = false;

  private deviceIdFn: () => string = () => 'harmony-local';
  private deviceNameFn: () => string = () => 'HarmonyOS 设备';
  private devicesFn: () => LanDevice[] = () => [];
  private trustTokenFn: (peerId: string) => string = () => '';
  private verifyTrustFn: (peerId: string, token: string) => boolean = () => false;
  private onStateCb: ((snap: SoundfieldSnapshot) => void) | null = null;
  private onPauseLocalCb: (() => void) | null = null;
  private onBarrierHoldCb: ((wantPlaying: boolean, targetPosMs: number) => void) | null = null;
  private onBarrierCommitCb: ((wantPlaying: boolean, targetPosMs: number, localStartAtMs: number) => void) | null = null;
  private onRemoteCmdCb: ((action: string, op: string, posMs: number, song: Song | null) => void) | null = null;

  private mode: string = 'idle';
  private sessionId: string = '';
  private sessionHash: number = 0;
  private activePreset: string = 'auto';
  private pingSeq: number = 0;

  private syncState: string = 'idle';
  private syncText: string = '';
  private barrierId: number = 0;
  private activeBarrier: ActiveBarrier | null = null;
  private dragDebounceTimer: number = -1;

  private masterX: number = -0.56;
  private masterY: number = -0.48;
  private masterRole: string = 'auto';
  private masterGain: number = 1.0;
  private masterDelayMs: number = 0;
  private masterLevel: number = 0;

  private slaves: Map<string, SlaveRecord> = new Map();
  private slaveSession: SlaveSessionInternal | null = null;
  private lastJoinedSession: LastJoinedSession | null = null;
  private slavePendingPcmBarrier: SlavePendingPcmBarrier | null = null;
  private pendingInvite: PendingInviteInternal | null = null;
  private roomPresets: SoundfieldRoomPreset[] = [];

  private meta: SoundfieldPlaybackMeta = {
    playing: false,
    song: null,
    posMs: 0,
    lyricLine: '',
    lyricNext: '',
    lyricTrans: '',
    audioUrl: '',
  };
  private metaPosAtMasterMs: number = 0;
  private httpPortFn: () => number = () => 0;
  private leaderLyricsJson: string = '';
  private leaderLyricsSongKey: string = '';
  private barrierGraceUntil: number = 0;
  private lightAlignTimer: number = -1;

  private tickTimer: number = -1;
  private tickCount: number = 0;
  private lastEmitAt: number = 0;

  // Slave low-latency PCM AudioRenderer lock-free SPSC ring buffer + fractional linear-interpolation PLL
  private renderer: audio.AudioRenderer | null = null;
  private rendererRate: number = 0;
  private rendererFramesWritten: number = 0;
  private measuredPcmLatencyMs: number = HARMONY_PCM_LATENCY_MS;
  private lastReportedPcmLatencyMs: number = HARMONY_PCM_LATENCY_MS;
  private lastLatencyReportAt: number = 0;
  private ringL: Int16Array = new Int16Array(RING_FRAMES);
  private ringR: Int16Array = new Int16Array(RING_FRAMES);
  private ringRead: number = 0;
  private ringReadFrac: number = 0;
  private ringWrite: number = 0;
  private ringFlushGen: number = 0;
  private ringLocalFlushGen: number = 0;
  private ringTargetFillFrames: number = 0;
  private ringPllRate: number = 1.0;
  private ringPrimed: boolean = false;
  private ringActiveDrain: boolean = false;
  private ringStartTargetLocalMs: number = 0;
  private slaveBarrierHold: boolean = false;
  private slaveBarrierAcceptAfterMs: number = 0;
  private pcmReorderMap: Map<number, DecodedPcmPacket> = new Map();
  private pcmExpectedSeq: number = 0;
  private pcmSmoothedGain: number = 1.0;
  private lastOutL: number = 0;
  private lastOutR: number = 0;

  // Slave fallback AVPlayer when another HarmonyOS device leads via sync-url
  private urlPlayer: media.AVPlayer | null = null;
  private urlCurrentSrc: string = '';
  private urlReady: boolean = false;
  private urlLastPlaying: boolean = false;
  private urlLastPosMs: number = 0;
  private urlLastPlayAtMaster: number = 0;
  private urlLastClockOffset: number = 0;
  private urlLastDelayMs: number = 0;
  private urlMaxOutputLatencyMs: number = HARMONY_URL_LATENCY_MS;
  private urlIsHeartbeat: boolean = false;
  private urlFollowupTimers: number[] = [];
  private urlCommitTimer: number = -1;
  private urlCommitGraceUntil: number = 0;
  private urlLastSeekAt: number = 0;
  private urlPendingBarrierId: number = 0;
  private urlPendingTargetPosMs: number = 0;
  private urlPendingBarrierSent: boolean = false;
  private urlSeekOverheadMs: number = 55;

  setHttpPortProvider(fn: () => number): void {
    this.httpPortFn = fn;
  }

  getLeaderLyricsJson(): string {
    if (this.mode !== 'master' || !this.leaderLyricsJson) {
      return '{"ok":false,"lines":[],"translation":[],"romaji":[]}';
    }
    return this.leaderLyricsJson;
  }

  async fetchLeaderLyrics(): Promise<SoundfieldLyricsBundle | null> {
    const sl = this.slaveSession;
    if (this.mode !== 'slave' || !sl || !sl.masterAddr) return null;
    const online = this.devicesFn().find((d: LanDevice) => d.id === sl.masterId);
    const port = sl.masterHttpPort > 0 ? sl.masterHttpPort : (online?.port ?? 0);
    if (port <= 0) return null;
    const client = http.createHttp();
    try {
      const resp = await client.request(
        `http://${sl.masterAddr}:${port}/soundfield/lyrics?sid=${encodeURIComponent(sl.sid)}`,
        {
          method: http.RequestMethod.GET,
          connectTimeout: 1800,
          readTimeout: 2200,
        }
      );
      if (resp.responseCode !== 200 || typeof resp.result !== 'string' || !resp.result) return null;
      const parsed = JSON.parse(resp.result) as SoundfieldLyricsBundle;
      return parsed && parsed.ok && Array.isArray(parsed.lines) ? parsed : null;
    } catch (_) {
      return null;
    } finally {
      try { client.destroy(); } catch (_) {}
    }
  }

  initialize(
    context: common.UIAbilityContext,
    deviceIdFn: () => string,
    deviceNameFn: () => string,
    devicesFn: () => LanDevice[],
    trustTokenFn: (peerId: string) => string,
    verifyTrustFn: (peerId: string, token: string) => boolean,
    onState: (snap: SoundfieldSnapshot) => void,
    onPauseLocal: () => void,
    onBarrierHold?: (wantPlaying: boolean, targetPosMs: number) => void,
    onBarrierCommit?: (wantPlaying: boolean, targetPosMs: number, localStartAtMs: number) => void,
    onRemoteCmd?: (action: string, op: string, posMs: number, song: Song | null) => void,
  ): void {
    this.context = context;
    this.deviceIdFn = deviceIdFn;
    this.deviceNameFn = deviceNameFn;
    this.devicesFn = devicesFn;
    this.trustTokenFn = trustTokenFn;
    this.verifyTrustFn = verifyTrustFn;
    this.onStateCb = onState;
    this.onPauseLocalCb = onPauseLocal;
    this.onBarrierHoldCb = onBarrierHold ?? null;
    this.onBarrierCommitCb = onBarrierCommit ?? null;
    this.onRemoteCmdCb = onRemoteCmd ?? null;
    this.roomPresets = this.loadRoomPresets();
    this.start().catch(() => {});
    this.emitState(true);
  }

  async start(): Promise<void> {
    if (this.started) return;
    this.started = true;
    const udp = socket.constructUDPSocketInstance();
    const local: socket.NetAddress = { address: '0.0.0.0', port: SOUNDFIELD_PORT, family: 1 };
    try {
      await udp.bind(local);
      await udp.setExtraOptions({ reuseAddress: true });
      udp.on('message', (info: socket.SocketMessageInfo) => this.handleMessage(info));
      udp.on('error', () => {});
      this.udp = udp;
    } catch (_) {
      try { await udp.close(); } catch (_) {}
      this.udp = null;
    }
    if (this.tickTimer >= 0) clearInterval(this.tickTimer);
    this.tickTimer = setInterval(() => this.onTick(), 350);
  }

  stop(): void {
    this.dissolve();
    this.clearUrlFollowupTimers();
    this.started = false;
    if (this.tickTimer >= 0) {
      clearInterval(this.tickTimer);
      this.tickTimer = -1;
    }
    if (this.dragDebounceTimer >= 0) {
      clearTimeout(this.dragDebounceTimer);
      this.dragDebounceTimer = -1;
    }
    const u = this.udp;
    this.udp = null;
    if (u) {
      u.close().catch(() => {});
    }
    this.stopSlaveRenderer().catch(() => {});
    this.stopUrlPlayer().catch(() => {});
  }

  private maxNodeRadius(): number {
    let maxR = Math.hypot(this.masterX, this.masterY);
    this.slaves.forEach((s: SlaveRecord) => {
      const r = Math.hypot(s.x, s.y);
      if (r > maxR) maxR = r;
    });
    return Math.max(0.35, maxR);
  }

  private serializeLeaderNodes(): WireNodeObj[] {
    const selfId = this.deviceIdFn() || 'harmony-local';
    const selfName = this.deviceNameFn() || 'HarmonyOS 设备';
    const maxR = this.maxNodeRadius();
    const mw: SpatialWeights = resolveSpatialWeights(this.masterRole, this.masterX, this.masterY, maxR);
    const out: WireNodeObj[] = [{
      id: selfId,
      name: selfName,
      platform: 'harmony',
      x: this.masterX,
      y: this.masterY,
      role: this.masterRole,
      badge: mw.badge,
      roleLabel: roleLabel(this.masterRole),
      gain: this.masterGain,
      delayMs: this.masterDelayMs,
      autoHaasDelayMs: mw.autoHaasDelayMs,
      effectiveDelayMs: Math.round((this.masterDelayMs + mw.autoHaasDelayMs) * 10) / 10,
      rttMs: 0,
      level: this.masterLevel,
      status: 'connected',
    }];
    this.slaves.forEach((s: SlaveRecord) => {
      const sw: SpatialWeights = resolveSpatialWeights(s.role, s.x, s.y, maxR);
      out.push({
        id: s.id,
        name: s.name,
        platform: s.platform,
        x: s.x,
        y: s.y,
        role: s.role,
        badge: sw.badge,
        roleLabel: roleLabel(s.role),
        gain: s.gain,
        delayMs: s.delayMs,
        autoHaasDelayMs: sw.autoHaasDelayMs,
        effectiveDelayMs: Math.round((s.delayMs + sw.autoHaasDelayMs) * 10) / 10,
        rttMs: Math.round(s.rttMs * 10) / 10,
        level: s.level,
        status: s.status,
      });
    });
    return out;
  }

  snapshot(): SoundfieldSnapshot {
    const selfId = this.deviceIdFn() || 'harmony-local';
    const selfName = this.deviceNameFn() || 'HarmonyOS 设备';
    const nodes: SoundfieldNodeState[] = [];
    let effPreset = this.activePreset;
    let effSyncState = this.syncState;
    let effSyncText = this.syncText;
    let avgRtt = 0;
    let leaderId = selfId;

    if (this.mode === 'slave' && this.slaveSession) {
      const sl = this.slaveSession;
      effPreset = sl.preset || 'auto';
      effSyncState = sl.syncState || 'synced';
      effSyncText = sl.syncText || '';
      leaderId = sl.masterId;
      const rawNodes: PeerMirrorNode[] = sl.nodes.length > 0 ? sl.nodes : [
        {
          id: sl.masterId,
          name: sl.masterName,
          platform: sl.masterPlatform,
          x: -0.56,
          y: -0.48,
          role: 'auto',
          gain: 1.0,
          delayMs: 0,
          rttMs: 0,
          level: 0,
          status: 'connected',
        },
        {
          id: selfId,
          name: selfName,
          platform: 'harmony',
          x: sl.x,
          y: sl.y,
          role: sl.role,
          gain: sl.gain,
          delayMs: sl.delayMs,
          rttMs: sl.rttMs,
          level: 0,
          status: 'connected',
        },
      ];
      let maxR = 0.35;
      for (const rn of rawNodes) {
        const r = Math.hypot(rn.x, rn.y);
        if (r > maxR) maxR = r;
      }
      for (const rn of rawNodes) {
        const w = resolveSpatialWeights(rn.role, rn.x, rn.y, maxR);
        nodes.push({
          id: rn.id,
          name: rn.name,
          platform: rn.platform,
          isSelf: rn.id === selfId,
          address: '',
          x: rn.x,
          y: rn.y,
          role: rn.role,
          badge: w.badge,
          roleLabel: roleLabel(rn.role),
          gain: rn.gain,
          delayMs: rn.delayMs,
          autoHaasDelayMs: w.autoHaasDelayMs,
          effectiveDelayMs: Math.round((rn.delayMs + w.autoHaasDelayMs) * 10) / 10,
          rttMs: Math.round(rn.rttMs * 10) / 10,
          clockOffsetMs: rn.id === selfId ? Math.round(sl.clockOffsetMs * 10) / 10 : 0,
          level: rn.level,
          status: rn.status,
        });
      }
      avgRtt = Math.round(sl.rttMs * 10) / 10;
    } else {
      const maxR = this.maxNodeRadius();
      const mw: SpatialWeights = resolveSpatialWeights(this.masterRole, this.masterX, this.masterY, maxR);
      nodes.push({
        id: selfId,
        name: selfName,
        platform: 'harmony',
        isSelf: true,
        address: '',
        x: this.masterX,
        y: this.masterY,
        role: this.masterRole,
        badge: mw.badge,
        roleLabel: roleLabel(this.masterRole),
        gain: this.masterGain,
        delayMs: this.masterDelayMs,
        autoHaasDelayMs: mw.autoHaasDelayMs,
        effectiveDelayMs: Math.round((this.masterDelayMs + mw.autoHaasDelayMs) * 10) / 10,
        rttMs: 0,
        clockOffsetMs: 0,
        level: this.masterLevel,
        status: 'connected',
      });
      let rttSum = 0;
      let rttCnt = 0;
      this.slaves.forEach((s: SlaveRecord) => {
        const sw: SpatialWeights = resolveSpatialWeights(s.role, s.x, s.y, maxR);
        rttSum += s.rttMs;
        rttCnt += 1;
        nodes.push({
          id: s.id,
          name: s.name,
          platform: s.platform,
          isSelf: false,
          address: s.address,
          x: s.x,
          y: s.y,
          role: s.role,
          badge: sw.badge,
          roleLabel: roleLabel(s.role),
          gain: s.gain,
          delayMs: s.delayMs,
          autoHaasDelayMs: sw.autoHaasDelayMs,
          effectiveDelayMs: Math.round((s.delayMs + sw.autoHaasDelayMs) * 10) / 10,
          rttMs: Math.round(s.rttMs * 10) / 10,
          clockOffsetMs: Math.round(s.clockOffsetMs * 10) / 10,
          level: s.level,
          status: s.status,
        });
      });
      avgRtt = rttCnt > 0 ? Math.round((rttSum / rttCnt) * 10) / 10 : 0;
    }

    let slaveInfo: SoundfieldSlaveInfo | null = null;
    if (this.slaveSession) {
      const sl = this.slaveSession;
      const sw = resolveSpatialWeights(sl.role, sl.x, sl.y, 1);
      slaveInfo = {
        sid: sl.sid,
        masterId: sl.masterId,
        masterName: sl.masterName,
        masterPlatform: sl.masterPlatform,
        role: sl.role,
        badge: sw.badge,
        roleLabel: roleLabel(sl.role),
        gain: sl.gain,
        delayMs: sl.delayMs,
        clockOffsetMs: Math.round(sl.clockOffsetMs * 10) / 10,
        rttMs: Math.round(sl.rttMs * 10) / 10,
        playing: sl.playing,
        song: sl.song,
        songName: sl.song?.name || '',
        songArtist: sl.song?.singer || '',
        songCover: sl.song?.coverUrl || '',
        posMs: sl.posMs,
        posAtMasterMs: sl.posAtMasterMs,
        lyricLine: sl.lyricLine,
        lyricNext: sl.lyricNext,
        lyricTrans: sl.lyricTrans,
        modeKind: sl.modeKind,
      };
    }

    let invInfo: SoundfieldPendingInvite | null = null;
    if (this.pendingInvite) {
      const p = this.pendingInvite;
      invInfo = {
        sid: p.sid,
        masterId: p.masterId,
        masterName: p.masterName,
        masterPlatform: p.masterPlatform,
        role: p.role,
        roleLabel: roleLabel(p.role),
        songName: p.song?.name || '',
        songArtist: p.song?.singer || '',
      };
    }

    const active = (this.mode === 'master' && nodes.length > 1) || (this.mode === 'slave' && this.slaveSession !== null);

    return {
      mode: this.mode,
      active,
      sessionId: this.sessionId,
      leaderId,
      preset: effPreset,
      selfId,
      selfName,
      leadMs: TARGET_LEAD_MS,
      avgRttMs: avgRtt,
      syncState: effSyncState,
      syncText: effSyncText,
      barrierId: this.barrierId,
      nodes,
      slave: slaveInfo,
      pendingInvite: invInfo,
      presets: this.roomPresets.slice(),
    };
  }

  private emitState(force: boolean = false): void {
    const now = Date.now();
    if (!force && now - this.lastEmitAt < 110) return;
    this.lastEmitAt = now;
    this.onStateCb?.(this.snapshot());
  }

  private sendCtrl(address: string, msg: CtrlMessage): void {
    if (!this.udp || !address) return;
    msg.protocol = SOUNDFIELD_PROTOCOL;
    const data = encodeCtrlPacket(JSON.stringify(msg));
    const dest: socket.NetAddress = { address, port: SOUNDFIELD_PORT, family: 1 };
    this.udp.send({ data, address: dest }).catch(() => {});
  }

  private sendPeerCmd(msg: CtrlMessage): boolean {
    if (this.mode !== 'slave' || !this.slaveSession || !this.slaveSession.masterAddr) return false;
    msg.t = 'cmd';
    msg.sid = this.slaveSession.sid;
    msg.senderId = this.deviceIdFn();
    this.sendCtrl(this.slaveSession.masterAddr, msg);
    return true;
  }

  private clearUrlFollowupTimers(): void {
    for (let i = 0; i < this.urlFollowupTimers.length; i++) {
      clearTimeout(this.urlFollowupTimers[i]);
    }
    this.urlFollowupTimers = [];
  }

  private clearActiveBarrier(): void {
    this.clearUrlFollowupTimers();
    if (this.activeBarrier) {
      if (this.activeBarrier.timer >= 0) clearTimeout(this.activeBarrier.timer);
      if (this.activeBarrier.round2Timer >= 0) clearTimeout(this.activeBarrier.round2Timer);
      if (this.activeBarrier.commitTimer >= 0) clearTimeout(this.activeBarrier.commitTimer);
    }
    this.activeBarrier = null;
  }

  private sendInviteToSlave(rec: SlaveRecord, isReconnect: boolean = false): void {
    if (this.mode !== 'master') return;
    const online = this.devicesFn().find((d: LanDevice) => d.id === rec.id);
    if (online && online.address) {
      rec.address = online.address;
      if (online.name) rec.name = online.name;
    }
    if (!rec.address) return;
    rec.lastReinviteAt = Date.now();
    this.sendCtrl(rec.address, {
      t: 'invite',
      sid: this.sessionId,
      leaderId: this.deviceIdFn(),
      masterId: this.deviceIdFn(),
      masterName: this.deviceNameFn(),
      masterPlatform: 'harmony',
      httpPort: this.httpPortFn(),
      trustToken: this.trustTokenFn(rec.id),
      reconnect: Boolean(isReconnect || rec.wasConnected),
      role: rec.role,
      x: rec.x,
      y: rec.y,
      gain: rec.gain,
      delayMs: rec.delayMs,
      preset: this.activePreset,
      sampleRate: DEFAULT_SAMPLE_RATE,
      channels: 2,
      playing: this.meta.playing,
      posMs: Math.round(this.meta.posMs),
      posAtMasterMs: this.metaPosAtMasterMs > 0 ? this.metaPosAtMasterMs : Date.now(),
      audioUrl: this.meta.audioUrl,
      modeKind: 'url',
      song: songToWire(this.meta.song),
      nodes: this.serializeLeaderNodes(),
    });
  }

  private sendRejoinProbe(force: boolean = false): void {
    const last = this.lastJoinedSession;
    if (this.mode !== 'idle' || !last) return;
    const now = Date.now();
    if (now - last.at > LAST_SESSION_TTL_MS) {
      this.lastJoinedSession = null;
      return;
    }
    const online = this.devicesFn().find((d: LanDevice) => d.id === last.masterId);
    if (online && online.address) last.masterAddr = online.address;
    if (!last.masterAddr) return;
    if (!force && !online && now - last.at > 5 * 60 * 1000) return;
    this.sendCtrl(last.masterAddr, {
      t: 'rejoin',
      sid: last.sid,
      slaveId: this.deviceIdFn(),
      slaveName: this.deviceNameFn(),
      slavePlatform: 'harmony',
      trustToken: this.trustTokenFn(last.masterId),
      baseLatencyMs: Math.round(this.measuredPcmLatencyMs),
    });
  }

  private evaluateBarrierProgress(bid: number): void {
    const b = this.activeBarrier;
    if (!b || b.id !== bid || this.mode !== 'master') return;
    const total = b.expectedIds.length + 1;
    let readyCnt = 1;
    let audioOkCnt = 1;
    let latencyOkCnt = 1;
    let worstSpread = 0;

    for (const devId of b.expectedIds) {
      const s = this.slaves.get(devId);
      if (b.readyIds.has(devId)) readyCnt += 1;
      if (b.audioOkIds.has(devId)) audioOkCnt += 1;
      if (s && s.barrierLatencyOk) latencyOkCnt += 1;
      if (s && s.barrierSpreadMs < 900 && s.barrierSpreadMs > worstSpread) worstSpread = s.barrierSpreadMs;
    }

    if (audioOkCnt < total) {
      this.syncText = `深度自检中：检测音质与缓冲 (${audioOkCnt}/${total})…`;
    } else if (latencyOkCnt < total) {
      const spTxt = worstSpread > 0 ? ` · 抖动 ${worstSpread.toFixed(1)}ms` : '';
      this.syncText = b.round >= 2
        ? `二次深度自检中：稳定网络延迟${spTxt}…`
        : `音质正常 · 校准延迟中 (${latencyOkCnt}/${total}${spTxt})…`;
    } else {
      this.syncText = '音质与延迟达标 · 即将同步开播…';
    }
    this.emitState(false);

    if (readyCnt >= total && audioOkCnt >= total && latencyOkCnt >= total) {
      const minWait = Math.max(0, BARRIER_MIN_HOLD_MS - (Date.now() - b.startedAt));
      if (minWait === 0) {
        this.commitSyncBarrier(bid);
      } else if (b.commitTimer < 0) {
        b.commitTimer = setTimeout(() => {
          if (this.activeBarrier && this.activeBarrier.id === bid) {
            this.commitSyncBarrier(bid);
          }
        }, minWait);
      }
    }
  }

  triggerSyncBarrier(reason: string = 'change', wantPlayingOpt?: boolean, targetPosMsOpt?: number): void {
    if (this.mode === 'slave') {
      this.sendPeerCmd({ action: 'recheck', reason });
      return;
    }
    if (this.mode === 'idle' && this.lastJoinedSession) {
      this.sendRejoinProbe(true);
      return;
    }
    if (this.mode !== 'master') return;

    // Heal any temporarily offline/reconnecting or pending peers immediately with fresh LAN IP!
    this.slaves.forEach((s: SlaveRecord) => {
      const online = this.devicesFn().find((d: LanDevice) => d.id === s.id);
      if (online && online.address) s.address = online.address;
      if (s.status === 'reconnecting' || s.status === 'inviting') {
        this.sendInviteToSlave(s, s.wasConnected);
      }
    });

    const connected: SlaveRecord[] = [];
    this.slaves.forEach((s: SlaveRecord) => {
      if (s.status === 'connected' && s.address) connected.push(s);
    });
    if (connected.length === 0) {
      this.clearActiveBarrier();
      if (this.slaves.size > 0) {
        this.syncState = 'checking';
        this.syncText = '正在自动重连设备并重新同步…';
      } else {
        this.syncState = 'idle';
        this.syncText = '';
      }
      this.emitState(true);
      return;
    }

    this.clearActiveBarrier();
    const bid = ++this.barrierId;
    const wantPlaying = wantPlayingOpt !== undefined ? wantPlayingOpt : this.meta.playing;
    const targetPosMs = Math.max(0, Math.round(targetPosMsOpt !== undefined ? targetPosMsOpt : this.meta.posMs));
    const myId = this.deviceIdFn();

    this.syncState = 'checking';
    this.syncText = `深度自检中：检测音质与延迟 (1/${connected.length + 1})…`;

    const readyIds = new Set<string>();
    readyIds.add(myId);
    const audioOkIds = new Set<string>();
    audioOkIds.add(myId);
    const latencies = new Map<string, number>();
    latencies.set(myId, HARMONY_URL_LATENCY_MS);
    const expectedIds = connected.map((s: SlaveRecord) => s.id);

    const round2Timer = setTimeout(() => {
      const b = this.activeBarrier;
      if (!b || b.id !== bid || this.mode !== 'master') return;
      const needRound2: SlaveRecord[] = [];
      for (const devId of b.expectedIds) {
        const s = this.slaves.get(devId);
        if (s && (!s.barrierLatencyOk || !b.audioOkIds.has(devId))) {
          needRound2.push(s);
        }
      }
      if (needRound2.length === 0) {
        this.evaluateBarrierProgress(bid);
        return;
      }
      b.round = 2;
      this.syncText = '二次深度自检中：稳定网络延迟与音质…';
      this.emitState(true);
      for (const s of needRound2) {
        this.sendPingBurst(s, 8, 30, 0);
      }
    }, BARRIER_ROUND2_CHECK_MS);

    const timer = setTimeout(() => {
      if (this.activeBarrier && this.activeBarrier.id === bid) {
        this.commitSyncBarrier(bid);
      }
    }, BARRIER_MAX_CAP_MS);

    this.activeBarrier = {
      id: bid,
      reason,
      wantPlaying,
      targetPosMs,
      round: 1,
      expectedIds,
      readyIds,
      audioOkIds,
      latencies,
      startedAt: Date.now(),
      timer,
      round2Timer,
      commitTimer: -1,
    };

    // Hold local HarmonyOS AVPlayer at targetPosMs until all devices pass audio + latency checks
    this.onBarrierHoldCb?.(wantPlaying, targetPosMs);

    const nodes = this.serializeLeaderNodes();
    const songObj = songToWire(this.meta.song);
    for (const s of connected) {
      s.barrierSamples = [];
      s.barrierLatencyOk = false;
      s.barrierSpreadMs = 999;
      this.sendCtrl(s.address, {
        t: 'barrier-prepare',
        sid: this.sessionId,
        barrierId: bid,
        reason,
        modeKind: 'url',
        wantPlaying,
        targetPosMs,
        url: this.meta.audioUrl,
        song: songObj,
        preset: this.activePreset,
        nodes,
      });
      this.sendPingBurst(s, 12, 32, 2);
    }
    this.emitState(true);
  }

  triggerLightAlign(reason: string = 'manual'): void {
    if (this.mode === 'slave') {
      this.sendPeerCmd({ action: 'recheck', reason });
      return;
    }
    if (this.mode === 'idle' && this.lastJoinedSession) {
      this.sendRejoinProbe(true);
      return;
    }
    if (this.mode !== 'master' || this.activeBarrier !== null) return;
    const connected: SlaveRecord[] = [];
    this.slaves.forEach((s: SlaveRecord) => {
      const online = this.devicesFn().find((d: LanDevice) => d.id === s.id);
      if (online && online.address) s.address = online.address;
      if (s.status === 'connected' && s.address) connected.push(s);
    });
    if (!connected.length) {
      this.syncState = this.slaves.size > 0 ? 'checking' : 'idle';
      this.syncText = this.slaves.size > 0 ? '正在自动重连设备…' : '';
      this.emitState(true);
      return;
    }
    if (this.lightAlignTimer >= 0) {
      clearTimeout(this.lightAlignTimer);
      this.lightAlignTimer = -1;
    }
    this.syncState = 'checking';
    this.syncText = `无感校准延迟中 (${connected.length + 1} 台设备)…`;
    this.broadcastStateToAllSlaves();
    this.emitState(true);
    for (const s of connected) {
      this.sendPingBurst(s, 8, 36, 1);
    }
    this.lightAlignTimer = setTimeout(() => {
      this.lightAlignTimer = -1;
      if (this.mode !== 'master' || this.activeBarrier !== null) return;
      let aliveCnt = 0;
      let rttSum = 0;
      this.slaves.forEach((s: SlaveRecord) => {
        if (s.status === 'connected') {
          aliveCnt += 1;
          rttSum += s.rttMs;
        }
      });
      const avgRtt = aliveCnt > 0 ? Math.round((rttSum / aliveCnt) * 10) / 10 : 0;
      this.syncState = 'synced';
      this.syncText = `平滑对齐完成 · ${aliveCnt + 1} 台在线${avgRtt > 0 ? ` (RTT ${avgRtt}ms)` : ''}`;
      this.broadcastStateToAllSlaves();
      this.emitState(true);
    }, 460);
  }

  private scheduleDebouncedBarrier(reason: string, delayMs: number = 280): void {
    if (this.dragDebounceTimer >= 0) clearTimeout(this.dragDebounceTimer);
    this.dragDebounceTimer = setTimeout(() => {
      this.dragDebounceTimer = -1;
      if (this.mode === 'master' && this.slaves.size > 0 && this.activeBarrier === null) {
        this.triggerLightAlign(reason);
      }
    }, delayMs);
  }

  private commitSyncBarrier(bid: number): void {
    const b = this.activeBarrier;
    if (!b || b.id !== bid || this.mode !== 'master') return;
    if (b.timer >= 0) clearTimeout(b.timer);
    if (b.round2Timer >= 0) clearTimeout(b.round2Timer);
    if (b.commitTimer >= 0) clearTimeout(b.commitTimer);
    this.activeBarrier = null;

    const connected: SlaveRecord[] = [];
    let maxLat = HARMONY_URL_LATENCY_MS;
    let maxRtt = 0;
    let rttSum = 0;
    let allAudioOk = true;
    b.latencies.forEach((v: number) => {
      if (v > maxLat) maxLat = v;
    });
    this.slaves.forEach((s: SlaveRecord) => {
      if (s.status === 'connected' && s.address) {
        connected.push(s);
        if (s.rttMs > maxRtt) maxRtt = s.rttMs;
        rttSum += s.rttMs;
        if (s.outputLatencyMs > maxLat) maxLat = s.outputLatencyMs;
        if (!b.audioOkIds.has(s.id)) allAudioOk = false;
      }
    });
    maxLat = clampNum(maxLat, 30, 260);
    const startAtMasterMs = Date.now() + Math.max(280, Math.round(maxRtt * 3 + 200));
    const avgRtt = connected.length > 0 ? Math.round((rttSum / connected.length) * 10) / 10 : 0;

    this.syncState = 'synced';
    this.syncText = `${allAudioOk ? '音质与延迟自检通过' : '延迟自检完成'} · ${connected.length + 1} 台已对齐${avgRtt > 0 ? ` (RTT ${avgRtt}ms)` : ''}`;
    this.barrierGraceUntil = Date.now() + 2800;
    this.meta.posMs = b.targetPosMs;
    this.metaPosAtMasterMs = startAtMasterMs;

    const maxR = this.maxNodeRadius();
    const mw = resolveSpatialWeights(this.masterRole, this.masterX, this.masterY, maxR);
    const leaderEffDelay = Math.round((this.masterDelayMs + mw.autoHaasDelayMs) * 10) / 10;
    const leaderStartLocalMs = startAtMasterMs + Math.max(0, maxLat - HARMONY_URL_LATENCY_MS) + leaderEffDelay;

    for (const s of connected) {
      const sw = resolveSpatialWeights(s.role, s.x, s.y, maxR);
      this.sendCtrl(s.address, {
        t: 'barrier-commit',
        sid: this.sessionId,
        barrierId: bid,
        modeKind: 'url',
        wantPlaying: b.wantPlaying,
        targetPosMs: b.targetPosMs,
        startAtMasterMs,
        maxOutputLatencyMs: maxLat,
        clockOffsetMs: Math.round(s.clockOffsetMs * 100) / 100,
        delayMs: Math.round((s.delayMs + sw.autoHaasDelayMs) * 10) / 10,
      });
    }

    this.onBarrierCommitCb?.(b.wantPlaying, b.targetPosMs, leaderStartLocalMs);
    this.clearUrlFollowupTimers();
    if (b.wantPlaying && connected.length > 0 && this.meta.audioUrl.length > 0) {
      const baseDelay = Math.max(180, Math.round(leaderStartLocalMs - Date.now()));
      const delays = [baseDelay + 380, baseDelay + 960];
      for (let i = 0; i < delays.length; i++) {
        const tid = setTimeout(() => {
          if (this.mode !== 'master' || this.activeBarrier !== null || !this.meta.playing || !this.meta.audioUrl) return;
          this.slaves.forEach((s: SlaveRecord) => {
            if (s.status === 'connected') this.sendSyncUrlToSlave(s, true);
          });
        }, delays[i]);
        this.urlFollowupTimers.push(tid);
      }
    }
    this.broadcastStateToAllSlaves();
    this.emitState(true);
  }

  updatePlaybackMeta(next: SoundfieldPlaybackMeta, forcePush: boolean = false): void {
    const now = Date.now();
    const prevPlaying = this.meta.playing;
    const prevSongKey = songIdentityKey(this.meta.song);
    const prevUrl = this.meta.audioUrl;
    const prevPos = this.meta.posMs;
    const prevAt = this.metaPosAtMasterMs > 0 ? this.metaPosAtMasterMs : now;

    const nextSongKey = songIdentityKey(next.song);
    const urlChanged = next.audioUrl !== prevUrl;
    const changed = urlChanged || next.playing !== prevPlaying || nextSongKey !== prevSongKey || next.lyricLine !== this.meta.lyricLine;

    this.meta = {
      playing: next.playing,
      song: next.song,
      posMs: Math.max(0, next.posMs),
      lyricLine: next.lyricLine,
      lyricNext: next.lyricNext,
      lyricTrans: next.lyricTrans,
      audioUrl: next.audioUrl,
    };
    this.metaPosAtMasterMs = now;
    if (next.lyricsBundle && next.lyricsBundle.lines.length > 0) {
      this.leaderLyricsSongKey = next.lyricsBundle.songKey || nextSongKey;
      const wrapped: SoundfieldLyricsBundle = {
        ok: true,
        sid: this.sessionId,
        songKey: this.leaderLyricsSongKey,
        lines: next.lyricsBundle.lines,
        translation: next.lyricsBundle.translation,
        romaji: next.lyricsBundle.romaji,
      };
      this.leaderLyricsJson = JSON.stringify(wrapped);
    } else if (nextSongKey && nextSongKey !== this.leaderLyricsSongKey) {
      this.leaderLyricsSongKey = nextSongKey;
      this.leaderLyricsJson = '';
    }

    if (this.mode !== 'master') return;
    if (changed || forcePush) {
      this.broadcastStateToAllSlaves();
    }

    if (this.slaves.size > 0 && !next.fromBarrier && this.activeBarrier === null) {
      const inGrace = now < this.barrierGraceUntil;
      const elapsed = prevPlaying ? Math.max(0, now - prevAt) : 0;
      const seekJumped = !inGrace && prevPlaying && next.playing && Math.abs(next.posMs - (prevPos + elapsed)) > 1800;
      const startedPlaying = !inGrace && !prevPlaying && next.playing;
      const trackReady = (nextSongKey !== prevSongKey || urlChanged) && next.audioUrl.length > 0 && next.playing;
      if (trackReady) {
        this.triggerSyncBarrier('track', true, next.posMs);
      } else if (startedPlaying && next.audioUrl.length > 0) {
        this.triggerSyncBarrier('play', true, next.posMs);
      } else if (seekJumped && next.audioUrl.length > 0) {
        this.triggerSyncBarrier('seek', true, next.posMs);
      } else if (!next.playing && prevPlaying) {
        this.slaves.forEach((s: SlaveRecord) => {
          if (s.status === 'connected') this.sendSyncUrlToSlave(s);
        });
      }
    }
  }

  sendRemotePlayback(op: string, posMs: number = 0): boolean {
    if (this.mode !== 'slave') return false;
    return this.sendPeerCmd({ action: 'playback', op, posMs: Math.max(0, Math.round(posMs)) });
  }

  sendRemotePlaySong(song: Song): boolean {
    if (this.mode !== 'slave') return false;
    return this.sendPeerCmd({ action: 'play-song', song: songToWire(song) });
  }

  inviteDevice(deviceId: string, patch?: SoundfieldNodePatch, addrOverride?: string, nameOverride?: string, platOverride?: string): boolean {
    if (this.mode === 'slave' && this.slaveSession) {
      const dev = this.devicesFn().find((d: LanDevice) => d.id === deviceId);
      if (!dev || !dev.address) return false;
      this.sendPeerCmd({
        action: 'invite',
        deviceId: dev.id,
        name: dev.name || 'LxMine 设备',
        platform: dev.platform || 'unknown',
        address: dev.address,
      });
      return true;
    }

    const online = this.devicesFn().find((d: LanDevice) => d.id === deviceId);
    const resolvedAddr = online?.address || addrOverride || '';
    if (!resolvedAddr) return false;
    const resolvedName = online?.name || nameOverride || 'LxMine 设备';
    const resolvedPlat = online?.platform || platOverride || 'unknown';

    if (this.mode === 'slave') this.leaveSlaveInternal(true);
    if (this.mode !== 'master') {
      this.mode = 'master';
      this.sessionId = `sf-${Date.now().toString(36)}-${Math.floor(Math.random() * 65535).toString(16)}`;
      this.sessionHash = hashSessionId(this.sessionId);
    }
    const existing = this.slaves.get(deviceId);
    const slots: LayoutSlot[] = layoutForPreset(this.activePreset, this.slaves.size + 2);
    const defSlot: LayoutSlot = slots[Math.min(this.slaves.size + 1, slots.length - 1)];
    const x = patch?.x !== undefined ? clampNum(patch.x, -1, 1) : (existing ? existing.x : defSlot.x);
    const y = patch?.y !== undefined ? clampNum(patch.y, -1, 1) : (existing ? existing.y : defSlot.y);
    const role = (patch?.role && SOUNDFIELD_ROLES.includes(patch.role)) ? patch.role : (existing ? existing.role : defSlot.role);
    const gain = patch?.gain !== undefined ? clampNum(patch.gain, 0, 1.5) : (existing ? existing.gain : 1.0);
    const delayMs = patch?.delayMs !== undefined ? clampNum(patch.delayMs, -180, 180) : (existing ? existing.delayMs : 0);

    const rec: SlaveRecord = existing ?? {
      id: deviceId,
      name: resolvedName,
      platform: resolvedPlat,
      address: resolvedAddr,
      x, y, role, gain, delayMs,
      rttMs: 0,
      clockOffsetMs: 0,
      samples: [],
      barrierSamples: [],
      barrierLatencyOk: false,
      barrierSpreadMs: 999,
      level: 0,
      status: 'inviting',
      wasConnected: false,
      lastReinviteAt: 0,
      lastSeen: Date.now(),
      outputLatencyMs: resolvedPlat === 'harmony' ? HARMONY_URL_LATENCY_MS : 65,
    };
    rec.address = resolvedAddr;
    rec.name = resolvedName;
    rec.x = x; rec.y = y; rec.role = role; rec.gain = gain; rec.delayMs = delayMs;
    if (!existing) rec.status = 'inviting';
    this.slaves.set(deviceId, rec);

    this.sendInviteToSlave(rec, Boolean(existing && existing.wasConnected));
    this.sendPingBurst(rec, 8, 25, 2);
    this.emitState(true);
    return true;
  }

  removeDevice(deviceId: string): void {
    if (this.mode === 'slave' && this.slaveSession) {
      if (deviceId === this.deviceIdFn()) this.leaveSlave();
      else this.sendPeerCmd({ action: 'remove', targetId: deviceId });
      return;
    }
    if (deviceId === this.deviceIdFn()) {
      this.dissolve();
      return;
    }
    const s = this.slaves.get(deviceId);
    if (!s) return;
    this.sendCtrl(s.address, { t: 'leave', sid: this.sessionId, senderId: this.deviceIdFn() });
    this.slaves.delete(deviceId);
    if (this.slaves.size === 0 && this.mode === 'master') {
      this.clearActiveBarrier();
      this.mode = 'idle';
      this.sessionId = '';
      this.sessionHash = 0;
      this.syncState = 'idle';
      this.syncText = '';
      this.emitState(true);
    } else {
      this.broadcastStateToAllSlaves();
      this.triggerSyncBarrier('topology');
    }
  }

  dissolve(): void {
    if (this.mode === 'slave' && this.slaveSession) {
      this.sendPeerCmd({ action: 'dissolve' });
      this.leaveSlaveInternal(false);
      this.emitState(true);
      return;
    }
    this.clearActiveBarrier();
    this.slaves.forEach((s: SlaveRecord) => {
      this.sendCtrl(s.address, { t: 'leave', sid: this.sessionId, senderId: this.deviceIdFn() });
    });
    this.slaves.clear();
    this.mode = 'idle';
    this.sessionId = '';
    this.sessionHash = 0;
    this.syncState = 'idle';
    this.syncText = '';
    this.emitState(true);
  }

  updateNode(deviceId: string, patch: SoundfieldNodePatch): void {
    if (this.mode === 'slave' && this.slaveSession) {
      const sl = this.slaveSession;
      const hit = sl.nodes.find((n: PeerMirrorNode) => n.id === deviceId);
      if (hit) {
        if (patch.x !== undefined) hit.x = clampNum(patch.x, -1, 1);
        if (patch.y !== undefined) hit.y = clampNum(patch.y, -1, 1);
        if (patch.role && SOUNDFIELD_ROLES.includes(patch.role)) hit.role = patch.role;
        if (patch.gain !== undefined) hit.gain = clampNum(patch.gain, 0, 1.5);
        if (patch.delayMs !== undefined) hit.delayMs = clampNum(patch.delayMs, -180, 180);
      }
      if (deviceId === this.deviceIdFn() && patch.gain !== undefined) {
        sl.gain = clampNum(patch.gain, 0, 1.5);
        if (this.urlPlayer && this.urlReady) {
          try { this.urlPlayer.setVolume(Math.min(1, sl.gain)); } catch (_) {}
        }
      }
      const wirePatch: CtrlPatchObj = {};
      if (patch.x !== undefined) wirePatch.x = patch.x;
      if (patch.y !== undefined) wirePatch.y = patch.y;
      if (patch.role !== undefined) wirePatch.role = patch.role;
      if (patch.gain !== undefined) wirePatch.gain = patch.gain;
      if (patch.delayMs !== undefined) wirePatch.delayMs = patch.delayMs;
      this.sendPeerCmd({
        action: 'update-node',
        targetId: deviceId,
        patch: wirePatch,
        dragging: Boolean(patch.dragging),
      });
      this.emitState(!patch.dragging);
      return;
    }

    const selfId = this.deviceIdFn();
    let timingChanged = false;
    if (deviceId === selfId || deviceId === 'self') {
      if (patch.x !== undefined) { this.masterX = clampNum(patch.x, -1, 1); timingChanged = true; }
      if (patch.y !== undefined) { this.masterY = clampNum(patch.y, -1, 1); timingChanged = true; }
      if (patch.role && SOUNDFIELD_ROLES.includes(patch.role)) { this.masterRole = patch.role; timingChanged = true; }
      if (patch.gain !== undefined) this.masterGain = clampNum(patch.gain, 0, 1.5);
      if (patch.delayMs !== undefined) { this.masterDelayMs = clampNum(patch.delayMs, -180, 180); timingChanged = true; }
    } else {
      const s = this.slaves.get(deviceId);
      if (s) {
        if (patch.x !== undefined) { s.x = clampNum(patch.x, -1, 1); timingChanged = true; }
        if (patch.y !== undefined) { s.y = clampNum(patch.y, -1, 1); timingChanged = true; }
        if (patch.role && SOUNDFIELD_ROLES.includes(patch.role)) { s.role = patch.role; timingChanged = true; }
        if (patch.gain !== undefined) s.gain = clampNum(patch.gain, 0, 1.5);
        if (patch.delayMs !== undefined) { s.delayMs = clampNum(patch.delayMs, -180, 180); timingChanged = true; }
      }
    }
    this.broadcastStateToAllSlaves();
    this.emitState(true);
    if (timingChanged && this.mode === 'master' && this.slaves.size > 0 && !patch.dragging) {
      this.scheduleDebouncedBarrier(patch.role ? 'mode' : 'position', patch.role ? 120 : 280);
    }
  }

  applyPreset(presetId: string): void {
    if (this.mode === 'slave' && this.slaveSession) {
      this.slaveSession.preset = presetId;
      this.sendPeerCmd({ action: 'apply-preset', presetId });
      this.emitState(true);
      return;
    }
    const valid = SOUNDFIELD_PRESETS.some((p: SoundfieldPresetSpec) => p.id === presetId);
    this.activePreset = valid ? presetId : 'auto';
    const list: SlaveRecord[] = Array.from(this.slaves.values());
    const slots: LayoutSlot[] = layoutForPreset(this.activePreset, list.length + 1);
    this.masterX = slots[0].x;
    this.masterY = slots[0].y;
    this.masterRole = slots[0].role;
    for (let i = 0; i < list.length; i++) {
      const sl = slots[Math.min(i + 1, slots.length - 1)];
      list[i].x = sl.x;
      list[i].y = sl.y;
      list[i].role = sl.role;
    }
    this.broadcastStateToAllSlaves();
    if (this.mode === 'master' && this.slaves.size > 0) {
      this.triggerLightAlign('mode');
    } else {
      this.emitState(true);
    }
  }

  triggerChime(deviceId: string, kind: string = 'locate', leadMs: number = 160): void {
    const selfId = this.deviceIdFn();
    if (deviceId === selfId || deviceId === 'self') {
      this.playLocalChime(kind, clampNum(leadMs, 0, 1000)).catch(() => {});
      return;
    }
    if (this.mode === 'slave' && this.slaveSession) {
      this.sendPeerCmd({ action: 'chime', targetId: deviceId, kind, leadMs: clampNum(leadMs, 40, 800) });
      return;
    }
    const s = this.slaves.get(deviceId);
    if (!s || !s.address) return;
    this.sendCtrl(s.address, {
      t: 'chime',
      sid: this.sessionId,
      kind,
      playAtMasterMs: Date.now() + clampNum(leadMs, 40, 800),
      clockOffsetMs: s.clockOffsetMs,
    });
  }

  respondInvite(accept: boolean): void {
    const inv = this.pendingInvite;
    this.pendingInvite = null;
    if (!inv) {
      this.emitState(true);
      return;
    }
    if (!accept) {
      this.sendCtrl(inv.masterAddr, {
        t: 'reject',
        sid: inv.sid,
        slaveId: this.deviceIdFn(),
        reason: '用户拒绝加入声场',
      });
      this.emitState(true);
      return;
    }
    this.acceptAsSlave(inv);
  }

  leaveSlave(): void {
    if (this.mode === 'master') {
      this.dissolve();
      return;
    }
    this.leaveSlaveInternal(true);
    this.emitState(true);
  }

  setSlaveGain(gain: number): void {
    const g = clampNum(gain, 0, 1.5);
    if (this.slaveSession) {
      this.slaveSession.gain = g;
      if (this.urlPlayer && this.urlReady) {
        try { this.urlPlayer.setVolume(Math.min(1, g)); } catch (_) {}
      }
      this.sendPeerCmd({ action: 'update-node', targetId: this.deviceIdFn(), patch: { gain: g } });
      this.emitState(true);
    }
  }

  saveRoomPreset(name: string): void {
    const snap = this.snapshot();
    const label = name.trim() || `声场方案 ${this.roomPresets.length + 1}`;
    const nodes: SoundfieldPresetNode[] = snap.nodes.map((n: SoundfieldNodeState): SoundfieldPresetNode => ({
      id: n.id,
      name: n.name,
      platform: n.platform,
      isSelf: n.isSelf,
      x: n.x,
      y: n.y,
      role: n.role,
      gain: n.gain,
      delayMs: n.delayMs,
    }));
    const item: SoundfieldRoomPreset = {
      id: `sfp-${Date.now().toString(36)}`,
      name: label,
      preset: snap.preset,
      savedAt: Date.now(),
      nodes,
    };
    const filtered = this.roomPresets.filter((p: SoundfieldRoomPreset) => p.name !== label);
    this.roomPresets = [item].concat(filtered).slice(0, 16);
    this.saveRoomPresets();
    this.emitState(true);
  }

  deleteRoomPreset(id: string): void {
    this.roomPresets = this.roomPresets.filter((p: SoundfieldRoomPreset) => p.id !== id);
    this.saveRoomPresets();
    this.emitState(true);
  }

  applyRoomPreset(id: string): number {
    const saved = this.roomPresets.find((p: SoundfieldRoomPreset) => p.id === id);
    if (!saved) return 0;
    if (this.mode === 'slave') {
      this.applyPreset(saved.preset || 'auto');
      return 0;
    }
    this.activePreset = saved.preset || 'auto';
    const selfId = this.deviceIdFn();
    let invited = 0;
    for (const n of saved.nodes) {
      if (n.isSelf || n.id === selfId) {
        this.updateNode(selfId, { x: n.x, y: n.y, role: n.role, gain: n.gain, delayMs: n.delayMs });
      } else {
        if (this.inviteDevice(n.id, { x: n.x, y: n.y, role: n.role, gain: n.gain, delayMs: n.delayMs })) {
          invited++;
        }
      }
    }
    this.emitState(true);
    return invited;
  }

  private clearSlavePendingPcmBarrier(): void {
    if (this.slavePendingPcmBarrier && this.slavePendingPcmBarrier.timer >= 0) {
      clearTimeout(this.slavePendingPcmBarrier.timer);
    }
    this.slavePendingPcmBarrier = null;
  }

  private trySendSlavePcmBarrierReady(): void {
    const sb = this.slavePendingPcmBarrier;
    const sl = this.slaveSession;
    if (!sb || sb.sent || this.mode !== 'slave' || !sl) return;
    if (!sb.rendererReady || sb.probePassed < 4) return;
    sb.sent = true;
    if (sb.timer >= 0) clearTimeout(sb.timer);
    this.sendCtrl(sl.masterAddr, {
      t: 'barrier-ready',
      sid: sl.sid,
      barrierId: sb.id,
      deviceId: this.deviceIdFn(),
      ready: true,
      audioOk: true,
      probePassed: sb.probePassed,
      minSnrDb: sb.minSnrDb < 90 ? Math.round(sb.minSnrDb * 10) / 10 : 0,
      modeKind: 'pcm',
      outputLatencyMs: Math.round(this.measuredPcmLatencyMs),
    });
  }

  private acceptAsSlave(inv: PendingInviteInternal): void {
    this.onPauseLocalCb?.();
    if (this.mode === 'master') {
      this.clearActiveBarrier();
      this.slaves.clear();
    }
    this.leaveSlaveInternal(true, false);
    this.mode = 'slave';
    this.sessionId = inv.sid;
    this.sessionHash = hashSessionId(inv.sid);
    this.lastJoinedSession = {
      sid: inv.sid,
      masterId: inv.masterId,
      masterName: inv.masterName,
      masterPlatform: inv.masterPlatform,
      masterAddr: inv.masterAddr,
      at: Date.now(),
    };
    this.slaveSession = {
      sid: inv.sid,
      sessionHash: this.sessionHash,
      masterId: inv.masterId,
      masterName: inv.masterName,
      masterPlatform: inv.masterPlatform,
      masterAddr: inv.masterAddr,
      masterHttpPort: inv.httpPort,
      role: inv.role,
      x: inv.x,
      y: inv.y,
      gain: inv.gain,
      delayMs: inv.delayMs,
      preset: inv.preset,
      clockOffsetMs: 0,
      rttMs: 0,
      playing: inv.playing,
      song: inv.song,
      audioUrl: inv.audioUrl,
      posMs: inv.posMs,
      posAtMasterMs: inv.posAtMasterMs,
      lyricLine: '',
      lyricNext: '',
      lyricTrans: '',
      modeKind: inv.modeKind,
      syncState: 'checking',
      syncText: '正在加入声场并深度自检…',
      nodes: inv.nodes.slice(),
      lastMasterAt: Date.now(),
    };
    this.sendCtrl(inv.masterAddr, {
      t: 'accept',
      sid: inv.sid,
      slaveId: this.deviceIdFn(),
      slaveName: this.deviceNameFn(),
      slavePlatform: 'harmony',
      baseLatencyMs: inv.modeKind === 'url' ? HARMONY_URL_LATENCY_MS : Math.round(this.measuredPcmLatencyMs),
    });
    this.emitState(true);
  }

  private leaveSlaveInternal(notifyMaster: boolean, preserveReconnect: boolean = false): void {
    this.clearSlavePendingPcmBarrier();
    this.slaveBarrierHold = false;
    if (!preserveReconnect) {
      this.lastJoinedSession = null;
    }
    const sl = this.slaveSession;
    this.slaveSession = null;
    if (this.mode === 'slave') {
      this.mode = 'idle';
      this.sessionId = '';
      this.sessionHash = 0;
      this.syncState = 'idle';
      this.syncText = '';
    }
    if (preserveReconnect && sl) {
      this.lastJoinedSession = {
        sid: sl.sid,
        masterId: sl.masterId,
        masterName: sl.masterName,
        masterPlatform: sl.masterPlatform,
        masterAddr: sl.masterAddr,
        at: Date.now(),
      };
    }
    this.stopSlaveRenderer().catch(() => {});
    this.stopUrlPlayer().catch(() => {});
    if (notifyMaster && sl) {
      this.sendCtrl(sl.masterAddr, { t: 'leave', sid: sl.sid, senderId: this.deviceIdFn() });
    }
  }

  private broadcastStateToAllSlaves(): void {
    if (this.mode !== 'master' || this.slaves.size === 0) return;
    const nodes = this.serializeLeaderNodes();
    this.slaves.forEach((s: SlaveRecord) => {
      if (s.status === 'connected') this.sendStateToSlave(s, nodes);
    });
  }

  private sendStateToSlave(s: SlaveRecord, precomputedNodes?: WireNodeObj[]): void {
    if (this.mode !== 'master' || !s.address) return;
    const maxR = this.maxNodeRadius();
    const w = resolveSpatialWeights(s.role, s.x, s.y, maxR);
    this.sendCtrl(s.address, {
      t: 'state',
      sid: this.sessionId,
      leaderId: this.deviceIdFn(),
      masterId: this.deviceIdFn(),
      masterName: this.deviceNameFn(),
      masterPlatform: 'harmony',
      httpPort: this.httpPortFn(),
      modeKind: 'url',
      syncState: this.syncState,
      syncText: this.syncText,
      barrierId: this.barrierId,
      playing: this.meta.playing,
      role: s.role,
      x: s.x,
      y: s.y,
      gain: s.gain,
      delayMs: Math.round((s.delayMs + w.autoHaasDelayMs) * 10) / 10,
      clockOffsetMs: Math.round(s.clockOffsetMs * 100) / 100,
      rttMs: Math.round(s.rttMs * 10) / 10,
      preset: this.activePreset,
      song: songToWire(this.meta.song),
      audioUrl: this.meta.audioUrl,
      posMs: Math.round(this.meta.posMs),
      posAtMasterMs: this.metaPosAtMasterMs > 0 ? this.metaPosAtMasterMs : Date.now(),
      lyricLine: this.meta.lyricLine,
      lyricNext: this.meta.lyricNext,
      lyricTrans: this.meta.lyricTrans,
      nodes: precomputedNodes ?? this.serializeLeaderNodes(),
    });
  }

  private sendSyncUrlToSlave(s: SlaveRecord, isHeartbeat: boolean = false): void {
    if (this.mode !== 'master' || !s.address || !this.meta.audioUrl) return;
    const now = Date.now();
    const livePosMs = (this.meta.playing && this.metaPosAtMasterMs > 0)
      ? Math.max(0, Math.round(this.meta.posMs + Math.max(0, now - this.metaPosAtMasterMs)))
      : Math.max(0, Math.round(this.meta.posMs));
    this.sendCtrl(s.address, {
      t: 'sync-url',
      sid: this.sessionId,
      url: this.meta.audioUrl,
      playing: this.meta.playing,
      posMs: livePosMs,
      playAtMasterMs: now,
      clockOffsetMs: Math.round(s.clockOffsetMs * 100) / 100,
      isHeartbeat,
      song: songToWire(this.meta.song),
    });
  }

  private sendPingBurst(s: SlaveRecord, count: number, intervalMs: number = 32, warmupCount: number = 2): void {
    for (let i = 0; i < count; i++) {
      setTimeout(() => {
        if (this.mode !== 'master' || !this.slaves.has(s.id)) return;
        this.sendCtrl(s.address, {
          t: 'ping',
          sid: this.sessionId,
          seq: ++this.pingSeq,
          t1: Date.now(),
          warmup: i < warmupCount,
          barrierId: this.activeBarrier ? this.activeBarrier.id : 0,
        });
      }, i * intervalMs);
    }
  }

  private onTick(): void {
    this.tickCount++;
    const now = Date.now();
    if (this.pendingInvite && now - this.pendingInvite.createdAt > 45000) {
      this.pendingInvite = null;
      this.emitState(true);
    }
    if (this.mode === 'master') {
      if (this.tickCount % 4 === 0) {
        let changed = false;
        this.slaves.forEach((s: SlaveRecord) => {
          const online = this.devicesFn().find((d: LanDevice) => d.id === s.id);
          if (online && online.address) {
            s.address = online.address;
            if (online.name) s.name = online.name;
          }
          if (s.status === 'connected' && now - s.lastSeen > 12000) {
            s.status = 'reconnecting';
            changed = true;
          }
          if (s.address) {
            this.sendCtrl(s.address, { t: 'ping', sid: this.sessionId, seq: ++this.pingSeq, t1: now });
          }
          if ((s.status === 'reconnecting' || s.status === 'inviting') && s.address && now - s.lastReinviteAt >= 2400) {
            this.sendInviteToSlave(s, s.wasConnected);
          }
        });
        if (changed) this.emitState(true);
      }
      if (this.tickCount % 3 === 0) {
        this.broadcastStateToAllSlaves();
      }
      if (this.tickCount % 6 === 0 && this.activeBarrier === null && this.meta.playing && this.meta.audioUrl.length > 0) {
        this.slaves.forEach((s: SlaveRecord) => {
          if (s.status === 'connected') this.sendSyncUrlToSlave(s, true);
        });
      }
    } else if (this.mode === 'slave' && this.slaveSession) {
      const sl = this.slaveSession;
      if (now - sl.lastMasterAt > 15000) {
        // Remember session so returning device seamlessly auto-rejoins!
        this.leaveSlaveInternal(false, true);
        this.emitState(true);
      } else if (this.tickCount % 6 === 0) {
        this.sendCtrl(sl.masterAddr, {
          t: 'report',
          sid: sl.sid,
          slaveId: this.deviceIdFn(),
          localGain: sl.gain,
          outputLatencyMs: sl.modeKind === 'url' ? HARMONY_URL_LATENCY_MS : Math.round(this.measuredPcmLatencyMs),
        });
      }
      if (sl.modeKind === 'url' && this.urlCommitTimer < 0) {
        this.syncUrlDriftTick();
      }
    } else if (this.mode === 'idle' && this.lastJoinedSession && this.tickCount % 8 === 0) {
      this.sendRejoinProbe(false);
    }
  }

  private handleMessage(info: socket.SocketMessageInfo): void {
    const raw: ArrayBuffer = info.message;
    if (!raw || raw.byteLength < 6) return;
    const remoteAddr = (info.remoteInfo?.address || '').replace(/^::ffff:/, '');
    const bytes = new Uint8Array(raw);
    if (bytes[0] === 0x4C && bytes[1] === 0x58 && bytes[2] === 0x53 && bytes[3] === 0x46) {
      const str = decodeCtrlPacket(raw);
      if (!str) return;
      try {
        const msg = JSON.parse(str) as CtrlMessage;
        this.handleCtrl(msg, remoteAddr);
      } catch (_) {}
      return;
    }
    if (bytes[0] === 0x4C && bytes[1] === 0x58 && bytes[2] === 0x50 && bytes[3] === 0x41) {
      if (this.mode !== 'slave' || !this.slaveSession) return;
      const pkt: DecodedPcmPacket | null = decodePcmPacket(raw);
      if (!pkt || pkt.sessionHash !== this.slaveSession.sessionHash) return;
      this.slaveSession.lastMasterAt = Date.now();
      this.slaveSession.modeKind = 'pcm';
      // Intercept silent 48kHz quadrature audio-quality probe packets (NEVER played to speakers!)
      if ((pkt.flags & PCM_FLAG_PROBE) !== 0) {
        const sb = this.slavePendingPcmBarrier;
        if (sb && !sb.sent) {
          const check: ProbeCheckResult = verifyProbePcmInt16(pkt.pcm, pkt.sampleRate, pkt.channels, pkt.seq);
          if (check.ok) {
            sb.probePassed += 1;
            if (check.snrDb < sb.minSnrDb) sb.minSnrDb = check.snrDb;
            this.trySendSlavePcmBarrierReady();
          }
        }
        return;
      }
      this.stopUrlPlayer().catch(() => {});
      this.feedSlavePcm(pkt);
    }
  }

  private handleRemoteCmd(msg: CtrlMessage): void {
    if (this.mode !== 'master' || msg.sid !== this.sessionId) return;
    const action = msg.action || '';
    if (action === 'update-node' && msg.targetId && msg.patch) {
      const p = msg.patch;
      this.updateNode(msg.targetId, {
        x: p.x,
        y: p.y,
        role: p.role,
        gain: p.gain,
        delayMs: p.delayMs,
        dragging: Boolean(msg.dragging),
      });
    } else if (action === 'apply-preset' && msg.presetId) {
      this.applyPreset(msg.presetId);
    } else if (action === 'invite' && msg.deviceId) {
      this.inviteDevice(msg.deviceId, undefined, msg.address, msg.name, msg.platform);
    } else if (action === 'remove' && msg.targetId) {
      this.removeDevice(msg.targetId);
    } else if (action === 'dissolve') {
      this.dissolve();
    } else if (action === 'chime' && msg.targetId) {
      this.triggerChime(msg.targetId, msg.kind || 'locate', msg.leadMs ?? 160);
    } else if (action === 'recheck') {
      this.triggerLightAlign(msg.reason || 'manual');
    } else if (action === 'playback') {
      this.onRemoteCmdCb?.('playback', msg.op || 'toggle', msg.posMs ?? 0, null);
    } else if (action === 'play-song') {
      const s = wireToSong(msg.song);
      if (s) this.onRemoteCmdCb?.('play-song', '', 0, s);
    }
  }

  private handleCtrl(msg: CtrlMessage, remoteAddr: string): void {
    if (!msg || !msg.t) return;
    const now = Date.now();
    if (msg.t === 'ping') {
      this.sendCtrl(remoteAddr, {
        t: 'pong',
        sid: msg.sid || '',
        seq: msg.seq || 0,
        t1: msg.t1 || 0,
        t2: now,
        t3: Date.now(),
        warmup: Boolean(msg.warmup),
        barrierId: msg.barrierId ?? 0,
        slaveId: this.deviceIdFn(),
      });
      if (this.mode === 'slave' && this.slaveSession && this.slaveSession.sid === msg.sid) {
        this.slaveSession.lastMasterAt = now;
      }
      return;
    }
    if (msg.t === 'pong' && this.mode === 'master' && msg.sid === this.sessionId) {
      let target: SlaveRecord | undefined = msg.slaveId ? this.slaves.get(msg.slaveId) : undefined;
      if (!target) {
        this.slaves.forEach((s: SlaveRecord) => {
          if (!target && s.address === remoteAddr) target = s;
        });
      }
      if (!target) return;
      target.lastSeen = now;
      if (remoteAddr) target.address = remoteAddr;
      if ((target.status === 'reconnecting' || target.status === 'inviting') && now - target.lastReinviteAt >= 1200) {
        this.sendInviteToSlave(target, target.wasConnected);
      }
      if (msg.warmup) return;

      const t4 = now;
      const t1 = msg.t1 || 0;
      const t2 = msg.t2 || 0;
      const t3 = msg.t3 || 0;
      const rtt = Math.max(0, (t4 - t1) - (t3 - t2));
      const offset = ((t2 - t1) + (t3 - t4)) / 2;

      const ab = this.activeBarrier;
      if (ab && ((msg.barrierId ?? 0) === ab.id || (msg.barrierId ?? 0) === 0)) {
        target.barrierSamples.push({ rtt, offset });
        if (target.barrierSamples.length > 20) target.barrierSamples.shift();
        let minRtt = 999999;
        for (const sp of target.barrierSamples) if (sp.rtt < minRtt) minRtt = sp.rtt;
        const valid: ClockSample[] = target.barrierSamples.filter((sp: ClockSample) => sp.rtt <= minRtt * 1.45 + 6.0);
        const byRtt = valid.slice().sort((a: ClockSample, b: ClockSample) => a.rtt - b.rtt).slice(0, Math.min(5, valid.length));
        if (byRtt.length > 0) {
          const byOff = byRtt.slice().sort((a: ClockSample, b: ClockSample) => a.offset - b.offset);
          const trimmed = byOff.length >= 3 ? byOff.slice(1, byOff.length - 1) : byOff;
          let sumOff = 0;
          for (const sp of trimmed) sumOff += sp.offset;
          const medianOff = sumOff / trimmed.length;
          const spreadMs = byOff[byOff.length - 1].offset - byOff[0].offset;
          target.rttMs = byRtt[0].rtt;
          target.clockOffsetMs = medianOff;
          target.barrierSpreadMs = spreadMs;
          target.barrierLatencyOk = valid.length >= 4 && spreadMs <= BARRIER_SPREAD_LIMIT_MS;
          target.samples = byRtt.slice();
          this.evaluateBarrierProgress(ab.id);
        }
        return;
      }

      target.samples.push({ rtt, offset });
      if (target.samples.length > 10) target.samples.shift();
      const sorted = target.samples.slice().sort((a: ClockSample, b: ClockSample) => a.rtt - b.rtt);
      const topN = sorted.slice(0, Math.min(4, sorted.length));
      const byOff = topN.slice().sort((a: ClockSample, b: ClockSample) => a.offset - b.offset);
      const trimmed = byOff.length >= 3 ? byOff.slice(1, byOff.length - 1) : byOff;
      let sumOff = 0;
      for (const sp of trimmed) sumOff += sp.offset;
      const bestOff = sumOff / trimmed.length;
      const bestRtt = topN[0].rtt;
      target.rttMs = target.rttMs > 0 ? (target.rttMs * 0.65 + bestRtt * 0.35) : bestRtt;
      target.clockOffsetMs = target.samples.length <= 3 ? bestOff : (target.clockOffsetMs * 0.78 + bestOff * 0.22);
      return;
    }
    if (msg.t === 'rejoin' && this.mode === 'master') {
      const devId = msg.slaveId || '';
      if (!devId) return;
      const existing = this.slaves.get(devId);
      const trusted = this.verifyTrustFn(devId, msg.trustToken || '');
      if (!existing && !trusted) return;
      if (existing) {
        if (remoteAddr) existing.address = remoteAddr;
        if (msg.slaveName) existing.name = msg.slaveName;
        if (msg.slavePlatform) existing.platform = msg.slavePlatform;
        if (msg.baseLatencyMs !== undefined && msg.baseLatencyMs > 0) {
          existing.outputLatencyMs = clampNum(msg.baseLatencyMs, 15, 260);
        }
        existing.lastSeen = now;
        existing.wasConnected = true;
        this.sendInviteToSlave(existing, true);
        this.emitState(true);
      } else if (msg.sid === this.sessionId && remoteAddr) {
        this.inviteDevice(devId, undefined, remoteAddr, msg.slaveName || 'LxMine 设备', msg.slavePlatform || 'unknown');
      }
      return;
    }
    if (msg.t === 'cmd') {
      this.handleRemoteCmd(msg);
      return;
    }
    if (msg.t === 'invite') {
      const masterId = msg.masterId || '';
      if (!masterId || masterId === this.deviceIdFn()) return;
      const sid = msg.sid || '';
      if (this.mode === 'slave' && this.slaveSession && this.slaveSession.sid === sid) {
        this.slaveSession.masterAddr = remoteAddr;
        this.slaveSession.lastMasterAt = now;
        const parsedNodes = parseWireNodes(msg.nodes);
        if (parsedNodes.length > 0) this.slaveSession.nodes = parsedNodes;
        this.sendCtrl(remoteAddr, {
          t: 'accept',
          sid,
          slaveId: this.deviceIdFn(),
          slaveName: this.deviceNameFn(),
          slavePlatform: 'harmony',
          baseLatencyMs: this.slaveSession.modeKind === 'url' ? HARMONY_URL_LATENCY_MS : Math.round(this.measuredPcmLatencyMs),
        });
        this.emitState(true);
        return;
      }
      const inv: PendingInviteInternal = {
        sid,
        masterId,
        masterName: msg.masterName || 'LxMine 设备',
        masterPlatform: msg.masterPlatform || 'unknown',
        masterAddr: remoteAddr,
        httpPort: msg.httpPort ?? 0,
        role: (msg.role && SOUNDFIELD_ROLES.includes(msg.role)) ? msg.role : 'auto',
        x: msg.x ?? 0,
        y: msg.y ?? 0,
        gain: clampNum(msg.gain ?? 1.0, 0, 1.5),
        delayMs: clampNum(msg.delayMs ?? 0, -180, 180),
        preset: msg.preset || 'auto',
        sampleRate: msg.sampleRate || DEFAULT_SAMPLE_RATE,
        channels: msg.channels || 2,
        playing: Boolean(msg.playing),
        posMs: msg.posMs ?? 0,
        posAtMasterMs: msg.posAtMasterMs ?? now,
        audioUrl: msg.audioUrl || '',
        song: wireToSong(msg.song),
        modeKind: msg.modeKind || 'pcm',
        nodes: parseWireNodes(msg.nodes),
        createdAt: now,
      };
      const trusted = this.verifyTrustFn(masterId, msg.trustToken || '');
      const last = this.lastJoinedSession;
      const sameRecent = last !== null &&
        (last.sid === sid || (Boolean(msg.reconnect) && last.masterId === masterId && (now - last.at) < LAST_SESSION_TTL_MS));
      if (trusted || sameRecent) {
        this.acceptAsSlave(inv);
      } else {
        this.pendingInvite = inv;
        this.emitState(true);
      }
      return;
    }
    if (msg.t === 'accept' && this.mode === 'master' && msg.sid === this.sessionId) {
      const s = msg.slaveId ? this.slaves.get(msg.slaveId) : undefined;
      if (!s) return;
      const wasAlreadyConnected = s.status === 'connected';
      s.status = 'connected';
      s.wasConnected = true;
      s.lastSeen = now;
      if (remoteAddr) s.address = remoteAddr;
      if (msg.slaveName) s.name = msg.slaveName;
      if (msg.slavePlatform) s.platform = msg.slavePlatform;
      if (msg.baseLatencyMs !== undefined && msg.baseLatencyMs > 0) {
        s.outputLatencyMs = clampNum(msg.baseLatencyMs, 15, 240);
      }
      this.broadcastStateToAllSlaves();
      if (!wasAlreadyConnected) {
        this.triggerSyncBarrier('topology');
      }
      return;
    }
    if (msg.t === 'reject' && this.mode === 'master' && msg.sid === this.sessionId) {
      if (msg.slaveId) this.slaves.delete(msg.slaveId);
      if (this.slaves.size === 0) this.dissolve();
      else {
        this.broadcastStateToAllSlaves();
        this.emitState(true);
      }
      return;
    }
    if (msg.t === 'leave') {
      if (this.mode === 'master' && msg.sid === this.sessionId) {
        if (msg.senderId) this.slaves.delete(msg.senderId);
        if (this.slaves.size === 0) this.dissolve();
        else {
          this.broadcastStateToAllSlaves();
          this.triggerSyncBarrier('topology');
        }
      } else if (this.mode === 'slave' && this.slaveSession && this.slaveSession.sid === msg.sid) {
        this.leaveSlaveInternal(false);
        this.emitState(true);
      }
      return;
    }
    if (msg.t === 'barrier-prepare' && this.mode === 'slave' && this.slaveSession && msg.sid === this.slaveSession.sid) {
      const sl = this.slaveSession;
      sl.lastMasterAt = now;
      const bid = msg.barrierId ?? 0;
      const modeKind = msg.modeKind || sl.modeKind || 'pcm';
      const targetPosMs = Math.max(0, Math.round(msg.targetPosMs ?? 0));
      const url = msg.url || sl.audioUrl || '';
      sl.modeKind = modeKind;
      sl.syncState = 'checking';
      sl.syncText = '智能自检对齐中…';
      if (msg.preset) sl.preset = msg.preset;
      const parsed = parseWireNodes(msg.nodes);
      if (parsed.length > 0) {
        sl.nodes = parsed;
        const me = parsed.find((n: PeerMirrorNode) => n.id === this.deviceIdFn());
        if (me) {
          sl.x = me.x; sl.y = me.y; sl.role = me.role; sl.gain = me.gain; sl.delayMs = me.delayMs;
        }
      }
      const parsedSong = wireToSong(msg.song);
      if (parsedSong) sl.song = parsedSong;
      if (url) sl.audioUrl = url;
      sl.posMs = targetPosMs;
      sl.playing = false;
      this.emitState(true);

      if (modeKind === 'url' && url) {
        this.prepareSlaveUrlForBarrier(sl, bid, url, targetPosMs).catch(() => {});
      } else {
        // PCM mode: cleanly hold & flush audio output, warm up 48kHz AudioRenderer, wait for >=4 verified 48kHz probes!
        this.clearSlavePendingPcmBarrier();
        this.slaveBarrierHold = true;
        this.resetSlavePcmRing();
        this.slaveBarrierAcceptAfterMs = Date.now() + 200;
        const fallbackTimer = setTimeout(() => {
          const sb = this.slavePendingPcmBarrier;
          if (!sb || sb.id !== bid || sb.sent || this.mode !== 'slave' || !this.slaveSession) return;
          sb.sent = true;
          this.sendCtrl(this.slaveSession.masterAddr, {
            t: 'barrier-ready',
            sid: this.slaveSession.sid,
            barrierId: bid,
            deviceId: this.deviceIdFn(),
            ready: true,
            audioOk: sb.rendererReady && sb.probePassed >= 2,
            probePassed: sb.probePassed,
            minSnrDb: sb.minSnrDb < 90 ? Math.round(sb.minSnrDb * 10) / 10 : 0,
            modeKind: 'pcm',
            outputLatencyMs: Math.round(this.measuredPcmLatencyMs),
          });
        }, 980);
        this.slavePendingPcmBarrier = {
          id: bid,
          rendererReady: this.renderer !== null && this.rendererRate === DEFAULT_SAMPLE_RATE,
          probePassed: 0,
          minSnrDb: 99,
          sent: false,
          timer: fallbackTimer,
        };
        this.ensureSlaveRenderer(DEFAULT_SAMPLE_RATE).then(() => {
          const sb = this.slavePendingPcmBarrier;
          if (sb && sb.id === bid) {
            sb.rendererReady = true;
            this.trySendSlavePcmBarrierReady();
          }
        }).catch(() => {});
      }
      return;
    }
    if (msg.t === 'barrier-ready' && this.mode === 'master' && msg.sid === this.sessionId) {
      const b = this.activeBarrier;
      if (!b || (msg.barrierId ?? -1) !== b.id) return;
      const devId = msg.deviceId || '';
      if (devId) {
        b.readyIds.add(devId);
        if (msg.audioOk !== false) b.audioOkIds.add(devId);
        if (msg.outputLatencyMs !== undefined && msg.outputLatencyMs > 0) {
          const lat = clampNum(msg.outputLatencyMs, 15, 260);
          b.latencies.set(devId, lat);
          const rec = this.slaves.get(devId);
          if (rec) rec.outputLatencyMs = lat;
        }
      }
      this.evaluateBarrierProgress(b.id);
      return;
    }
    if (msg.t === 'barrier-commit' && this.mode === 'slave' && this.slaveSession && msg.sid === this.slaveSession.sid) {
      this.clearSlavePendingPcmBarrier();
      const sl = this.slaveSession;
      sl.lastMasterAt = now;
      if (msg.clockOffsetMs !== undefined) sl.clockOffsetMs = msg.clockOffsetMs;
      if (msg.delayMs !== undefined) sl.delayMs = msg.delayMs;
      const wantPlaying = Boolean(msg.wantPlaying);
      const targetPosMs = Math.max(0, Math.round(msg.targetPosMs ?? 0));
      const startAtMasterMs = msg.startAtMasterMs ?? now;
      const maxLat = msg.maxOutputLatencyMs ?? HARMONY_URL_LATENCY_MS;
      const modeKind = msg.modeKind || sl.modeKind || 'pcm';

      sl.syncState = 'synced';
      sl.syncText = '音质与延迟自检通过 · 已同步';
      sl.playing = wantPlaying;
      sl.posMs = targetPosMs;
      sl.posAtMasterMs = Math.round(startAtMasterMs);
      this.emitState(true);

      if (modeKind === 'url') {
        this.slaveBarrierHold = false;
        this.stopSlaveRenderer().catch(() => {});
        this.commitSlaveUrlBarrier(wantPlaying, targetPosMs, startAtMasterMs, sl.clockOffsetMs, sl.delayMs, maxLat);
      } else {
        this.resetSlavePcmRing();
        this.slaveBarrierHold = false;
        this.slaveBarrierAcceptAfterMs = startAtMasterMs + sl.clockOffsetMs - 60;
      }
      return;
    }
    if (msg.t === 'state' && this.mode === 'slave' && this.slaveSession && msg.sid === this.slaveSession.sid) {
      const sl = this.slaveSession;
      sl.lastMasterAt = now;
      if (msg.playing !== undefined) sl.playing = Boolean(msg.playing);
      if (msg.httpPort !== undefined && msg.httpPort > 0) sl.masterHttpPort = msg.httpPort;
      if (msg.role && SOUNDFIELD_ROLES.includes(msg.role)) sl.role = msg.role;
      if (msg.x !== undefined) sl.x = msg.x;
      if (msg.y !== undefined) sl.y = msg.y;
      if (msg.gain !== undefined) sl.gain = clampNum(msg.gain, 0, 1.5);
      if (msg.delayMs !== undefined) sl.delayMs = msg.delayMs;
      if (msg.clockOffsetMs !== undefined) sl.clockOffsetMs = msg.clockOffsetMs;
      if (msg.rttMs !== undefined) sl.rttMs = msg.rttMs;
      if (msg.preset) sl.preset = msg.preset;
      if (msg.modeKind) sl.modeKind = msg.modeKind;
      if (msg.syncState) sl.syncState = msg.syncState;
      if (msg.syncText !== undefined) sl.syncText = msg.syncText;
      const parsedNodes = parseWireNodes(msg.nodes);
      if (parsedNodes.length > 0) sl.nodes = parsedNodes;
      const parsedSong = wireToSong(msg.song);
      if (parsedSong) sl.song = parsedSong;
      if (msg.audioUrl) sl.audioUrl = msg.audioUrl;
      if (msg.posMs !== undefined) sl.posMs = msg.posMs;
      if (msg.posAtMasterMs !== undefined) sl.posAtMasterMs = msg.posAtMasterMs;
      if (msg.lyricLine !== undefined) sl.lyricLine = msg.lyricLine;
      if (msg.lyricNext !== undefined) sl.lyricNext = msg.lyricNext;
      if (msg.lyricTrans !== undefined) sl.lyricTrans = msg.lyricTrans;
      this.emitState(false);
      return;
    }
    if (msg.t === 'sync-url' && this.mode === 'slave' && this.slaveSession && msg.sid === this.slaveSession.sid) {
      const sl = this.slaveSession;
      sl.lastMasterAt = now;
      sl.modeKind = 'url';
      this.stopSlaveRenderer().catch(() => {});
      if (msg.clockOffsetMs !== undefined) sl.clockOffsetMs = msg.clockOffsetMs;
      const parsedSong = wireToSong(msg.song);
      if (parsedSong) sl.song = parsedSong;
      sl.playing = Boolean(msg.playing);
      if (msg.posMs !== undefined) sl.posMs = msg.posMs;
      if (msg.playAtMasterMs !== undefined) sl.posAtMasterMs = Math.round(msg.playAtMasterMs);
      this.handleSlaveSyncUrl(
        msg.url || '',
        Boolean(msg.playing),
        msg.posMs || 0,
        msg.playAtMasterMs || now,
        sl.clockOffsetMs,
        sl.delayMs,
        sl.gain,
        Boolean(msg.isHeartbeat),
      ).catch(() => {});
      this.emitState(false);
      return;
    }
    if (msg.t === 'chime' && this.mode === 'slave' && this.slaveSession && msg.sid === this.slaveSession.sid) {
      const sl = this.slaveSession;
      sl.lastMasterAt = now;
      const offset = msg.clockOffsetMs !== undefined ? msg.clockOffsetMs : sl.clockOffsetMs;
      const targetLocal = (msg.playAtMasterMs || now) + offset;
      const waitMs = clampNum(targetLocal - Date.now(), 0, 1200);
      this.playLocalChime(msg.kind || 'locate', waitMs).catch(() => {});
      return;
    }
    if (msg.t === 'report' && this.mode === 'master' && msg.sid === this.sessionId) {
      const s = msg.slaveId ? this.slaves.get(msg.slaveId) : undefined;
      if (s) {
        s.lastSeen = now;
        if (msg.outputLatencyMs !== undefined && msg.outputLatencyMs > 0) {
          s.outputLatencyMs = clampNum(msg.outputLatencyMs, 15, 260);
        }
      }
    }
  }

  private resetSlavePcmRing(): void {
    this.ringFlushGen += 1;
    this.ringPrimed = false;
    this.ringActiveDrain = false;
    this.ringStartTargetLocalMs = 0;
    this.ringTargetFillFrames = 0;
    this.ringPllRate = 1.0;
    this.pcmReorderMap.clear();
    this.pcmExpectedSeq = 0;
  }

  private async ensureSlaveRenderer(sampleRate: number): Promise<void> {
    const sr = sampleRate === 44100 ? 44100 : 48000;
    if (this.renderer && this.rendererRate === sr) return;
    await this.stopSlaveRenderer();
    const rateEnum = sr === 44100 ? audio.AudioSamplingRate.SAMPLE_RATE_44100 : audio.AudioSamplingRate.SAMPLE_RATE_48000;
    const opts: audio.AudioRendererOptions = {
      streamInfo: {
        samplingRate: rateEnum,
        channels: audio.AudioChannel.CHANNEL_2,
        sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
        encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW,
      },
      rendererInfo: {
        usage: audio.StreamUsage.STREAM_USAGE_MUSIC,
        rendererFlags: 0,
      },
    };
    const ren = await audio.createAudioRenderer(opts);
    this.renderer = ren;
    this.rendererRate = sr;
    this.rendererFramesWritten = 0;
    try {
      const bufBytes = ren.getBufferSizeSync();
      if (bufBytes > 0) {
        const bufMs = (bufBytes / (sr * 4)) * 1000;
        this.measuredPcmLatencyMs = clampNum(Math.round(bufMs * 3.2 + 30), 78, 150);
      }
    } catch (_) {}
    this.ringL.fill(0);
    this.ringR.fill(0);
    this.ringRead = 0;
    this.ringReadFrac = 0;
    this.ringWrite = 0;
    this.ringLocalFlushGen = this.ringFlushGen;
    this.lastOutL = 0;
    this.lastOutR = 0;
    this.resetSlavePcmRing();
    this.pcmSmoothedGain = this.slaveSession ? clampNum(this.slaveSession.gain, 0, 1.5) : 1.0;

    let tsCounter = 0;

    // STRICT SPSC Consumer: ONLY writeData mutates ringRead & ringReadFrac, using smooth fractional
    // linear-interpolation PLL + live AudioTimestampInfo hardware latency feedback!
    ren.on('writeData', (buf: ArrayBuffer): audio.AudioDataCallbackResult => {
      const out = new Int16Array(buf);
      const outFrames = Math.floor(out.length / 2);
      this.rendererFramesWritten += outFrames;

      if (this.ringLocalFlushGen !== this.ringFlushGen) {
        this.ringLocalFlushGen = this.ringFlushGen;
        this.ringRead = this.ringWrite;
        this.ringReadFrac = 0;
        this.ringPllRate = 1.0;
      }

      if (this.slaveBarrierHold || !this.ringPrimed) {
        for (let i = 0; i < outFrames; i++) {
          this.lastOutL = Math.trunc(this.lastOutL * 0.94);
          this.lastOutR = Math.trunc(this.lastOutR * 0.94);
          out[i * 2] = this.lastOutL;
          out[i * 2 + 1] = this.lastOutR;
        }
        return audio.AudioDataCallbackResult.VALID;
      }

      let startOffset = 0;
      if (!this.ringActiveDrain) {
        const waitMs = this.ringStartTargetLocalMs - Date.now();
        const outDurMs = (outFrames * 1000) / sr;
        if (waitMs >= outDurMs) {
          for (let i = 0; i < outFrames; i++) {
            this.lastOutL = Math.trunc(this.lastOutL * 0.94);
            this.lastOutR = Math.trunc(this.lastOutR * 0.94);
            out[i * 2] = this.lastOutL;
            out[i * 2 + 1] = this.lastOutR;
          }
          return audio.AudioDataCallbackResult.VALID;
        }
        if (waitMs > 0.5) {
          startOffset = Math.min(outFrames - 1, Math.max(0, Math.round((waitMs * sr) / 1000)));
          for (let i = 0; i < startOffset; i++) {
            this.lastOutL = Math.trunc(this.lastOutL * 0.94);
            this.lastOutR = Math.trunc(this.lastOutR * 0.94);
            out[i * 2] = this.lastOutL;
            out[i * 2 + 1] = this.lastOutR;
          }
        }
        this.ringActiveDrain = true;
      }

      // Periodically read exact HarmonyOS HAL/DAC output queue depth via AudioTimestampInfoSync
      if (++tsCounter >= 10) {
        tsCounter = 0;
        try {
          const ts: audio.AudioTimestampInfo = ren.getAudioTimestampInfoSync();
          if (ts && ts.framePos > 0 && this.rendererFramesWritten > ts.framePos) {
            const queuedFrames = this.rendererFramesWritten - ts.framePos;
            const latMs = (queuedFrames * 1000) / sr;
            if (latMs >= 20 && latMs <= 280) {
              this.measuredPcmLatencyMs = this.measuredPcmLatencyMs * 0.78 + latMs * 0.22;
              const nowMs = Date.now();
              if (Math.abs(this.measuredPcmLatencyMs - this.lastReportedPcmLatencyMs) >= 4 && nowMs - this.lastLatencyReportAt >= 600) {
                this.lastReportedPcmLatencyMs = this.measuredPcmLatencyMs;
                this.lastLatencyReportAt = nowMs;
                const slNow = this.slaveSession;
                if (slNow && slNow.masterAddr) {
                  this.sendCtrl(slNow.masterAddr, {
                    t: 'report',
                    sid: slNow.sid,
                    slaveId: this.deviceIdFn(),
                    localGain: slNow.gain,
                    outputLatencyMs: Math.round(this.measuredPcmLatencyMs),
                  });
                }
              }
            }
          }
        } catch (_) {}
      }

      let avail = (this.ringWrite - this.ringRead) & RING_MASK;
      const target = clampNum(this.ringTargetFillFrames > 0 ? this.ringTargetFillFrames : 2400, 960, 14400);

      if (avail > target + 1440) {
        // Lagging behind (>30ms): consumer-owned forward catch-up (never backward!)
        const skip = Math.min(avail - Math.round(target), avail - 640);
        if (skip > 0) {
          this.ringRead = (this.ringRead + skip) & RING_MASK;
          this.ringReadFrac = 0;
          avail = (this.ringWrite - this.ringRead) & RING_MASK;
        }
      } else if (avail < 96) {
        // Underrun: smoothly fade to silence & re-prime cleanly (no buzz/static!)
        this.ringPrimed = false;
        this.ringActiveDrain = false;
        for (let i = startOffset; i < outFrames; i++) {
          this.lastOutL = Math.trunc(this.lastOutL * 0.94);
          this.lastOutR = Math.trunc(this.lastOutR * 0.94);
          out[i * 2] = this.lastOutL;
          out[i * 2 + 1] = this.lastOutR;
        }
        return audio.AudioDataCallbackResult.VALID;
      }

      // Smooth inaudible fractional-sample PLL (±0.8% max rate shift for crisp acoustic lock)
      const err = avail - target;
      const desiredRate = clampNum(1.0 + err * 0.000018, 0.992, 1.008);
      this.ringPllRate += (desiredRate - this.ringPllRate) * 0.16;
      const step = this.ringPllRate;

      for (let i = startOffset; i < outFrames; i++) {
        const curAvail = (this.ringWrite - this.ringRead) & RING_MASK;
        if (curAvail >= 2) {
          const i0 = this.ringRead;
          const i1 = (this.ringRead + 1) & RING_MASK;
          const frac = this.ringReadFrac;
          const l = Math.round(this.ringL[i0] + (this.ringL[i1] - this.ringL[i0]) * frac);
          const r = Math.round(this.ringR[i0] + (this.ringR[i1] - this.ringR[i0]) * frac);
          this.lastOutL = l;
          this.lastOutR = r;
          out[i * 2] = l;
          out[i * 2 + 1] = r;
          this.ringReadFrac += step;
          const adv = Math.floor(this.ringReadFrac);
          if (adv > 0) {
            this.ringRead = (this.ringRead + adv) & RING_MASK;
            this.ringReadFrac -= adv;
          }
        } else {
          this.lastOutL = Math.trunc(this.lastOutL * 0.95);
          this.lastOutR = Math.trunc(this.lastOutR * 0.95);
          out[i * 2] = this.lastOutL;
          out[i * 2 + 1] = this.lastOutR;
        }
      }
      return audio.AudioDataCallbackResult.VALID;
    });
    await ren.start();
  }

  private async stopSlaveRenderer(): Promise<void> {
    const ren = this.renderer;
    this.renderer = null;
    this.rendererRate = 0;
    this.resetSlavePcmRing();
    if (ren) {
      try { ren.off('writeData'); } catch (_) {}
      try { await ren.stop(); } catch (_) {}
      try { await ren.release(); } catch (_) {}
    }
  }

  // STRICT SPSC Producer: ONLY writes ringL/ringR & ringWrite (NEVER touches ringRead!)
  private writeOrderedPcmPacket(pkt: DecodedPcmPacket, sr: number, targetGain: number): void {
    const sl = this.slaveSession;
    if (!sl || this.slaveBarrierHold) return;
    const now = Date.now();
    const targetLocal = pkt.playAtMasterMs + sl.clockOffsetMs - this.measuredPcmLatencyMs;
    if (this.slaveBarrierAcceptAfterMs > 0 && (pkt.playAtMasterMs + sl.clockOffsetMs) < this.slaveBarrierAcceptAfterMs - 25) return;
    const deltaMs = targetLocal - now;
    if (deltaMs < -140) return;

    const dv = new DataView(pkt.pcm.buffer, pkt.pcm.byteOffset, pkt.pcm.byteLength);
    const frameBytes = pkt.channels * 2;
    const frames = Math.floor(pkt.pcm.byteLength / frameBytes);
    if (frames <= 0) return;

    for (let i = 0; i < frames; i++) {
      const nextW = (this.ringWrite + 1) & RING_MASK;
      if (nextW === this.ringRead) break; // Drop overflow safely without mutating ringRead!
      this.pcmSmoothedGain += (targetGain - this.pcmSmoothedGain) * 0.0025;
      const g = this.pcmSmoothedGain;
      if (pkt.channels === 2) {
        this.ringL[this.ringWrite] = Math.round(clampNum(dv.getInt16(i * 4, true) * g, -32768, 32767));
        this.ringR[this.ringWrite] = Math.round(clampNum(dv.getInt16(i * 4 + 2, true) * g, -32768, 32767));
      } else {
        const m = Math.round(clampNum(dv.getInt16(i * 2, true) * g, -32768, 32767));
        this.ringL[this.ringWrite] = m;
        this.ringR[this.ringWrite] = m;
      }
      this.ringWrite = nextW;
    }

    const availFrames = (this.ringWrite - this.ringRead) & RING_MASK;
    const availMs = (availFrames * 1000) / sr;
    const chunkDurMs = (frames * 1000) / sr;
    const desiredFillMs = clampNum(Math.max(18, deltaMs) + chunkDurMs, 26, 290);
    const desiredFrames = (desiredFillMs * sr) / 1000;
    if (!this.ringPrimed || this.ringTargetFillFrames <= 0) {
      this.ringTargetFillFrames = desiredFrames;
    } else {
      this.ringTargetFillFrames += (desiredFrames - this.ringTargetFillFrames) * 0.14;
    }

    if (!this.ringPrimed) {
      this.ringStartTargetLocalMs = Math.max(now, targetLocal - Math.max(0, availMs - chunkDurMs));
      if (availFrames >= frames * 2) {
        this.ringPrimed = true;
      }
    }
  }

  private feedSlavePcm(pkt: DecodedPcmPacket): void {
    const sl = this.slaveSession;
    if (!sl || this.slaveBarrierHold) return;
    if ((pkt.flags & PCM_FLAG_PROBE) !== 0) return;
    const sr = pkt.sampleRate === 44100 ? 44100 : 48000;
    if (!this.renderer || this.rendererRate !== sr) {
      this.ensureSlaveRenderer(sr).catch(() => {});
      return;
    }

    // Reorder out-of-order Wi-Fi UDP packets cleanly by seq before feeding the ring buffer
    const seq = pkt.seq >>> 0;
    if (this.pcmExpectedSeq === 0 || seq > this.pcmExpectedSeq + 24 || (this.pcmExpectedSeq > 24 && seq < this.pcmExpectedSeq - 24)) {
      this.pcmReorderMap.clear();
      this.pcmExpectedSeq = seq;
    }
    if (seq < this.pcmExpectedSeq) return;
    this.pcmReorderMap.set(seq, pkt);

    const targetGain = clampNum(sl.gain, 0, 1.5);
    while (this.pcmReorderMap.has(this.pcmExpectedSeq)) {
      const nextPkt = this.pcmReorderMap.get(this.pcmExpectedSeq);
      this.pcmReorderMap.delete(this.pcmExpectedSeq);
      this.pcmExpectedSeq = (this.pcmExpectedSeq + 1) >>> 0;
      if (nextPkt) this.writeOrderedPcmPacket(nextPkt, sr, targetGain);
    }

    // If a single UDP packet was dropped on Wi-Fi, fast-forward once 4 newer packets arrive
    if (this.pcmReorderMap.size >= 4) {
      let minSeq = -1;
      this.pcmReorderMap.forEach((_v: DecodedPcmPacket, k: number) => {
        if (minSeq < 0 || k < minSeq) minSeq = k;
      });
      if (minSeq >= 0) {
        this.pcmExpectedSeq = minSeq;
        while (this.pcmReorderMap.has(this.pcmExpectedSeq)) {
          const nextPkt = this.pcmReorderMap.get(this.pcmExpectedSeq);
          this.pcmReorderMap.delete(this.pcmExpectedSeq);
          this.pcmExpectedSeq = (this.pcmExpectedSeq + 1) >>> 0;
          if (nextPkt) this.writeOrderedPcmPacket(nextPkt, sr, targetGain);
        }
      }
    }
  }

  private async prepareSlaveUrlForBarrier(sl: SlaveSessionInternal, bid: number, url: string, targetPosMs: number): Promise<void> {
    if (this.urlCommitTimer >= 0) { clearTimeout(this.urlCommitTimer); this.urlCommitTimer = -1; }
    this.urlLastPlaying = false;
    this.urlPendingBarrierId = bid;
    this.urlPendingTargetPosMs = targetPosMs;
    this.urlPendingBarrierSent = false;

    const sendReadyOnce = (seekMs: number): void => {
      if (this.urlPendingBarrierSent || this.urlPendingBarrierId !== bid) return;
      this.urlPendingBarrierSent = true;
      if (seekMs > 10 && seekMs < 350) this.urlSeekOverheadMs = Math.round(this.urlSeekOverheadMs * 0.5 + seekMs * 0.5);
      this.sendCtrl(sl.masterAddr, {
        t: 'barrier-ready',
        sid: sl.sid,
        barrierId: bid,
        deviceId: this.deviceIdFn(),
        ready: true,
        audioOk: this.urlReady,
        modeKind: 'url',
        outputLatencyMs: HARMONY_URL_LATENCY_MS,
        seekLatencyMs: seekMs,
      });
    };

    const t0 = Date.now();
    if (this.urlPlayer && this.urlCurrentSrc === url && this.urlReady) {
      const av = this.urlPlayer;
      if (av.state === 'playing') {
        try { await av.pause(); } catch (_) {}
      }
      try { av.setVolume(Math.min(1, clampNum(sl.gain, 0, 1.5))); } catch (_) {}
      if (Math.abs((av.currentTime || 0) - targetPosMs) > 40) {
        try { av.seek(targetPosMs, media.SeekMode.SEEK_CLOSEST); } catch (_) {}
        setTimeout(() => sendReadyOnce(Date.now() - t0), 120);
      } else {
        sendReadyOnce(Date.now() - t0);
      }
      return;
    }

    await this.stopUrlPlayer();
    const av = await media.createAVPlayer();
    this.urlPlayer = av;
    this.urlCurrentSrc = url;
    this.urlReady = false;
    av.on('seekDone', () => {
      sendReadyOnce(Date.now() - t0);
    });
    av.on('stateChange', (st: string) => {
      if (st === 'initialized') {
        av.prepare().catch(() => sendReadyOnce(Date.now() - t0));
      } else if (st === 'prepared') {
        this.urlReady = true;
        try { av.setVolume(Math.min(1, clampNum(sl.gain, 0, 1.5))); } catch (_) {}
        if (this.urlPendingTargetPosMs > 30) {
          try { av.seek(this.urlPendingTargetPosMs, media.SeekMode.SEEK_CLOSEST); } catch (_) { sendReadyOnce(Date.now() - t0); }
        } else {
          sendReadyOnce(Date.now() - t0);
        }
      }
    });
    av.on('error', () => sendReadyOnce(Date.now() - t0));
    av.url = url;
    setTimeout(() => sendReadyOnce(Date.now() - t0), 1850);
  }

  private commitSlaveUrlBarrier(
    wantPlaying: boolean,
    targetPosMs: number,
    startAtMasterMs: number,
    clockOffsetMs: number,
    delayMs: number,
    maxOutputLatencyMs: number,
  ): void {
    if (this.urlCommitTimer >= 0) { clearTimeout(this.urlCommitTimer); this.urlCommitTimer = -1; }
    this.urlLastPlaying = wantPlaying;
    this.urlLastPosMs = targetPosMs;
    this.urlLastPlayAtMaster = startAtMasterMs;
    this.urlLastClockOffset = clockOffsetMs;
    this.urlLastDelayMs = delayMs;
    this.urlMaxOutputLatencyMs = maxOutputLatencyMs;
    this.urlIsHeartbeat = false;

    if (!wantPlaying) {
      if (this.urlPlayer && this.urlPlayer.state === 'playing') {
        this.urlPlayer.pause().catch(() => {});
      }
      return;
    }
    const compMs = maxOutputLatencyMs - HARMONY_URL_LATENCY_MS;
    const localStartMs = startAtMasterMs + clockOffsetMs + compMs + delayMs;
    const waitMs = Math.max(0, Math.round(localStartMs - Date.now()));
    this.urlCommitTimer = setTimeout(() => {
      this.urlCommitTimer = -1;
      this.urlCommitGraceUntil = Date.now() + 1400;
      const av = this.urlPlayer;
      if (!av || !this.urlReady || !this.urlLastPlaying) return;
      if (av.state === 'prepared' || av.state === 'paused' || av.state === 'completed') {
        av.play().catch(() => {});
      }
    }, waitMs);
  }

  private async handleSlaveSyncUrl(
    url: string,
    playing: boolean,
    posMs: number,
    playAtMasterMs: number,
    clockOffsetMs: number,
    delayMs: number,
    gain: number,
    isHeartbeat: boolean = false,
  ): Promise<void> {
    if (!url) return;
    this.urlLastPlaying = playing;
    this.urlLastPosMs = posMs;
    this.urlLastPlayAtMaster = playAtMasterMs;
    this.urlLastClockOffset = clockOffsetMs;
    this.urlLastDelayMs = delayMs;
    this.urlIsHeartbeat = isHeartbeat;
    if (this.urlCurrentSrc !== url || !this.urlPlayer) {
      await this.stopUrlPlayer();
      const av = await media.createAVPlayer();
      this.urlPlayer = av;
      this.urlCurrentSrc = url;
      this.urlReady = false;
      av.on('stateChange', (st: string) => {
        if (st === 'initialized') {
          av.prepare().catch(() => {});
        } else if (st === 'prepared') {
          this.urlReady = true;
          try { av.setVolume(Math.min(1, clampNum(gain, 0, 1.5))); } catch (_) {}
          this.syncUrlDriftTick();
        }
      });
      av.url = url;
    } else if (this.urlReady) {
      try { this.urlPlayer.setVolume(Math.min(1, clampNum(gain, 0, 1.5))); } catch (_) {}
      this.syncUrlDriftTick();
    }
  }

  private syncUrlDriftTick(): void {
    const av = this.urlPlayer;
    if (!av || !this.urlReady) return;
    if (!this.urlLastPlaying) {
      if (av.state === 'playing') av.pause().catch(() => {});
      return;
    }
    const compMs = this.urlIsHeartbeat ? 0 : (this.urlMaxOutputLatencyMs - HARMONY_URL_LATENCY_MS);
    const targetWall = this.urlLastPlayAtMaster + this.urlLastClockOffset + compMs + this.urlLastDelayMs;
    const elapsed = Date.now() - targetWall;
    if (elapsed < 0) {
      if (av.state === 'playing') av.pause().catch(() => {});
      return;
    }
    const now = Date.now();
    const expectedMs = Math.max(0, Math.round(this.urlLastPosMs + elapsed));
    const diff = expectedMs - (av.currentTime || 0);
    // Avoid seek-stutter loops: give 1.5s post-commit settle & >= 2.5s cooldown & 220ms tolerance
    if (now >= this.urlCommitGraceUntil && (now - this.urlLastSeekAt) >= 2500 && Math.abs(diff) > 220) {
      this.urlLastSeekAt = now;
      try { av.seek(Math.max(0, expectedMs + this.urlSeekOverheadMs), media.SeekMode.SEEK_CLOSEST); } catch (_) {}
    }
    if (av.state === 'prepared' || av.state === 'paused' || av.state === 'completed') {
      av.play().catch(() => {});
    }
  }

  private async stopUrlPlayer(): Promise<void> {
    if (this.urlCommitTimer >= 0) {
      clearTimeout(this.urlCommitTimer);
      this.urlCommitTimer = -1;
    }
    const av = this.urlPlayer;
    this.urlPlayer = null;
    this.urlCurrentSrc = '';
    this.urlReady = false;
    if (av) {
      try { await av.stop(); } catch (_) {}
      try { await av.release(); } catch (_) {}
    }
  }

  async playLocalChime(kind: string = 'locate', delayMs: number = 40): Promise<void> {
    if (delayMs > 0) {
      await new Promise<void>((resolve) => setTimeout(resolve, delayMs));
    }
    const sr = DEFAULT_SAMPLE_RATE;
    const flt = generateChirpFloat(sr, kind);
    const pcm = new Int16Array(flt.length);
    for (let i = 0; i < flt.length; i++) {
      pcm[i] = Math.round(clampNum(flt[i] * 32767, -32768, 32767));
    }
    let offset = 0;
    let ren: audio.AudioRenderer | null = null;
    try {
      ren = await audio.createAudioRenderer({
        streamInfo: {
          samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_48000,
          channels: audio.AudioChannel.CHANNEL_1,
          sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
          encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW,
        },
        rendererInfo: {
          usage: audio.StreamUsage.STREAM_USAGE_MUSIC,
          rendererFlags: 0,
        },
      });
      ren.on('writeData', (buf: ArrayBuffer): audio.AudioDataCallbackResult => {
        const out = new Int16Array(buf);
        for (let i = 0; i < out.length; i++) {
          out[i] = offset < pcm.length ? pcm[offset++] : 0;
        }
        return audio.AudioDataCallbackResult.VALID;
      });
      await ren.start();
      await new Promise<void>((resolve) => setTimeout(resolve, Math.round((flt.length / sr) * 1000) + 140));
    } catch (_) {
    } finally {
      if (ren) {
        try { ren.off('writeData'); } catch (_) {}
        try { await ren.stop(); } catch (_) {}
        try { await ren.release(); } catch (_) {}
      }
    }
  }

  private async ensureMicPermission(): Promise<boolean> {
    if (!this.context) return false;
    try {
      const atManager = abilityAccessCtrl.createAtManager();
      const perms: Permissions[] = ['ohos.permission.MICROPHONE'];
      const res = await atManager.requestPermissionsFromUser(this.context, perms);
      return res.authResults.length > 0 && res.authResults[0] === 0;
    } catch (_) {
      return false;
    }
  }

  // Acoustic calibration works from ANY device in the Soundfield!
  async runAcousticCalibration(onProgress: (msg: string) => void): Promise<string> {
    const snap = this.snapshot();
    const others: SoundfieldNodeState[] = snap.nodes.filter((n: SoundfieldNodeState) => !n.isSelf && n.status === 'connected');
    if (others.length === 0) {
      throw new Error('请先在声场舞台中添加至少 1 台已就绪设备');
    }
    const granted = await this.ensureMicPermission();
    if (!granted) {
      throw new Error('未获得麦克风权限，无法执行声学校准');
    }

    const sr = DEFAULT_SAMPLE_RATE;
    let cap: audio.AudioCapturer | null = null;
    try {
      cap = await audio.createAudioCapturer({
        streamInfo: {
          samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_48000,
          channels: audio.AudioChannel.CHANNEL_1,
          sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
          encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW,
        },
        capturerInfo: {
          source: audio.SourceType.SOURCE_TYPE_MIC,
          capturerFlags: 0,
        },
      });
      let recording = false;
      let chunks: Float32Array[] = [];
      let totalLen = 0;
      cap.on('readData', (buf: ArrayBuffer) => {
        if (!recording) return;
        const inp = new Int16Array(buf);
        const f = new Float32Array(inp.length);
        for (let i = 0; i < inp.length; i++) f[i] = inp[i] / 32768;
        chunks.push(f);
        totalLen += f.length;
      });
      await cap.start();

      const captureWindow = async (durMs: number, trigger: () => void): Promise<Float32Array> => {
        chunks = [];
        totalLen = 0;
        recording = true;
        trigger();
        await new Promise<void>((resolve) => setTimeout(resolve, durMs));
        recording = false;
        const merged = new Float32Array(totalLen);
        let off = 0;
        for (const c of chunks) {
          merged.set(c, off);
          off += c.length;
        }
        return merged;
      };

      onProgress('正在测量本机声学基准…');
      const leadSelf = 120;
      const baseRec = await captureWindow(580, () => { this.playLocalChime('calibrate', leadSelf).catch(() => {}); });
      const baseDet: ChirpDetection = detectChirpArrival(baseRec, sr, 4);
      if (baseDet.snr < 2.2) {
        throw new Error('未清晰采集到本机校准声，请调大音量后重试');
      }
      const selfAcousticMs = baseDet.offsetMs - leadSelf;

      let okCount = 0;
      for (let i = 0; i < others.length; i++) {
        const s = others[i];
        onProgress(`正在校准「${s.name}」(${i + 1}/${others.length})…`);
        await new Promise<void>((resolve) => setTimeout(resolve, 240));
        const leadOther = 180;
        const capRec = await captureWindow(740, () => { this.triggerChime(s.id, 'calibrate', leadOther); });
        const det: ChirpDetection = detectChirpArrival(capRec, sr, 4);
        if (det.snr >= 2.2) {
          const deltaMs = (det.offsetMs - leadOther) - selfAcousticMs;
          const nextDelay = clampNum(Math.round(s.delayMs - deltaMs), -180, 180);
          const ratio = (baseDet.peakRms > 1e-4 && det.peakRms > 1e-4)
            ? clampNum(baseDet.peakRms / det.peakRms, 0.72, 1.35)
            : 1.0;
          const nextGain = clampNum(Math.round(s.gain * (0.7 + 0.3 * ratio) * 100) / 100, 0.3, 1.4);
          this.updateNode(s.id, { delayMs: nextDelay, gain: nextGain });
          okCount++;
        }
      }
      return okCount > 0
        ? `校准完成：已自动对齐 ${okCount}/${others.length} 台设备延时与响度`
        : '未采集到其他设备校准声，请调高音箱音量后重试';
    } finally {
      if (cap) {
        try { cap.off('readData'); } catch (_) {}
        try { await cap.stop(); } catch (_) {}
        try { await cap.release(); } catch (_) {}
      }
    }
  }

  private presetsPath(): string {
    return this.context ? `${this.context.filesDir}/soundfield_presets.json` : '';
  }

  private loadRoomPresets(): SoundfieldRoomPreset[] {
    const p = this.presetsPath();
    if (!p) return [];
    try {
      if (!fileIo.accessSync(p)) return [];
      const text = fileIo.readTextSync(p);
      const parsed = JSON.parse(text) as SoundfieldRoomPreset[];
      return Array.isArray(parsed) ? parsed.slice(0, 16) : [];
    } catch (_) {
      return [];
    }
  }

  private saveRoomPresets(): void {
    const p = this.presetsPath();
    if (!p) return;
    try {
      const f = fileIo.openSync(p, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY);
      fileIo.writeSync(f.fd, JSON.stringify(this.roomPresets.slice(0, 16)));
      fileIo.closeSync(f.fd);
    } catch (_) {}
  }
}
