'use strict';

// Multi-Device Spatial Soundfield transport & session coordinator (Windows Electron main process).
// Protocol: lxmine-soundfield/1 over UDP 41236 (control JSON 'LXSF' + binary 48kHz stereo PCM 'LXPA').
// Supports:
//  - Unified peer-equal room topology (all devices render the exact same 2D map, highlighting self in blue)
//  - Bidirectional remote commands (any device can change layout/preset/node tuning/playback/track)
//  - Smart Pre-Play Self-Check Barrier (barrier-prepare -> burst PTP lock -> pre-buffer -> barrier-ready -> barrier-commit)
//    triggered automatically on play/resume, track change, seek, device join/leave, drag end, or mode/preset change.

const dgram = require('node:dgram');
const http = require('node:http');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { ipcMain, BrowserWindow } = require('electron');
const sf = require('../../shared/soundfield-math.cjs');

const PRESETS_FILE = 'soundfield-presets.json';
const DEFAULT_WIN_OUTPUT_LATENCY_MS = 38;
const DEFAULT_HARMONY_PCM_LATENCY_MS = 105; // Realistic HarmonyOS AudioRenderer default before live getAudioTimestampInfoSync report
const PC_TAP_CAPTURE_LATENCY_MS = 32; // Fallback capture delay if renderer doesn't supply exact per-block captureDelayMs
const BARRIER_MIN_HOLD_MS = 720;
const BARRIER_ROUND2_CHECK_MS = 840;
const BARRIER_MAX_CAP_MS = 1950;
const BARRIER_SPREAD_LIMIT_MS = 14;
const LAST_SESSION_TTL_MS = 30 * 60 * 1000;

const CANONICAL_SOURCE_MAP = {
  huawei: 'hw', hw: 'hw',
  netease: 'wy', wy: 'wy',
  qq: 'tx', tx: 'tx',
  kuwo: 'kw', kw: 'kw',
  kugou: 'kg', kg: 'kg',
  migu: 'mg', mg: 'mg',
  qishui: 'qishui',
  local: 'local',
};

function canonicalSourceCode(raw) {
  const s = String(raw || '').trim().toLowerCase();
  return CANONICAL_SOURCE_MAP[s] || (s || 'wy');
}

function nowMs() {
  return Date.now();
}

function broadcastAll(channel, payload) {
  for (const win of BrowserWindow.getAllWindows()) {
    if (win.isDestroyed()) continue;
    try { win.webContents.send(channel, payload); } catch (_) {}
  }
}

function normalizeSongObj(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const name = String(raw.name || '').trim();
  const id = String(raw.id || raw.songmid || raw.mid || '').trim();
  if (!name && !id) return null;
  const singer = String(raw.singer || raw.artist || '').trim();
  const coverUrl = String(raw.coverUrl || raw.cover || raw.picUrl || '').trim();
  const src = canonicalSourceCode(raw.lxSource || raw.source || raw.provider || 'wy');
  const hashes = {};
  if (raw.hashes && typeof raw.hashes === 'object' && !Array.isArray(raw.hashes)) {
    for (const [k, v] of Object.entries(raw.hashes)) {
      if (k && typeof v === 'string' && v.trim()) hashes[k] = v.trim();
    }
  }
  const rawQuals = Array.isArray(raw.qualitys) ? raw.qualitys : (Array.isArray(raw.types) ? raw.types.map(t => (typeof t === 'string' ? t : (t && t.type))) : []);
  const qualitys = [];
  for (const q of rawQuals) {
    const qs = String(q || '').trim();
    if (qs && !qualitys.includes(qs)) qualitys.push(qs);
  }
  const out = {
    source: src,
    id,
    name,
    singer,
    artist: singer,
    albumName: String(raw.albumName || raw.album || ''),
    albumId: String(raw.albumId || ''),
    durationMs: Math.max(0, Math.round(Number(raw.durationMs) || 0)),
    coverUrl,
    cover: coverUrl,
    hash: String(raw.hash || ''),
    strMediaMid: String(raw.strMediaMid || ''),
    songId: String(raw.songId || ''),
    mid: String(raw.mid || raw.songmid || ''),
    copyrightId: String(raw.copyrightId || ''),
  };
  if (Object.keys(hashes).length > 0) out.hashes = hashes;
  if (qualitys.length > 0) out.qualitys = qualitys;
  return out;
}

function songKeyOf(song) {
  if (!song) return '';
  return `${song.source || ''}:${song.id || ''}:${song.name || ''}`;
}

function createSoundfieldManager({ userDataPath, lanSync, onActiveChanged }) {
  let udp = null;
  let started = false;
  let lastNotifiedActive = false;

  // Internal role: 'idle' | 'master' (clock/audio leader) | 'slave' (peer synced to leader)
  // UI treats all devices equally; 'isSelf' marks this device (blue highlight).
  let mode = 'idle';
  let sessionId = '';
  let sessionHash = 0;
  let activePreset = 'auto';
  let pcmSeq = 0;
  let pingSeq = 0;

  // Smart Self-Check Barrier state
  let syncState = 'idle'; // 'idle' | 'checking' | 'synced'
  let syncText = '';
  let barrierId = 0;
  let activeBarrier = null; // { id, reason, wantPlaying, targetPosMs, readyIds: Set, latencies: Map, startedAt, timer }
  let barrierGraceUntil = 0;
  let lightAlignTimer = null;
  let pcmBarrierHeld = false;
  let dragSyncDebounceTimer = null;
  let localOutputLatencyMs = DEFAULT_WIN_OUTPUT_LATENCY_MS;
  let masterMaxOutLatMs = DEFAULT_WIN_OUTPUT_LATENCY_MS;
  let slavePcmBatch = [];
  let slavePcmBatchTimer = null;
  let leaderLyricsCache = { songKey: '', lines: [], translation: [], romaji: [] };

  function recomputeMasterLatencyBudget(broadcastComp = true) {
    let maxLat = localOutputLatencyMs;
    for (const s of slaves.values()) {
      if (s.status === 'connected' && Number.isFinite(s.outputLatencyMs) && s.outputLatencyMs > maxLat) {
        maxLat = s.outputLatencyMs;
      }
    }
    const nextMax = sf.clamp(Math.round(maxLat), 25, 280);
    const changed = Math.abs(nextMax - masterMaxOutLatMs) >= 2;
    masterMaxOutLatMs = nextMax;
    const compMs = Math.max(0, masterMaxOutLatMs - localOutputLatencyMs);
    if (broadcastComp && changed && mode === 'master' && slaves.size > 0) {
      broadcastAll('soundfield-master-comp', {
        masterLatencyCompMs: compMs,
        maxOutputLatencyMs: masterMaxOutLatMs,
        localOutputLatencyMs,
      });
    }
    return { maxOutLat: masterMaxOutLatMs, masterCompMs: compMs };
  }

  // Leader local node config + connected peer nodes
  let masterNode = {
    id: '',
    name: '本机',
    platform: 'win32',
    isSelf: true,
    x: -0.56,
    y: -0.48,
    role: 'auto',
    gain: 1.0,
    delayMs: 0,
    rttMs: 0,
    level: 0,
    status: 'connected',
    outputLatencyMs: DEFAULT_WIN_OUTPUT_LATENCY_MS,
  };
  const slaves = new Map(); // id -> { id, name, platform, address, x, y, role, gain, delayMs, rttMs, clockOffsetMs, samples, subState, level, status, lastSeen, outputLatencyMs }

  // Leader playback metadata snapshot
  let playbackMeta = {
    playing: false,
    song: null,
    posMs: 0,
    posAtMasterMs: 0,
    lyricLine: '',
    lyricNext: '',
    lyricTrans: '',
    audioUrl: '',
  };

  // Peer state (when joined to another Leader)
  let slaveSession = null;
  let lastJoinedSession = null; // { sid, masterId, masterName, masterPlatform, masterAddr, at } remembered across transient Wi-Fi drops
  let slavePendingBarrier = null; // { id, modeKind, rendererReady, rendererAudioOk, probePassed, probeFailed, minSnrDb, outputLatencyMs, seekLatencyMs, sent, timer }
  let pendingInvite = null;

  let roomPresets = loadRoomPresets();
  let pingTimer = null;
  let stateTimer = null;
  let slaveReportTimer = null;
  let slaveReconnectTimer = null;
  let lastEmitAt = 0;

  function loadRoomPresets() {
    try {
      const raw = JSON.parse(fs.readFileSync(path.join(userDataPath, PRESETS_FILE), 'utf8'));
      return Array.isArray(raw) ? raw.slice(0, 20) : [];
    } catch {
      return [];
    }
  }

  function saveRoomPresets() {
    try {
      fs.mkdirSync(userDataPath, { recursive: true });
      fs.writeFileSync(path.join(userDataPath, PRESETS_FILE), JSON.stringify(roomPresets.slice(0, 20), null, 2), 'utf8');
    } catch (_) {}
  }

  function identity() {
    const idObj = lanSync?.getIdentity?.() || {};
    return {
      id: String(idObj.id || 'win-local'),
      name: String(idObj.name || 'Windows 电脑'),
      platform: 'win32',
    };
  }

  function maxNodeRadius() {
    let maxR = Math.hypot(masterNode.x, masterNode.y);
    for (const s of slaves.values()) {
      const r = Math.hypot(s.x, s.y);
      if (r > maxR) maxR = r;
    }
    return Math.max(0.35, maxR);
  }

  function computeNodeEffective(node, maxR, selfId) {
    const w = sf.resolveSpatialWeights(node.role, node.x, node.y, maxR);
    return {
      id: node.id,
      name: node.name,
      platform: node.platform,
      isSelf: node.id === selfId,
      address: node.address || '',
      x: node.x,
      y: node.y,
      role: node.role,
      badge: w.badge,
      roleLabel: sf.ROLE_LABELS[node.role] || '自动空间',
      gain: node.gain,
      delayMs: node.delayMs,
      autoHaasDelayMs: w.autoHaasDelayMs,
      effectiveDelayMs: Math.round((node.delayMs + w.autoHaasDelayMs) * 10) / 10,
      rttMs: Math.round((node.rttMs || 0) * 10) / 10,
      clockOffsetMs: Math.round((node.clockOffsetMs || 0) * 10) / 10,
      level: Math.round((node.level || 0) * 1000) / 1000,
      status: node.status || 'connected',
      weights: w,
    };
  }

  function serializeLeaderNodes() {
    const idObj = identity();
    masterNode.id = idObj.id;
    masterNode.name = idObj.name;
    const maxR = maxNodeRadius();
    const out = [computeNodeEffective(masterNode, maxR, idObj.id)];
    for (const s of slaves.values()) {
      out.push(computeNodeEffective(s, maxR, idObj.id));
    }
    return out.map(n => ({
      id: n.id,
      name: n.name,
      platform: n.platform,
      x: n.x,
      y: n.y,
      role: n.role,
      badge: n.badge,
      roleLabel: n.roleLabel,
      gain: n.gain,
      delayMs: n.delayMs,
      autoHaasDelayMs: n.autoHaasDelayMs,
      effectiveDelayMs: n.effectiveDelayMs,
      rttMs: n.rttMs,
      level: n.level,
      status: n.status,
    }));
  }

  function getSnapshot() {
    const idObj = identity();
    masterNode.id = idObj.id;
    masterNode.name = idObj.name;

    let nodes = [];
    let avgRtt = 0;
    let effectivePreset = activePreset;
    let effectiveSyncState = syncState;
    let effectiveSyncText = syncText;
    let leaderId = mode === 'master' ? idObj.id : (slaveSession ? slaveSession.masterId : idObj.id);

    if (mode === 'slave' && slaveSession) {
      effectivePreset = slaveSession.preset || 'auto';
      effectiveSyncState = slaveSession.syncState || 'synced';
      effectiveSyncText = slaveSession.syncText || '';
      const rawNodes = Array.isArray(slaveSession.nodes) && slaveSession.nodes.length > 0
        ? slaveSession.nodes
        : [
            {
              id: slaveSession.masterId,
              name: slaveSession.masterName,
              platform: slaveSession.masterPlatform,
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
              id: idObj.id,
              name: idObj.name,
              platform: 'win32',
              x: slaveSession.x,
              y: slaveSession.y,
              role: slaveSession.role,
              gain: slaveSession.gain,
              delayMs: slaveSession.delayMs,
              rttMs: slaveSession.rttMs,
              level: 0,
              status: 'connected',
            },
          ];
      let maxR = 0.35;
      for (const rn of rawNodes) {
        const r = Math.hypot(Number(rn.x) || 0, Number(rn.y) || 0);
        if (r > maxR) maxR = r;
      }
      nodes = rawNodes.map(rn => computeNodeEffective({
        id: String(rn.id || ''),
        name: String(rn.name || 'LxMine 设备'),
        platform: String(rn.platform || 'unknown'),
        address: '',
        x: Number(rn.x) || 0,
        y: Number(rn.y) || 0,
        role: sf.ROLES.includes(rn.role) ? rn.role : 'auto',
        gain: typeof rn.gain === 'number' ? rn.gain : 1.0,
        delayMs: typeof rn.delayMs === 'number' ? rn.delayMs : 0,
        rttMs: Number(rn.rttMs) || 0,
        clockOffsetMs: rn.id === idObj.id ? (slaveSession.clockOffsetMs || 0) : 0,
        level: Number(rn.level) || 0,
        status: String(rn.status || 'connected'),
      }, maxR, idObj.id));
      avgRtt = Math.round((slaveSession.rttMs || 0) * 10) / 10;
    } else {
      const maxR = maxNodeRadius();
      nodes = [computeNodeEffective(masterNode, maxR, idObj.id)];
      for (const s of slaves.values()) {
        nodes.push(computeNodeEffective(s, maxR, idObj.id));
      }
      avgRtt = slaves.size > 0
        ? Math.round((Array.from(slaves.values()).reduce((acc, s) => acc + (s.rttMs || 0), 0) / slaves.size) * 10) / 10
        : 0;
    }

    const active = (mode === 'master' && nodes.length > 1) || (mode === 'slave' && Boolean(slaveSession));

    return {
      mode,
      active,
      sessionId,
      leaderId,
      preset: effectivePreset,
      selfId: idObj.id,
      selfName: idObj.name,
      leadMs: sf.TARGET_LEAD_MS,
      avgRttMs: avgRtt,
      syncState: effectiveSyncState,
      syncText: effectiveSyncText,
      barrierId,
      nodes,
      slave: slaveSession ? {
        sid: slaveSession.sid,
        masterId: slaveSession.masterId,
        masterName: slaveSession.masterName,
        masterPlatform: slaveSession.masterPlatform,
        role: slaveSession.role,
        badge: sf.resolveSpatialWeights(slaveSession.role, slaveSession.x, slaveSession.y).badge,
        roleLabel: sf.ROLE_LABELS[slaveSession.role] || '自动空间',
        gain: slaveSession.gain,
        delayMs: slaveSession.delayMs,
        clockOffsetMs: Math.round((slaveSession.clockOffsetMs || 0) * 10) / 10,
        rttMs: Math.round((slaveSession.rttMs || 0) * 10) / 10,
        playing: slaveSession.playing,
        song: slaveSession.song,
        posMs: slaveSession.posMs,
        posAtMasterMs: slaveSession.posAtMasterMs || 0,
        lyricLine: slaveSession.lyricLine,
        lyricNext: slaveSession.lyricNext,
        lyricTrans: slaveSession.lyricTrans,
        modeKind: slaveSession.modeKind || 'pcm',
      } : null,
      pendingInvite: pendingInvite ? {
        sid: pendingInvite.sid,
        masterId: pendingInvite.masterId,
        masterName: pendingInvite.masterName,
        masterPlatform: pendingInvite.masterPlatform,
        role: pendingInvite.role,
        roleLabel: sf.ROLE_LABELS[pendingInvite.role] || '自动空间',
        song: pendingInvite.song,
      } : null,
      presets: roomPresets,
    };
  }

  function emitState(force = false) {
    const snap = getSnapshot();
    const isNowActive = Boolean(snap.active);
    if (isNowActive !== lastNotifiedActive) {
      lastNotifiedActive = isNowActive;
      if (typeof onActiveChanged === 'function') {
        try { onActiveChanged(isNowActive, snap.mode); } catch (_) {}
      }
    }
    const now = nowMs();
    if (!force && now - lastEmitAt < 110) return;
    lastEmitAt = now;
    broadcastAll('soundfield-state-changed', snap);
  }

  function flushSlavePcmBatch() {
    if (slavePcmBatchTimer) {
      clearTimeout(slavePcmBatchTimer);
      slavePcmBatchTimer = null;
    }
    if (!slavePcmBatch.length) return;
    const batch = slavePcmBatch;
    slavePcmBatch = [];
    broadcastAll('soundfield-slave-pcm', { batch });
  }

  function clearSlavePcmBatch() {
    if (slavePcmBatchTimer) {
      clearTimeout(slavePcmBatchTimer);
      slavePcmBatchTimer = null;
    }
    slavePcmBatch = [];
  }

  function getLeaderLyricsPayload() {
    if (mode !== 'master' || !leaderLyricsCache || !leaderLyricsCache.songKey) {
      return { ok: false, sid: sessionId, songKey: '', lines: [], translation: [], romaji: [] };
    }
    return {
      ok: true,
      sid: sessionId,
      songKey: leaderLyricsCache.songKey,
      lines: leaderLyricsCache.lines,
      translation: leaderLyricsCache.translation,
      romaji: leaderLyricsCache.romaji,
    };
  }

  function fetchLeaderLyrics() {
    return new Promise((resolve) => {
      if (mode !== 'slave' || !slaveSession || !slaveSession.masterAddr) {
        resolve({ ok: false, lines: [], translation: [], romaji: [] });
        return;
      }
      const online = findLanDevice(slaveSession.masterId);
      const port = Number(slaveSession.masterHttpPort || (online && online.port) || 0);
      if (!port) {
        resolve({ ok: false, lines: [], translation: [], romaji: [] });
        return;
      }
      const req = http.request({
        host: slaveSession.masterAddr,
        port,
        path: `/soundfield/lyrics?sid=${encodeURIComponent(slaveSession.sid || '')}`,
        method: 'GET',
        timeout: 2200,
      }, (res) => {
        const chunks = [];
        res.on('data', (c) => chunks.push(c));
        res.on('end', () => {
          try {
            const parsed = JSON.parse(Buffer.concat(chunks).toString('utf8'));
            resolve(parsed && typeof parsed === 'object' ? parsed : { ok: false, lines: [], translation: [], romaji: [] });
          } catch (_) {
            resolve({ ok: false, lines: [], translation: [], romaji: [] });
          }
        });
      });
      req.on('timeout', () => { try { req.destroy(); } catch (_) {} resolve({ ok: false, lines: [], translation: [], romaji: [] }); });
      req.on('error', () => resolve({ ok: false, lines: [], translation: [], romaji: [] }));
      req.end();
    });
  }

  function sendCtrl(address, payload) {
    if (!udp || !address) return;
    try {
      const buf = sf.encodeCtrlPacket({ protocol: sf.PROTOCOL_ID, ...payload });
      udp.send(buf, sf.SOUNDFIELD_PORT, address, () => {});
    } catch (_) {}
  }

  function sendStateToSlave(slave, precomputedNodes = null) {
    if (!slave || !slave.address || mode !== 'master') return;
    const maxR = maxNodeRadius();
    const w = sf.resolveSpatialWeights(slave.role, slave.x, slave.y, maxR);
    const idObj = identity();
    const nodes = precomputedNodes || serializeLeaderNodes();
    sendCtrl(slave.address, {
      t: 'state',
      sid: sessionId,
      leaderId: idObj.id,
      masterId: idObj.id,
      masterName: idObj.name,
      masterPlatform: 'win32',
      httpPort: Number(lanSync?.getPort?.() || 0),
      modeKind: 'pcm',
      syncState,
      syncText,
      barrierId,
      playing: Boolean(playbackMeta.playing),
      role: slave.role,
      x: slave.x,
      y: slave.y,
      gain: slave.gain,
      delayMs: Math.round((slave.delayMs + w.autoHaasDelayMs) * 10) / 10,
      clockOffsetMs: Math.round((slave.clockOffsetMs || 0) * 100) / 100,
      rttMs: Math.round((slave.rttMs || 0) * 10) / 10,
      preset: activePreset,
      song: playbackMeta.song || null,
      audioUrl: playbackMeta.audioUrl || '',
      posMs: Math.round(playbackMeta.posMs || 0),
      posAtMasterMs: playbackMeta.posAtMasterMs || nowMs(),
      lyricLine: playbackMeta.lyricLine || '',
      lyricNext: playbackMeta.lyricNext || '',
      lyricTrans: playbackMeta.lyricTrans || '',
      nodes,
    });
  }

  function broadcastStateToAllSlaves() {
    if (mode !== 'master' || slaves.size === 0) return;
    const nodes = serializeLeaderNodes();
    for (const s of slaves.values()) {
      if (s.status === 'connected') sendStateToSlave(s, nodes);
    }
  }

  function sendPingBurst(slave, count = 12, intervalMs = 32, warmupCount = 2) {
    if (!slave || !slave.address) return;
    for (let i = 0; i < count; i++) {
      setTimeout(() => {
        if (mode !== 'master' || !slaves.has(slave.id)) return;
        sendCtrl(slave.address, {
          t: 'ping',
          sid: sessionId,
          seq: ++pingSeq,
          t1: nowMs(),
          warmup: i < warmupCount,
          barrierId: activeBarrier ? activeBarrier.id : 0,
        });
      }, i * intervalMs);
    }
  }

  function sendProbeBurst(slave, count = 6, intervalMs = 26, seqBase = 1) {
    if (!udp || !slave || !slave.address) return;
    const expectedBid = activeBarrier ? activeBarrier.id : 0;
    for (let i = 0; i < count; i++) {
      setTimeout(() => {
        if (mode !== 'master' || !udp || !slaves.has(slave.id)) return;
        if (expectedBid && (!activeBarrier || activeBarrier.id !== expectedBid)) return;
        const seq = seqBase + i;
        const probePcm = sf.generateProbePcmInt16(sf.PCM_PACKET_FRAMES, sf.DEFAULT_SAMPLE_RATE, seq);
        const pkt = sf.encodePcmPacket(sessionHash, seq, nowMs(), sf.DEFAULT_SAMPLE_RATE, 2, sf.PCM_FLAG_PROBE, probePcm);
        udp.send(pkt, sf.SOUNDFIELD_PORT, slave.address, () => {});
      }, 24 + i * intervalMs);
    }
  }

  function sendInviteToSlave(node, isReconnect = false) {
    if (!node || mode !== 'master') return;
    const online = findLanDevice(node.id);
    if (online && online.address) {
      node.address = online.address;
      if (online.name) node.name = online.name;
    }
    if (!node.address) return;
    node.lastReinviteAt = nowMs();
    const idObj = identity();
    const trustToken = lanSync?.getTrustTokenFor?.(node.id) || '';
    sendCtrl(node.address, {
      t: 'invite',
      sid: sessionId,
      leaderId: idObj.id,
      masterId: idObj.id,
      masterName: idObj.name,
      masterPlatform: 'win32',
      httpPort: Number(lanSync?.getPort?.() || 0),
      trustToken,
      reconnect: Boolean(isReconnect || node.wasConnected),
      role: node.role,
      x: node.x,
      y: node.y,
      gain: node.gain,
      delayMs: node.delayMs,
      preset: activePreset,
      sampleRate: sf.DEFAULT_SAMPLE_RATE,
      channels: 2,
      playing: Boolean(playbackMeta.playing),
      posMs: Math.round(playbackMeta.posMs || 0),
      posAtMasterMs: playbackMeta.posAtMasterMs || nowMs(),
      audioUrl: playbackMeta.audioUrl || '',
      song: playbackMeta.song || null,
      nodes: serializeLeaderNodes(),
    });
  }

  function clearActiveBarrier() {
    if (activeBarrier) {
      if (activeBarrier.timer) clearTimeout(activeBarrier.timer);
      if (activeBarrier.round2Timer) clearTimeout(activeBarrier.round2Timer);
      if (activeBarrier.commitTimer) clearTimeout(activeBarrier.commitTimer);
    }
    activeBarrier = null;
    pcmBarrierHeld = false;
    resetMasterPcmClock();
  }

  function evaluateBarrierProgress(id) {
    const b = activeBarrier;
    if (!b || b.id !== id || mode !== 'master') return;
    const total = b.expectedIds.size + 1;
    let readyCnt = 1;
    let audioOkCnt = 1;
    let latencyOkCnt = 1;
    let worstSpread = 0;

    for (const devId of b.expectedIds) {
      const s = slaves.get(devId);
      const isReady = b.readyIds.has(devId);
      const isAudioOk = b.audioOkIds.has(devId);
      const isLatOk = Boolean(s && s.barrierLatencyOk);
      if (isReady) readyCnt += 1;
      if (isAudioOk) audioOkCnt += 1;
      if (isLatOk) latencyOkCnt += 1;
      if (s && Number.isFinite(s.barrierSpreadMs) && s.barrierSpreadMs < 900 && s.barrierSpreadMs > worstSpread) {
        worstSpread = s.barrierSpreadMs;
      }
    }

    if (audioOkCnt < total) {
      syncText = `深度自检中：检测音质完整性 (${audioOkCnt}/${total})…`;
    } else if (latencyOkCnt < total) {
      const spTxt = worstSpread > 0 ? ` · 抖动 ${worstSpread.toFixed(1)}ms` : '';
      syncText = b.round >= 2
        ? `二次深度自检中：稳定网络延迟${spTxt}…`
        : `音质正常 · 校准延迟中 (${latencyOkCnt}/${total}${spTxt})…`;
    } else {
      syncText = `音质与延迟达标 · 即将同步开播…`;
    }
    emitState(false);

    const allPassed = readyCnt >= total && audioOkCnt >= total && latencyOkCnt >= total;
    if (allPassed) {
      const minWait = Math.max(0, BARRIER_MIN_HOLD_MS - (nowMs() - b.startedAt));
      if (minWait === 0) {
        commitSyncBarrier(id);
      } else if (!b.commitTimer) {
        b.commitTimer = setTimeout(() => {
          if (activeBarrier && activeBarrier.id === id) commitSyncBarrier(id);
        }, minWait);
      }
    }
  }

  // Deep Multi-Round Smart Pre-Play Self-Check Barrier:
  // Verifies BOTH silent 48kHz quadrature audio integrity AND low-jitter min-RTT clock lock (<=14ms spread)
  // before releasing synchronized playback across all devices.
  function triggerSyncBarrier(reason = 'change', opts = {}) {
    if (mode !== 'master') {
      if (mode === 'slave' && slaveSession) {
        sendPeerCmd({ action: 'recheck', reason });
      } else if (mode === 'idle' && lastJoinedSession) {
        sendRejoinProbe(true);
      }
      return;
    }

    // First heal any temporarily offline/reconnecting or still-inviting devices using fresh LAN discovery IP!
    for (const s of slaves.values()) {
      const online = findLanDevice(s.id);
      if (online && online.address) s.address = online.address;
      if (s.status === 'reconnecting' || s.status === 'inviting') {
        sendInviteToSlave(s, Boolean(s.wasConnected));
      }
    }

    const connected = Array.from(slaves.values()).filter(s => s.status === 'connected' && s.address);
    if (connected.length === 0) {
      clearActiveBarrier();
      if (slaves.size > 0) {
        syncState = 'checking';
        syncText = '正在自动重连设备并重新同步…';
      } else {
        syncState = 'idle';
        syncText = '';
      }
      emitState(true);
      return;
    }

    clearActiveBarrier();
    const myId = identity().id;
    const id = ++barrierId;
    const wantPlaying = typeof opts.wantPlaying === 'boolean' ? opts.wantPlaying : Boolean(playbackMeta.playing);
    const targetPosMs = Math.max(0, Math.round(typeof opts.targetPosMs === 'number' ? opts.targetPosMs : (playbackMeta.posMs || 0)));

    syncState = 'checking';
    syncText = `深度自检中：检测音质与延迟 (1/${connected.length + 1})…`;
    pcmBarrierHeld = wantPlaying;

    const latencies = new Map();
    latencies.set(myId, localOutputLatencyMs);
    activeBarrier = {
      id,
      reason,
      wantPlaying,
      targetPosMs,
      round: 1,
      readyIds: new Set([myId]),
      audioOkIds: new Set([myId]),
      expectedIds: new Set(connected.map(s => s.id)),
      latencies,
      startedAt: nowMs(),
      timer: null,
      round2Timer: null,
      commitTimer: null,
    };

    // Tell local renderer to hold & silence PCM tap cleanly during self-check
    broadcastAll('soundfield-barrier-hold', {
      barrierId: id,
      reason,
      wantPlaying,
      targetPosMs,
    });

    const nodes = serializeLeaderNodes();
    for (const s of connected) {
      // Discard stale pre-barrier PTP samples so Wi-Fi wake spikes cannot poison clockOffsetMs!
      s.barrierSamples = [];
      s.barrierLatencyOk = false;
      s.barrierSpreadMs = 999;
      sendCtrl(s.address, {
        t: 'barrier-prepare',
        sid: sessionId,
        barrierId: id,
        reason,
        modeKind: 'pcm',
        wantPlaying,
        targetPosMs,
        probeExpected: 6,
        url: playbackMeta.audioUrl || '',
        song: playbackMeta.song || null,
        preset: activePreset,
        nodes,
      });
      // Round 1: 2 warmup pings + 10 measured PTP pings + 6 silent 48kHz quadrature audio probes
      sendPingBurst(s, 12, 32, 2);
      sendProbeBurst(s, 6, 26, 1);
    }

    // Automatic Round 2 stabilization if any peer still has high RTT jitter or incomplete audio probes
    activeBarrier.round2Timer = setTimeout(() => {
      const b = activeBarrier;
      if (!b || b.id !== id || mode !== 'master') return;
      const needRound2 = [];
      for (const devId of b.expectedIds) {
        const s = slaves.get(devId);
        if (!s || !s.barrierLatencyOk || !b.audioOkIds.has(devId)) needRound2.push(s);
      }
      if (needRound2.length === 0) {
        evaluateBarrierProgress(id);
        return;
      }
      b.round = 2;
      syncText = '二次深度自检中：稳定网络延迟与音质…';
      emitState(true);
      for (const s of needRound2) {
        if (!s || !s.address) continue;
        sendPingBurst(s, 8, 30, 0);
        if (!b.audioOkIds.has(s.id)) {
          sendProbeBurst(s, 6, 24, 10);
        }
      }
    }, BARRIER_ROUND2_CHECK_MS);

    // Safety ceiling so playback always resumes even under noisy Wi-Fi
    activeBarrier.timer = setTimeout(() => {
      if (activeBarrier && activeBarrier.id === id) {
        commitSyncBarrier(id);
      }
    }, BARRIER_MAX_CAP_MS);

    emitState(true);
  }

  // Non-disruptive live alignment: refreshes RTT/clockOffset via out-of-band PTP pings and broadcasts topology
  // WITHOUT pausing playback or resetting audio buffers! Used for manual「自检对齐」, node drag/delay/role & preset changes.
  function triggerLightAlign(reason = 'manual') {
    if (mode !== 'master') {
      if (mode === 'slave' && slaveSession) {
        sendPeerCmd({ action: 'recheck', reason });
      } else if (mode === 'idle' && lastJoinedSession) {
        sendRejoinProbe(true);
      }
      return;
    }
    if (activeBarrier) return;
    for (const s of slaves.values()) {
      const online = findLanDevice(s.id);
      if (online && online.address) s.address = online.address;
      if (s.status === 'reconnecting' || s.status === 'inviting') {
        sendInviteToSlave(s, Boolean(s.wasConnected));
      }
    }
    const connected = Array.from(slaves.values()).filter(s => s.status === 'connected' && s.address);
    if (connected.length === 0) {
      syncState = slaves.size > 0 ? 'checking' : 'idle';
      syncText = slaves.size > 0 ? '正在自动重连设备…' : '';
      emitState(true);
      return;
    }
    if (lightAlignTimer) {
      clearTimeout(lightAlignTimer);
      lightAlignTimer = null;
    }
    syncState = 'checking';
    syncText = `无感校准延迟中 (${connected.length + 1} 台设备)…`;
    broadcastStateToAllSlaves();
    emitState(true);
    for (const s of connected) {
      sendPingBurst(s, 8, 36, 1);
    }
    lightAlignTimer = setTimeout(() => {
      lightAlignTimer = null;
      if (mode !== 'master' || activeBarrier) return;
      const alive = Array.from(slaves.values()).filter(s => s.status === 'connected');
      const avgRtt = alive.length > 0
        ? Math.round((alive.reduce((acc, s) => acc + (s.rttMs || 0), 0) / alive.length) * 10) / 10
        : 0;
      recomputeMasterLatencyBudget(true);
      syncState = 'synced';
      syncText = `平滑对齐完成 · ${alive.length + 1} 台在线${avgRtt > 0 ? ` (RTT ${avgRtt}ms)` : ''}`;
      broadcastStateToAllSlaves();
      emitState(true);
    }, 460);
  }

  function scheduleDebouncedSyncBarrier(reason = 'position', delayMs = 260) {
    if (dragSyncDebounceTimer) clearTimeout(dragSyncDebounceTimer);
    dragSyncDebounceTimer = setTimeout(() => {
      dragSyncDebounceTimer = null;
      if (mode === 'master' && slaves.size > 0 && !activeBarrier) {
        triggerLightAlign(reason);
      }
    }, delayMs);
  }

  function commitSyncBarrier(id) {
    if (!activeBarrier || activeBarrier.id !== id || mode !== 'master') return;
    const b = activeBarrier;
    if (b.timer) clearTimeout(b.timer);
    if (b.round2Timer) clearTimeout(b.round2Timer);
    if (b.commitTimer) clearTimeout(b.commitTimer);
    activeBarrier = null;

    const connected = Array.from(slaves.values()).filter(s => s.status === 'connected' && s.address);
    let maxOutLat = localOutputLatencyMs;
    let maxRtt = 0;
    let allAudioOk = true;
    for (const lat of b.latencies.values()) {
      if (lat > maxOutLat) maxOutLat = lat;
    }
    for (const s of connected) {
      if (s.rttMs > maxRtt) maxRtt = s.rttMs;
      if (s.outputLatencyMs > maxOutLat) maxOutLat = s.outputLatencyMs;
      if (!b.audioOkIds.has(s.id)) allAudioOk = false;
    }
    maxOutLat = sf.clamp(Math.round(maxOutLat), 25, 280);
    masterMaxOutLatMs = maxOutLat;

    const startAtMasterMs = nowMs() + Math.max(240, Math.round(maxRtt * 3 + 180));
    const avgRtt = connected.length > 0
      ? Math.round((connected.reduce((acc, s) => acc + (s.rttMs || 0), 0) / connected.length) * 10) / 10
      : 0;

    syncState = 'synced';
    syncText = `${allAudioOk ? '音质与延迟自检通过' : '延迟自检完成'} · ${connected.length + 1} 台已对齐${avgRtt > 0 ? ` (RTT ${avgRtt}ms)` : ''}`;
    barrierGraceUntil = nowMs() + 2800;
    pcmBarrierHeld = false;
    resetMasterPcmClock();
    playbackMeta.posMs = b.targetPosMs;
    playbackMeta.posAtMasterMs = startAtMasterMs;

    const maxR = maxNodeRadius();
    const mWeights = sf.resolveSpatialWeights(masterNode.role, masterNode.x, masterNode.y, maxR);
    const masterCompMs = Math.max(0, maxOutLat - localOutputLatencyMs);

    for (const s of connected) {
      const w = sf.resolveSpatialWeights(s.role, s.x, s.y, maxR);
      sendCtrl(s.address, {
        t: 'barrier-commit',
        sid: sessionId,
        barrierId: id,
        modeKind: 'pcm',
        wantPlaying: b.wantPlaying,
        targetPosMs: b.targetPosMs,
        startAtMasterMs,
        maxOutputLatencyMs: maxOutLat,
        clockOffsetMs: Math.round((s.clockOffsetMs || 0) * 100) / 100,
        delayMs: Math.round((s.delayMs + w.autoHaasDelayMs) * 10) / 10,
      });
    }

    broadcastAll('soundfield-barrier-commit', {
      barrierId: id,
      wantPlaying: b.wantPlaying,
      targetPosMs: b.targetPosMs,
      startAtMasterMs,
      maxOutputLatencyMs: maxOutLat,
      localOutputLatencyMs,
      masterLatencyCompMs: masterCompMs,
      masterEffectiveDelayMs: Math.round((masterNode.delayMs + mWeights.autoHaasDelayMs) * 10) / 10,
    });

    broadcastStateToAllSlaves();
    emitState(true);
  }

  function sendPeerCmd(payload) {
    if (mode !== 'slave' || !slaveSession || !slaveSession.masterAddr) return false;
    sendCtrl(slaveSession.masterAddr, {
      t: 'cmd',
      sid: slaveSession.sid,
      senderId: identity().id,
      ...payload,
    });
    return true;
  }

  function ensureMasterTimers() {
    if (!pingTimer) {
      pingTimer = setInterval(() => {
        if (mode !== 'master') return;
        const now = nowMs();
        let changed = false;
        for (const [, s] of slaves) {
          const online = findLanDevice(s.id);
          if (online && online.address) {
            s.address = online.address;
            if (online.name) s.name = online.name;
          }
          if (s.status === 'connected' && now - s.lastSeen > 12000) {
            s.status = 'reconnecting';
            changed = true;
          }
          if (s.address) {
            sendCtrl(s.address, { t: 'ping', sid: sessionId, seq: ++pingSeq, t1: now });
          }
          // Automatically re-invite temporarily offline or pending trusted/returning peers!
          if ((s.status === 'reconnecting' || s.status === 'inviting') && s.address && now - (s.lastReinviteAt || 0) >= 2400) {
            sendInviteToSlave(s, Boolean(s.wasConnected));
          }
        }
        if (changed) emitState(true);
      }, 1400);
    }
    if (!stateTimer) {
      stateTimer = setInterval(() => {
        if (mode !== 'master') return;
        broadcastStateToAllSlaves();
      }, 950);
    }
  }

  function stopSlaveReconnectTimer() {
    if (slaveReconnectTimer) {
      clearInterval(slaveReconnectTimer);
      slaveReconnectTimer = null;
    }
  }

  function sendRejoinProbe(force = false) {
    if (mode !== 'idle' || !lastJoinedSession) {
      stopSlaveReconnectTimer();
      return;
    }
    const now = nowMs();
    if (now - lastJoinedSession.at > LAST_SESSION_TTL_MS) {
      lastJoinedSession = null;
      stopSlaveReconnectTimer();
      return;
    }
    const online = findLanDevice(lastJoinedSession.masterId);
    if (online && online.address) lastJoinedSession.masterAddr = online.address;
    if (!lastJoinedSession.masterAddr) return;
    if (!force && !online && now - lastJoinedSession.at > 5 * 60 * 1000) return;
    const idObj = identity();
    sendCtrl(lastJoinedSession.masterAddr, {
      t: 'rejoin',
      sid: lastJoinedSession.sid,
      slaveId: idObj.id,
      slaveName: idObj.name,
      slavePlatform: 'win32',
      trustToken: lanSync?.getTrustTokenFor?.(lastJoinedSession.masterId) || '',
      baseLatencyMs: localOutputLatencyMs,
    });
  }

  function ensureSlaveReconnectTimer() {
    stopSlaveReconnectTimer();
    if (!lastJoinedSession) return;
    slaveReconnectTimer = setInterval(() => sendRejoinProbe(false), 2800);
  }

  function stopTimers() {
    if (pingTimer) { clearInterval(pingTimer); pingTimer = null; }
    if (stateTimer) { clearInterval(stateTimer); stateTimer = null; }
    if (slaveReportTimer) { clearInterval(slaveReportTimer); slaveReportTimer = null; }
    if (dragSyncDebounceTimer) { clearTimeout(dragSyncDebounceTimer); dragSyncDebounceTimer = null; }
    if (lightAlignTimer) { clearTimeout(lightAlignTimer); lightAlignTimer = null; }
    clearSlavePcmBatch();
    stopSlaveReconnectTimer();
  }

  function startMasterIfNeeded() {
    const idObj = identity();
    masterNode.id = idObj.id;
    masterNode.name = idObj.name;
    if (mode === 'slave') leaveSlaveSession(true);
    if (mode !== 'master') {
      mode = 'master';
      sessionId = `sf-${crypto.randomBytes(6).toString('hex')}`;
      sessionHash = sf.hashSessionId(sessionId);
      pcmSeq = 0;
      ensureMasterTimers();
    }
  }

  function findLanDevice(deviceId) {
    const list = lanSync?.getDevices?.() || [];
    return list.find(d => d && d.id === deviceId) || null;
  }

  function inviteDevice(deviceId, opts = {}) {
    if (mode === 'slave' && slaveSession) {
      const dev = findLanDevice(deviceId);
      if (!dev || !dev.address) throw new Error('设备当前不在线，请确认处于同一局域网');
      sendPeerCmd({
        action: 'invite',
        deviceId: dev.id,
        name: dev.name || 'LxMine 设备',
        platform: dev.platform || 'unknown',
        address: dev.address,
        opts,
      });
      return getSnapshot();
    }

    const dev = findLanDevice(deviceId) || (opts && opts.address ? {
      id: deviceId,
      name: opts.name || 'LxMine 设备',
      platform: opts.platform || 'unknown',
      address: opts.address,
    } : null);
    if (!dev || !dev.address) throw new Error('设备当前不在线，请确认处于同一局域网');
    startMasterIfNeeded();
    const existing = slaves.get(dev.id);
    const slotCount = slaves.size + 2;
    const autoLayout = sf.layoutForPreset(activePreset, slotCount);
    const defaultSlot = autoLayout[slaves.size + 1] || { x: 0.56, y: -0.48, role: 'auto' };
    const x = typeof opts.x === 'number' ? sf.clamp(opts.x, -1, 1) : (existing ? existing.x : defaultSlot.x);
    const y = typeof opts.y === 'number' ? sf.clamp(opts.y, -1, 1) : (existing ? existing.y : defaultSlot.y);
    const role = sf.ROLES.includes(opts.role) ? opts.role : (existing ? existing.role : defaultSlot.role);
    const gain = typeof opts.gain === 'number' ? sf.clamp(opts.gain, 0, 1.5) : (existing ? existing.gain : 1.0);
    const delayMs = typeof opts.delayMs === 'number' ? sf.clamp(opts.delayMs, -180, 180) : (existing ? existing.delayMs : 0);

    const node = existing || {
      id: dev.id,
      name: dev.name || 'LxMine 设备',
      platform: dev.platform || 'unknown',
      address: dev.address,
      x, y, role, gain, delayMs,
      rttMs: 0,
      clockOffsetMs: 0,
      samples: [],
      barrierSamples: [],
      barrierLatencyOk: false,
      barrierSpreadMs: 999,
      subState: sf.createSubFilterState(sf.DEFAULT_SAMPLE_RATE, 130),
      level: 0,
      status: 'inviting',
      wasConnected: false,
      lastReinviteAt: 0,
      lastSeen: nowMs(),
      outputLatencyMs: dev.platform === 'harmony' ? DEFAULT_HARMONY_PCM_LATENCY_MS : 38,
    };
    node.address = dev.address;
    node.name = dev.name || node.name;
    node.x = x; node.y = y; node.role = role; node.gain = gain; node.delayMs = delayMs;
    if (!existing) node.status = 'inviting';
    slaves.set(dev.id, node);

    sendInviteToSlave(node, Boolean(existing && existing.wasConnected));
    sendPingBurst(node, 8, 25, 2);
    emitState(true);
    return getSnapshot();
  }

  function removeDevice(deviceId) {
    if (mode === 'slave' && slaveSession) {
      if (deviceId === identity().id) {
        leaveSlaveSession(true);
      } else {
        sendPeerCmd({ action: 'remove', targetId: deviceId });
      }
      return getSnapshot();
    }
    const idObj = identity();
    if (deviceId === idObj.id) {
      return dissolve();
    }
    const s = slaves.get(deviceId);
    if (s) {
      sendCtrl(s.address, { t: 'leave', sid: sessionId, senderId: idObj.id });
      slaves.delete(deviceId);
    }
    if (slaves.size === 0 && mode === 'master') {
      dissolve();
    } else {
      broadcastStateToAllSlaves();
      triggerSyncBarrier('topology');
    }
    return getSnapshot();
  }

  function dissolve() {
    if (mode === 'slave' && slaveSession) {
      sendPeerCmd({ action: 'dissolve' });
      leaveSlaveSession(false);
      return getSnapshot();
    }
    const idObj = identity();
    clearActiveBarrier();
    if (mode === 'master') {
      for (const s of slaves.values()) {
        sendCtrl(s.address, { t: 'leave', sid: sessionId, senderId: idObj.id });
      }
      slaves.clear();
    }
    stopTimers();
    mode = 'idle';
    sessionId = '';
    sessionHash = 0;
    syncState = 'idle';
    syncText = '';
    emitState(true);
    return getSnapshot();
  }

  function leaveSlaveSession(notifyMaster = true, preserveReconnect = false) {
    if (slavePendingBarrier && slavePendingBarrier.timer) {
      clearTimeout(slavePendingBarrier.timer);
    }
    slavePendingBarrier = null;
    clearSlavePcmBatch();
    if (!preserveReconnect) {
      lastJoinedSession = null;
      stopSlaveReconnectTimer();
    }
    if (!slaveSession) return;
    const s = slaveSession;
    slaveSession = null;
    if (slaveReportTimer) { clearInterval(slaveReportTimer); slaveReportTimer = null; }
    if (notifyMaster && s.masterAddr) {
      sendCtrl(s.masterAddr, { t: 'leave', sid: s.sid, senderId: identity().id });
    }
    if (mode === 'slave') {
      mode = 'idle';
      sessionId = '';
      sessionHash = 0;
      syncState = 'idle';
      syncText = '';
    }
    if (preserveReconnect) {
      lastJoinedSession = {
        sid: s.sid,
        masterId: s.masterId,
        masterName: s.masterName,
        masterPlatform: s.masterPlatform,
        masterAddr: s.masterAddr,
        at: nowMs(),
      };
      ensureSlaveReconnectTimer();
    }
    broadcastAll('soundfield-slave-stop', { sid: s.sid });
    emitState(true);
  }

  function updateNode(deviceId, patch = {}) {
    if (mode === 'slave' && slaveSession) {
      // Optimistically update local mirror for responsive dragging & forward to leader
      if (Array.isArray(slaveSession.nodes)) {
        const hit = slaveSession.nodes.find(n => n.id === deviceId);
        if (hit) {
          if (typeof patch.x === 'number') hit.x = sf.clamp(patch.x, -1, 1);
          if (typeof patch.y === 'number') hit.y = sf.clamp(patch.y, -1, 1);
          if (typeof patch.role === 'string' && sf.ROLES.includes(patch.role)) hit.role = patch.role;
          if (typeof patch.gain === 'number') hit.gain = sf.clamp(patch.gain, 0, 1.5);
          if (typeof patch.delayMs === 'number') hit.delayMs = sf.clamp(patch.delayMs, -180, 180);
        }
      }
      if (deviceId === identity().id && typeof patch.gain === 'number') {
        slaveSession.gain = sf.clamp(patch.gain, 0, 1.5);
      }
      sendPeerCmd({
        action: 'update-node',
        targetId: deviceId,
        patch,
        dragging: Boolean(patch.dragging),
      });
      emitState(false);
      return getSnapshot();
    }

    const idObj = identity();
    const target = (deviceId === idObj.id || deviceId === 'self') ? masterNode : slaves.get(deviceId);
    if (!target) return getSnapshot();
    let timingChanged = false;
    if (typeof patch.x === 'number') { target.x = sf.clamp(patch.x, -1, 1); timingChanged = true; }
    if (typeof patch.y === 'number') { target.y = sf.clamp(patch.y, -1, 1); timingChanged = true; }
    if (typeof patch.role === 'string' && sf.ROLES.includes(patch.role)) { target.role = patch.role; timingChanged = true; }
    if (typeof patch.gain === 'number') { target.gain = sf.clamp(patch.gain, 0, 1.5); }
    if (typeof patch.delayMs === 'number') { target.delayMs = sf.clamp(patch.delayMs, -180, 180); timingChanged = true; }

    broadcastStateToAllSlaves();
    emitState(true);
    if (timingChanged && mode === 'master' && slaves.size > 0 && !patch.dragging) {
      scheduleDebouncedSyncBarrier(patch.role ? 'mode' : 'position', patch.role ? 120 : 280);
    }
    return getSnapshot();
  }

  function applyPreset(presetId) {
    if (mode === 'slave' && slaveSession) {
      slaveSession.preset = presetId;
      sendPeerCmd({ action: 'apply-preset', presetId });
      emitState(true);
      return getSnapshot();
    }
    activePreset = sf.PRESETS.some(p => p.id === presetId) ? presetId : 'auto';
    const ordered = [masterNode, ...Array.from(slaves.values())];
    const layout = sf.layoutForPreset(activePreset, ordered.length);
    for (let i = 0; i < ordered.length; i++) {
      ordered[i].x = layout[i].x;
      ordered[i].y = layout[i].y;
      ordered[i].role = layout[i].role;
    }
    broadcastStateToAllSlaves();
    if (mode === 'master' && slaves.size > 0) {
      triggerLightAlign('mode');
    } else {
      emitState(true);
    }
    return getSnapshot();
  }

  function triggerChime(deviceId, kind = 'locate', leadMs = 160) {
    const idObj = identity();
    if (deviceId === idObj.id || deviceId === 'self') {
      const wait = Math.max(40, Number(leadMs) || 160);
      broadcastAll('soundfield-play-chime', { kind, delayMs: wait });
      return { ok: true, playAtMasterMs: nowMs() + wait };
    }
    if (mode === 'slave' && slaveSession) {
      sendPeerCmd({ action: 'chime', targetId: deviceId, kind, leadMs: Math.max(80, Number(leadMs) || 160) });
      return { ok: true, playAtMasterMs: nowMs() + Math.max(80, Number(leadMs) || 160) };
    }
    const s = slaves.get(deviceId);
    if (!s || !s.address) return { ok: false, error: '目标设备未连接' };
    const playAtMasterMs = nowMs() + Math.max(80, Number(leadMs) || 160);
    sendCtrl(s.address, {
      t: 'chime',
      sid: sessionId,
      seq: ++pingSeq,
      kind,
      playAtMasterMs,
      clockOffsetMs: s.clockOffsetMs || 0,
    });
    return { ok: true, playAtMasterMs };
  }

  function updatePlaybackMeta(meta = {}) {
    const prevPlaying = playbackMeta.playing;
    const prevSongKey = songKeyOf(playbackMeta.song);
    const prevPosMs = playbackMeta.posMs;
    const prevAt = playbackMeta.posAtMasterMs || nowMs();

    if (typeof meta.playing === 'boolean') playbackMeta.playing = meta.playing;
    if (meta.song !== undefined) playbackMeta.song = normalizeSongObj(meta.song);
    if (typeof meta.posMs === 'number') {
      playbackMeta.posMs = Math.max(0, meta.posMs);
      playbackMeta.posAtMasterMs = nowMs();
    }
    if (typeof meta.lyricLine === 'string') playbackMeta.lyricLine = meta.lyricLine;
    if (typeof meta.lyricNext === 'string') playbackMeta.lyricNext = meta.lyricNext;
    if (typeof meta.lyricTrans === 'string') playbackMeta.lyricTrans = meta.lyricTrans;
    if (typeof meta.audioUrl === 'string') playbackMeta.audioUrl = meta.audioUrl;
    if (meta.lyricsBundle && typeof meta.lyricsBundle === 'object') {
      const bKey = String(meta.lyricsBundle.songKey || songKeyOf(playbackMeta.song) || '');
      const bLines = Array.isArray(meta.lyricsBundle.lines) ? meta.lyricsBundle.lines.slice(0, 1000) : [];
      const bTrans = Array.isArray(meta.lyricsBundle.translation) ? meta.lyricsBundle.translation.slice(0, 1000) : [];
      const bRoma = Array.isArray(meta.lyricsBundle.romaji) ? meta.lyricsBundle.romaji.slice(0, 1000) : [];
      leaderLyricsCache = { songKey: bKey, lines: bLines, translation: bTrans, romaji: bRoma };
    } else if (songKeyOf(playbackMeta.song) && songKeyOf(playbackMeta.song) !== leaderLyricsCache.songKey) {
      leaderLyricsCache = { songKey: songKeyOf(playbackMeta.song), lines: [], translation: [], romaji: [] };
    }

    if (mode !== 'master') return;

    const nextSongKey = songKeyOf(playbackMeta.song);
    const elapsedSincePrev = prevPlaying ? Math.max(0, nowMs() - prevAt) : 0;
    const expectedPos = prevPosMs + elapsedSincePrev;
    const inGrace = nowMs() < barrierGraceUntil;
    const seekJumped = !inGrace && prevPlaying && playbackMeta.playing && Math.abs(playbackMeta.posMs - expectedPos) > 1800;
    const startedPlaying = !inGrace && !prevPlaying && playbackMeta.playing;
    const trackChanged = nextSongKey && nextSongKey !== prevSongKey;

    broadcastStateToAllSlaves();

    if (slaves.size > 0 && !meta.fromBarrier && !activeBarrier) {
      if (trackChanged && playbackMeta.playing) {
        triggerSyncBarrier('track', { wantPlaying: true, targetPosMs: playbackMeta.posMs });
      } else if (startedPlaying) {
        triggerSyncBarrier('play', { wantPlaying: true, targetPosMs: playbackMeta.posMs });
      } else if (seekJumped) {
        triggerSyncBarrier('seek', { wantPlaying: true, targetPosMs: playbackMeta.posMs });
      }
    }
  }

  // Receive raw interleaved Int16LE stereo PCM from Windows renderer WebAudio tap & fan out to peers.
  // Always emits exact 320-frame @ 48000 Hz stereo Int16LE packets with smooth monotonic sample-counted timestamps.
  let masterRmsEmitAt = 0;
  const pcmAccumInt16 = new Int16Array(sf.PCM_PACKET_FRAMES * 2);
  let pcmAccumFrames = 0;
  let pcmStreamClockMs = 0;
  let pcmLastFeedAt = 0;

  function resetMasterPcmClock() {
    pcmAccumFrames = 0;
    pcmStreamClockMs = 0;
    pcmLastFeedAt = 0;
  }

  function pushMasterPcm(rawBuffer, sampleRate = sf.DEFAULT_SAMPLE_RATE, captureDelayMs = PC_TAP_CAPTURE_LATENCY_MS, reportedMasterOutLatMs = 0) {
    if (mode !== 'master' || pcmBarrierHeld || !udp || slaves.size === 0 || !rawBuffer || !rawBuffer.byteLength) {
      if (pcmBarrierHeld || mode !== 'master') resetMasterPcmClock();
      return;
    }
    if (Number.isFinite(Number(reportedMasterOutLatMs)) && Number(reportedMasterOutLatMs) > 0) {
      const clampedLat = sf.clamp(Math.round(Number(reportedMasterOutLatMs)), 15, 220);
      if (Math.abs(clampedLat - localOutputLatencyMs) >= 2) {
        localOutputLatencyMs = clampedLat;
        masterNode.outputLatencyMs = clampedLat;
        recomputeMasterLatencyBudget(true);
      }
    }
    const buf = Buffer.isBuffer(rawBuffer)
      ? rawBuffer
      : Buffer.from(rawBuffer.buffer, rawBuffer.byteOffset || 0, rawBuffer.byteLength);
    const inFrames = Math.floor(buf.length / 4);
    if (inFrames <= 0) return;

    const inSr = Math.max(8000, Math.round(Number(sampleRate) || sf.DEFAULT_SAMPLE_RATE));
    const fs = sf.DEFAULT_SAMPLE_RATE; // Always 48000 Hz on wire
    let srcInt16;
    let totalFrames;

    if (inSr === fs) {
      totalFrames = inFrames;
      srcInt16 = new Int16Array(totalFrames * 2);
      for (let i = 0; i < totalFrames; i++) {
        srcInt16[i * 2] = buf.readInt16LE(i * 4);
        srcInt16[i * 2 + 1] = buf.readInt16LE(i * 4 + 2);
      }
    } else {
      // Defense-in-depth resampler if any caller sends non-48kHz PCM (e.g. 96k/192k/44.1k)
      const ratio = inSr / fs;
      totalFrames = Math.max(1, Math.floor(inFrames / ratio));
      srcInt16 = new Int16Array(totalFrames * 2);
      for (let i = 0; i < totalFrames; i++) {
        const pos = i * ratio;
        if (ratio > 1.05) {
          const s0 = Math.floor(pos);
          const s1 = Math.min(inFrames, Math.ceil(pos + ratio));
          let aL = 0, aR = 0, c = 0;
          for (let k = s0; k < s1; k++) {
            aL += buf.readInt16LE(k * 4);
            aR += buf.readInt16LE(k * 4 + 2);
            c++;
          }
          const inv = c > 0 ? (1 / c) : 1;
          srcInt16[i * 2] = Math.round(aL * inv);
          srcInt16[i * 2 + 1] = Math.round(aR * inv);
        } else {
          const k0 = Math.min(inFrames - 1, Math.floor(pos));
          const k1 = Math.min(inFrames - 1, k0 + 1);
          const frac = pos - k0;
          const l0 = buf.readInt16LE(k0 * 4), l1 = buf.readInt16LE(k1 * 4);
          const r0 = buf.readInt16LE(k0 * 4 + 2), r1 = buf.readInt16LE(k1 * 4 + 2);
          srcInt16[i * 2] = Math.round(l0 + (l1 - l0) * frac);
          srcInt16[i * 2 + 1] = Math.round(r0 + (r1 - r0) * frac);
        }
      }
    }

    const maxR = maxNodeRadius();
    const baseNow = nowMs();
    const safeCapDelay = sf.clamp(Number.isFinite(Number(captureDelayMs)) ? Number(captureDelayMs) : PC_TAP_CAPTURE_LATENCY_MS, 5, 110);
    // Exact wall-clock instant T0 when sample 0 of this block passed masterOutBus (before delayNode)
    const sample0MasterMs = baseNow - safeCapDelay;
    if (pcmStreamClockMs <= 0 || (baseNow - pcmLastFeedAt) > 120 || Math.abs(sample0MasterMs - pcmStreamClockMs) > 65) {
      pcmStreamClockMs = sample0MasterMs;
    } else if (baseNow - pcmLastFeedAt >= 6) {
      // Gently track real AudioContext clock without pulling backwards on back-to-back IPC flushes
      pcmStreamClockMs += (sample0MasterMs - pcmStreamClockMs) * 0.04;
    }
    pcmLastFeedAt = baseNow;

    let mSum = 0;
    const step = Math.max(1, Math.floor(totalFrames / 32));
    let mCount = 0;
    for (let i = 0; i < totalFrames; i += step) {
      const l = srcInt16[i * 2] / 32768;
      const r = srcInt16[i * 2 + 1] / 32768;
      mSum += (l * l + r * r) * 0.5;
      mCount++;
    }
    masterNode.level = masterNode.level * 0.55 + Math.sqrt(mSum / Math.max(1, mCount)) * 0.45;

    const pktDurMs = (sf.PCM_PACKET_FRAMES / fs) * 1000;
    const acousticBaseLeadMs = sf.TARGET_LEAD_MS + masterMaxOutLatMs;
    let srcOff = 0;
    while (srcOff < totalFrames) {
      const take = Math.min(sf.PCM_PACKET_FRAMES - pcmAccumFrames, totalFrames - srcOff);
      pcmAccumInt16.set(srcInt16.subarray(srcOff * 2, (srcOff + take) * 2), pcmAccumFrames * 2);
      pcmAccumFrames += take;
      srcOff += take;
      if (pcmAccumFrames >= sf.PCM_PACKET_FRAMES) {
        const seq = ++pcmSeq;
        const pktClockMs = pcmStreamClockMs;
        pcmStreamClockMs += pktDurMs;
        for (const s of slaves.values()) {
          if (s.status !== 'connected' || !s.address) continue;
          const w = sf.resolveSpatialWeights(s.role, s.x, s.y, maxR);
          if (s.subState.sampleRate !== fs) s.subState = sf.createSubFilterState(fs, 130);
          // Encode at unity gain (1.0); each peer applies its own sl.gain locally with smooth ramping (no gain^2 double scaling!)
          const { buffer: outPcm, rms } = sf.processNodePcmInt16(pcmAccumInt16, sf.PCM_PACKET_FRAMES, w, 1.0, s.subState);
          s.level = s.level * 0.55 + Math.min(1, rms * s.gain) * 0.45;
          // Target acoustic speaker time matches PC speakers: T0 + TARGET_LEAD_MS + masterMaxOutLatMs + effDelay!
          // Each slave subtracts its own real measured OS output latency so speakers emit in exact phase!
          const playAtMasterMs = pktClockMs + acousticBaseLeadMs + s.delayMs + w.autoHaasDelayMs;
          const pkt = sf.encodePcmPacket(sessionHash, seq, playAtMasterMs, fs, 2, 0, outPcm);
          udp.send(pkt, sf.SOUNDFIELD_PORT, s.address, () => {});
        }
        pcmAccumFrames = 0;
      }
    }

    if (baseNow - masterRmsEmitAt >= 180) {
      masterRmsEmitAt = baseNow;
      emitState(false);
    }
  }

  function respondInvite(accept) {
    if (!pendingInvite) return getSnapshot();
    const inv = pendingInvite;
    pendingInvite = null;
    if (inv.timer) clearTimeout(inv.timer);
    if (!accept) {
      sendCtrl(inv.masterAddr, { t: 'reject', sid: inv.sid, slaveId: identity().id, reason: '用户拒绝加入声场' });
      emitState(true);
      return getSnapshot();
    }
    acceptAsSlave(inv);
    return getSnapshot();
  }

  function acceptAsSlave(inv) {
    if (mode === 'master') dissolve();
    if (slaveSession) leaveSlaveSession(true, false);
    stopSlaveReconnectTimer();
    mode = 'slave';
    sessionId = inv.sid;
    sessionHash = sf.hashSessionId(inv.sid);
    lastJoinedSession = {
      sid: inv.sid,
      masterId: inv.masterId,
      masterName: inv.masterName || 'LxMine 设备',
      masterPlatform: inv.masterPlatform || 'unknown',
      masterAddr: inv.masterAddr,
      masterHttpPort: Number(inv.httpPort) || 0,
      at: nowMs(),
    };
    slaveSession = {
      sid: inv.sid,
      sessionHash,
      masterId: inv.masterId,
      masterName: inv.masterName || 'LxMine 设备',
      masterPlatform: inv.masterPlatform || 'unknown',
      masterAddr: inv.masterAddr,
      masterHttpPort: Number(inv.httpPort) || 0,
      role: inv.role || 'auto',
      x: inv.x || 0,
      y: inv.y || 0,
      gain: typeof inv.gain === 'number' ? inv.gain : 1.0,
      delayMs: typeof inv.delayMs === 'number' ? inv.delayMs : 0,
      preset: inv.preset || 'auto',
      clockOffsetMs: 0,
      rttMs: 0,
      playing: Boolean(inv.playing),
      song: normalizeSongObj(inv.song),
      audioUrl: inv.audioUrl || '',
      posMs: Number(inv.posMs) || 0,
      posAtMasterMs: Number(inv.posAtMasterMs) || nowMs(),
      lyricLine: '',
      lyricNext: '',
      lyricTrans: '',
      modeKind: inv.modeKind || 'pcm',
      syncState: 'checking',
      syncText: '正在加入声场并深度自检…',
      nodes: Array.isArray(inv.nodes) ? inv.nodes : [],
      lastMasterAt: nowMs(),
    };
    const idObj = identity();
    sendCtrl(inv.masterAddr, {
      t: 'accept',
      sid: inv.sid,
      slaveId: idObj.id,
      slaveName: idObj.name,
      slavePlatform: 'win32',
      baseLatencyMs: localOutputLatencyMs,
    });
    if (slaveReportTimer) clearInterval(slaveReportTimer);
    slaveReportTimer = setInterval(() => {
      if (mode !== 'slave' || !slaveSession) return;
      if (nowMs() - slaveSession.lastMasterAt > 15000) {
        // Keep lastJoinedSession so we seamlessly auto-rejoin when Wi-Fi / Leader comes back!
        leaveSlaveSession(false, true);
        return;
      }
      sendCtrl(slaveSession.masterAddr, {
        t: 'report',
        sid: slaveSession.sid,
        slaveId: identity().id,
        localGain: slaveSession.gain,
        outputLatencyMs: localOutputLatencyMs,
      });
    }, 2000);
    broadcastAll('soundfield-slave-start', {
      sid: slaveSession.sid,
      sampleRate: inv.sampleRate || sf.DEFAULT_SAMPLE_RATE,
      channels: inv.channels || 2,
    });
    emitState(true);
  }

  function tryEmitSlaveBarrierReady() {
    const sb = slavePendingBarrier;
    if (!sb || sb.sent || mode !== 'slave' || !slaveSession || !slaveSession.masterAddr) return;
    const pcmMode = sb.modeKind !== 'url';
    const probesReady = !pcmMode || sb.probePassed >= 4;
    if (!sb.rendererReady || !probesReady) return;
    sb.sent = true;
    if (sb.timer) clearTimeout(sb.timer);
    sendCtrl(slaveSession.masterAddr, {
      t: 'barrier-ready',
      sid: slaveSession.sid,
      barrierId: sb.id,
      deviceId: identity().id,
      ready: true,
      audioOk: Boolean(sb.rendererAudioOk && (!pcmMode || sb.probePassed >= 4)),
      probePassed: sb.probePassed,
      minSnrDb: Math.round(sb.minSnrDb * 10) / 10,
      modeKind: sb.modeKind,
      outputLatencyMs: sb.outputLatencyMs || localOutputLatencyMs,
      seekLatencyMs: sb.seekLatencyMs || 0,
    });
  }

  function handleRemoteCmd(msg) {
    if (mode !== 'master' || !msg || msg.sid !== sessionId) return;
    const action = String(msg.action || '');
    if (action === 'update-node') {
      const targetId = String(msg.targetId || '');
      const patch = Object.assign({}, msg.patch || {});
      if (msg.dragging) patch.dragging = true;
      updateNode(targetId, patch);
    } else if (action === 'apply-preset') {
      applyPreset(String(msg.presetId || 'auto'));
    } else if (action === 'invite') {
      try {
        inviteDevice(String(msg.deviceId || ''), {
          name: msg.name,
          platform: msg.platform,
          address: msg.address,
          ...(msg.opts || {}),
        });
      } catch (_) {}
    } else if (action === 'remove') {
      removeDevice(String(msg.targetId || ''));
    } else if (action === 'dissolve') {
      dissolve();
    } else if (action === 'chime') {
      triggerChime(String(msg.targetId || ''), String(msg.kind || 'locate'), Number(msg.leadMs) || 160);
    } else if (action === 'recheck') {
      triggerLightAlign(String(msg.reason || 'manual'));
    } else if (action === 'playback' || action === 'play-song') {
      broadcastAll('soundfield-remote-playback-cmd', msg);
    }
  }

  function handleCtrl(msg, remoteAddr) {
    if (!msg || !msg.t) return;
    const now = nowMs();

    if (msg.t === 'ping') {
      sendCtrl(remoteAddr, {
        t: 'pong',
        sid: msg.sid || '',
        seq: msg.seq || 0,
        t1: msg.t1 || 0,
        t2: now,
        t3: nowMs(),
        warmup: Boolean(msg.warmup),
        barrierId: Number(msg.barrierId) || 0,
        slaveId: identity().id,
      });
      if (mode === 'slave' && slaveSession && slaveSession.sid === msg.sid) {
        slaveSession.lastMasterAt = now;
      }
      return;
    }

    if (msg.t === 'pong' && mode === 'master' && msg.sid === sessionId) {
      const s = slaves.get(msg.slaveId) || Array.from(slaves.values()).find(item => item.address === remoteAddr);
      if (!s) return;
      s.lastSeen = now;
      if (remoteAddr) s.address = remoteAddr;

      // Returning offline / reconnecting peer replied to ping -> immediately auto-reinvite!
      if ((s.status === 'reconnecting' || s.status === 'inviting') && now - (s.lastReinviteAt || 0) >= 1200) {
        sendInviteToSlave(s, Boolean(s.wasConnected));
      }

      // Discard Wi-Fi wakeup warmup pings from clock math
      if (msg.warmup) return;

      const t4 = now;
      const rtt = Math.max(0, (t4 - Number(msg.t1 || 0)) - (Number(msg.t3 || 0) - Number(msg.t2 || 0)));
      const offset = ((Number(msg.t2 || 0) - Number(msg.t1 || 0)) + (Number(msg.t3 || 0) - t4)) / 2;

      if (activeBarrier && (Number(msg.barrierId) === activeBarrier.id || Number(msg.barrierId) === 0)) {
        if (!Array.isArray(s.barrierSamples)) s.barrierSamples = [];
        s.barrierSamples.push({ rtt, offset });
        if (s.barrierSamples.length > 20) s.barrierSamples.shift();
        let minRtt = Infinity;
        for (const sp of s.barrierSamples) if (sp.rtt < minRtt) minRtt = sp.rtt;
        const valid = s.barrierSamples.filter(sp => sp.rtt <= minRtt * 1.45 + 6.0);
        const byRtt = valid.slice().sort((a, b) => a.rtt - b.rtt).slice(0, Math.min(5, valid.length));
        if (byRtt.length > 0) {
          const byOff = byRtt.slice().sort((a, b) => a.offset - b.offset);
          const trimmed = byOff.length >= 3 ? byOff.slice(1, byOff.length - 1) : byOff;
          const medianOff = trimmed.reduce((a, b) => a + b.offset, 0) / trimmed.length;
          const spreadMs = byOff[byOff.length - 1].offset - byOff[0].offset;
          s.rttMs = byRtt[0].rtt;
          s.clockOffsetMs = medianOff;
          s.barrierSpreadMs = spreadMs;
          s.barrierLatencyOk = valid.length >= 4 && spreadMs <= BARRIER_SPREAD_LIMIT_MS;
          s.samples = byRtt.slice();
          evaluateBarrierProgress(activeBarrier.id);
        }
        return;
      }

      s.samples.push({ rtt, offset });
      if (s.samples.length > 10) s.samples.shift();
      // Min-RTT trimmed filtering cuts Wi-Fi jitter to ~1-3ms
      const best = s.samples.slice().sort((a, b) => a.rtt - b.rtt).slice(0, Math.min(4, s.samples.length));
      const byOff = best.slice().sort((a, b) => a.offset - b.offset);
      const trimmed = byOff.length >= 3 ? byOff.slice(1, byOff.length - 1) : byOff;
      const bestOffset = trimmed.reduce((a, b) => a + b.offset, 0) / trimmed.length;
      const bestRtt = best[0].rtt;
      s.rttMs = s.rttMs > 0 ? (s.rttMs * 0.65 + bestRtt * 0.35) : bestRtt;
      s.clockOffsetMs = s.samples.length <= 3 ? bestOffset : (s.clockOffsetMs * 0.78 + bestOffset * 0.22);
      return;
    }

    if (msg.t === 'rejoin' && mode === 'master') {
      const devId = String(msg.slaveId || '');
      if (!devId) return;
      const existing = slaves.get(devId);
      const trusted = Boolean(lanSync?.verifyTrustToken?.(devId, String(msg.trustToken || '')));
      if (!existing && !trusted) return;
      if (existing) {
        if (remoteAddr) existing.address = remoteAddr;
        if (msg.slaveName) existing.name = String(msg.slaveName);
        if (msg.slavePlatform) existing.platform = String(msg.slavePlatform);
        if (typeof msg.baseLatencyMs === 'number' && msg.baseLatencyMs > 0) {
          existing.outputLatencyMs = sf.clamp(msg.baseLatencyMs, 15, 240);
        }
        existing.lastSeen = now;
        existing.wasConnected = true;
        sendInviteToSlave(existing, true);
        emitState(true);
      } else if (msg.sid === sessionId && remoteAddr) {
        try {
          inviteDevice(devId, {
            name: String(msg.slaveName || 'LxMine 设备'),
            platform: String(msg.slavePlatform || 'unknown'),
            address: remoteAddr,
          });
        } catch (_) {}
      }
      return;
    }

    if (msg.t === 'cmd') {
      handleRemoteCmd(msg);
      return;
    }

    if (msg.t === 'invite') {
      const masterId = String(msg.masterId || '');
      if (!masterId || masterId === identity().id) return;
      const sid = String(msg.sid || '');
      const trusted = Boolean(lanSync?.verifyTrustToken?.(masterId, String(msg.trustToken || '')));
      const sameRecentSession = Boolean(
        lastJoinedSession &&
        (lastJoinedSession.sid === sid ||
          (msg.reconnect && lastJoinedSession.masterId === masterId && (now - lastJoinedSession.at) < LAST_SESSION_TTL_MS))
      );

      // Already connected in this exact session: refresh master address & ack without interrupting audio!
      if (mode === 'slave' && slaveSession && slaveSession.sid === sid) {
        slaveSession.masterAddr = remoteAddr;
        slaveSession.lastMasterAt = now;
        if (Array.isArray(msg.nodes) && msg.nodes.length > 0) slaveSession.nodes = msg.nodes;
        const idObj = identity();
        sendCtrl(remoteAddr, {
          t: 'accept',
          sid,
          slaveId: idObj.id,
          slaveName: idObj.name,
          slavePlatform: 'win32',
          baseLatencyMs: localOutputLatencyMs,
        });
        emitState(true);
        return;
      }

      const inv = {
        sid,
        masterId,
        masterName: String(msg.masterName || 'LxMine 设备'),
        masterPlatform: String(msg.masterPlatform || 'unknown'),
        masterAddr: remoteAddr,
        httpPort: Number(msg.httpPort) || 0,
        role: sf.ROLES.includes(msg.role) ? msg.role : 'auto',
        x: Number(msg.x) || 0,
        y: Number(msg.y) || 0,
        gain: typeof msg.gain === 'number' ? msg.gain : 1.0,
        delayMs: typeof msg.delayMs === 'number' ? msg.delayMs : 0,
        preset: String(msg.preset || 'auto'),
        sampleRate: Number(msg.sampleRate) || sf.DEFAULT_SAMPLE_RATE,
        channels: Number(msg.channels) || 2,
        playing: Boolean(msg.playing),
        posMs: Number(msg.posMs) || 0,
        posAtMasterMs: Number(msg.posAtMasterMs) || now,
        audioUrl: String(msg.audioUrl || ''),
        song: normalizeSongObj(msg.song),
        modeKind: msg.modeKind || 'pcm',
        nodes: Array.isArray(msg.nodes) ? msg.nodes : [],
      };
      if (trusted || sameRecentSession) {
        acceptAsSlave(inv);
      } else {
        if (pendingInvite?.timer) clearTimeout(pendingInvite.timer);
        inv.timer = setTimeout(() => {
          if (pendingInvite && pendingInvite.sid === inv.sid) {
            pendingInvite = null;
            emitState(true);
          }
        }, 45000);
        pendingInvite = inv;
        emitState(true);
      }
      return;
    }

    if (msg.t === 'accept' && mode === 'master' && msg.sid === sessionId) {
      const s = slaves.get(String(msg.slaveId || ''));
      if (!s) return;
      const wasAlreadyConnected = s.status === 'connected';
      s.status = 'connected';
      s.wasConnected = true;
      s.lastSeen = now;
      if (remoteAddr) s.address = remoteAddr;
      if (msg.slaveName) s.name = String(msg.slaveName);
      if (msg.slavePlatform) s.platform = String(msg.slavePlatform);
      if (typeof msg.baseLatencyMs === 'number' && msg.baseLatencyMs > 0) {
        s.outputLatencyMs = sf.clamp(msg.baseLatencyMs, 15, 220);
      }
      broadcastStateToAllSlaves();
      if (!wasAlreadyConnected) {
        triggerSyncBarrier('topology');
      }
      return;
    }

    if (msg.t === 'reject' && mode === 'master' && msg.sid === sessionId) {
      const id = String(msg.slaveId || '');
      slaves.delete(id);
      if (slaves.size === 0) dissolve();
      else {
        broadcastStateToAllSlaves();
        emitState(true);
      }
      return;
    }

    if (msg.t === 'leave') {
      if (mode === 'master' && msg.sid === sessionId) {
        slaves.delete(String(msg.senderId || ''));
        if (slaves.size === 0) dissolve();
        else {
          broadcastStateToAllSlaves();
          triggerSyncBarrier('topology');
        }
      } else if (mode === 'slave' && slaveSession && slaveSession.sid === msg.sid) {
        leaveSlaveSession(false);
      }
      return;
    }

    if (msg.t === 'barrier-prepare' && mode === 'slave' && slaveSession && msg.sid === slaveSession.sid) {
      slaveSession.lastMasterAt = now;
      slaveSession.syncState = 'checking';
      slaveSession.syncText = '深度自检中：检测音质与延迟…';
      if (msg.modeKind) slaveSession.modeKind = String(msg.modeKind);
      if (msg.preset) slaveSession.preset = String(msg.preset);
      if (Array.isArray(msg.nodes) && msg.nodes.length > 0) slaveSession.nodes = msg.nodes;
      if (msg.song !== undefined) slaveSession.song = normalizeSongObj(msg.song);
      if (typeof msg.url === 'string' && msg.url) slaveSession.audioUrl = msg.url;
      if (typeof msg.targetPosMs === 'number') slaveSession.posMs = msg.targetPosMs;
      slaveSession.playing = false;

      // Sync our own node params from topology if present
      const myNode = Array.isArray(slaveSession.nodes)
        ? slaveSession.nodes.find(n => n.id === identity().id)
        : null;
      if (myNode) {
        slaveSession.x = Number(myNode.x) || slaveSession.x;
        slaveSession.y = Number(myNode.y) || slaveSession.y;
        slaveSession.role = sf.ROLES.includes(myNode.role) ? myNode.role : slaveSession.role;
        slaveSession.gain = typeof myNode.gain === 'number' ? myNode.gain : slaveSession.gain;
        slaveSession.delayMs = typeof myNode.effectiveDelayMs === 'number' ? myNode.effectiveDelayMs : slaveSession.delayMs;
      }

      if (slavePendingBarrier && slavePendingBarrier.timer) clearTimeout(slavePendingBarrier.timer);
      const bid = Number(msg.barrierId) || 0;
      const mk = slaveSession.modeKind || 'pcm';
      slavePendingBarrier = {
        id: bid,
        modeKind: mk,
        rendererReady: false,
        rendererAudioOk: false,
        probePassed: 0,
        probeFailed: 0,
        minSnrDb: 99,
        outputLatencyMs: localOutputLatencyMs,
        seekLatencyMs: 0,
        sent: false,
        timer: setTimeout(() => {
          const sb = slavePendingBarrier;
          if (!sb || sb.id !== bid || sb.sent || mode !== 'slave' || !slaveSession) return;
          sb.sent = true;
          const pcmMode = sb.modeKind !== 'url';
          sendCtrl(slaveSession.masterAddr, {
            t: 'barrier-ready',
            sid: slaveSession.sid,
            barrierId: sb.id,
            deviceId: identity().id,
            ready: true,
            audioOk: Boolean(sb.rendererAudioOk && (!pcmMode || sb.probePassed >= 2)),
            probePassed: sb.probePassed,
            minSnrDb: sb.minSnrDb < 90 ? Math.round(sb.minSnrDb * 10) / 10 : 0,
            modeKind: sb.modeKind,
            outputLatencyMs: sb.outputLatencyMs || localOutputLatencyMs,
            seekLatencyMs: sb.seekLatencyMs || 0,
          });
        }, mk === 'url' ? 1750 : 980),
      };

      broadcastAll('soundfield-slave-barrier-prepare', {
        sid: msg.sid,
        barrierId: bid,
        modeKind: mk,
        wantPlaying: Boolean(msg.wantPlaying),
        targetPosMs: Number(msg.targetPosMs) || 0,
        url: String(msg.url || slaveSession.audioUrl || ''),
        role: slaveSession.role,
        x: slaveSession.x,
        y: slaveSession.y,
        gain: slaveSession.gain,
        delayMs: slaveSession.delayMs,
        song: slaveSession.song,
      });
      emitState(true);
      return;
    }

    if (msg.t === 'barrier-ready' && mode === 'master' && msg.sid === sessionId) {
      const b = activeBarrier;
      if (!b || Number(msg.barrierId) !== b.id) return;
      const devId = String(msg.deviceId || '');
      if (devId) {
        b.readyIds.add(devId);
        if (msg.audioOk !== false) b.audioOkIds.add(devId);
        const lat = Number(msg.outputLatencyMs);
        if (Number.isFinite(lat) && lat > 0) {
          b.latencies.set(devId, sf.clamp(lat, 15, 240));
          const sl = slaves.get(devId);
          if (sl) sl.outputLatencyMs = sf.clamp(lat, 15, 240);
        }
      }
      evaluateBarrierProgress(b.id);
      return;
    }

    if (msg.t === 'barrier-commit' && mode === 'slave' && slaveSession && msg.sid === slaveSession.sid) {
      if (slavePendingBarrier && slavePendingBarrier.timer) clearTimeout(slavePendingBarrier.timer);
      slavePendingBarrier = null;
      slaveSession.lastMasterAt = now;
      if (typeof msg.clockOffsetMs === 'number') slaveSession.clockOffsetMs = msg.clockOffsetMs;
      if (typeof msg.delayMs === 'number') slaveSession.delayMs = msg.delayMs;
      slaveSession.syncState = 'synced';
      slaveSession.syncText = '音质与延迟自检通过 · 已同步';
      slaveSession.playing = Boolean(msg.wantPlaying);
      slaveSession.posMs = Number(msg.targetPosMs) || 0;
      slaveSession.posAtMasterMs = Number(msg.startAtMasterMs) || now;
      broadcastAll('soundfield-slave-barrier-commit', {
        sid: msg.sid,
        barrierId: Number(msg.barrierId) || 0,
        modeKind: String(msg.modeKind || slaveSession.modeKind || 'pcm'),
        wantPlaying: Boolean(msg.wantPlaying),
        targetPosMs: Number(msg.targetPosMs) || 0,
        startAtMasterMs: Number(msg.startAtMasterMs) || now,
        maxOutputLatencyMs: Number(msg.maxOutputLatencyMs) || 80,
        clockOffsetMs: slaveSession.clockOffsetMs || 0,
        delayMs: slaveSession.delayMs || 0,
        gain: slaveSession.gain,
        role: slaveSession.role,
        x: slaveSession.x,
        y: slaveSession.y,
      });
      emitState(true);
      return;
    }

    if (msg.t === 'state' && mode === 'slave' && slaveSession && msg.sid === slaveSession.sid) {
      slaveSession.lastMasterAt = now;
      if (typeof msg.playing === 'boolean') slaveSession.playing = msg.playing;
      if (typeof msg.httpPort === 'number' && msg.httpPort > 0) slaveSession.masterHttpPort = msg.httpPort;
      if (typeof msg.role === 'string') slaveSession.role = msg.role;
      if (typeof msg.x === 'number') slaveSession.x = msg.x;
      if (typeof msg.y === 'number') slaveSession.y = msg.y;
      if (typeof msg.gain === 'number') slaveSession.gain = sf.clamp(msg.gain, 0, 1.5);
      if (typeof msg.delayMs === 'number') slaveSession.delayMs = msg.delayMs;
      if (typeof msg.clockOffsetMs === 'number') slaveSession.clockOffsetMs = msg.clockOffsetMs;
      if (typeof msg.rttMs === 'number') slaveSession.rttMs = msg.rttMs;
      if (typeof msg.preset === 'string') slaveSession.preset = msg.preset;
      if (typeof msg.modeKind === 'string') slaveSession.modeKind = msg.modeKind;
      if (typeof msg.syncState === 'string') slaveSession.syncState = msg.syncState;
      if (typeof msg.syncText === 'string') slaveSession.syncText = msg.syncText;
      if (Array.isArray(msg.nodes) && msg.nodes.length > 0) slaveSession.nodes = msg.nodes;
      if (msg.song !== undefined) slaveSession.song = normalizeSongObj(msg.song);
      if (typeof msg.audioUrl === 'string' && msg.audioUrl) slaveSession.audioUrl = msg.audioUrl;
      if (typeof msg.posMs === 'number') slaveSession.posMs = msg.posMs;
      if (typeof msg.posAtMasterMs === 'number') slaveSession.posAtMasterMs = msg.posAtMasterMs;
      if (typeof msg.lyricLine === 'string') slaveSession.lyricLine = msg.lyricLine;
      if (typeof msg.lyricNext === 'string') slaveSession.lyricNext = msg.lyricNext;
      if (typeof msg.lyricTrans === 'string') slaveSession.lyricTrans = msg.lyricTrans;
      emitState(false);
      return;
    }

    if (msg.t === 'sync-url' && mode === 'slave' && slaveSession && msg.sid === slaveSession.sid) {
      slaveSession.lastMasterAt = now;
      slaveSession.modeKind = 'url';
      if (typeof msg.clockOffsetMs === 'number') slaveSession.clockOffsetMs = msg.clockOffsetMs;
      if (msg.song) slaveSession.song = normalizeSongObj(msg.song);
      if (typeof msg.playing === 'boolean') slaveSession.playing = msg.playing;
      if (typeof msg.httpPort === 'number' && msg.httpPort > 0) slaveSession.masterHttpPort = msg.httpPort;
      if (typeof msg.posMs === 'number') slaveSession.posMs = msg.posMs;
      if (typeof msg.playAtMasterMs === 'number') slaveSession.posAtMasterMs = msg.playAtMasterMs;
      broadcastAll('soundfield-slave-sync-url', {
        sid: msg.sid,
        url: String(msg.url || ''),
        playing: Boolean(msg.playing),
        posMs: Number(msg.posMs) || 0,
        playAtMasterMs: Number(msg.playAtMasterMs) || now,
        clockOffsetMs: slaveSession.clockOffsetMs || 0,
        role: slaveSession.role,
        x: slaveSession.x,
        y: slaveSession.y,
        gain: slaveSession.gain,
        delayMs: slaveSession.delayMs,
        song: slaveSession.song,
        isHeartbeat: true,
      });
      emitState(false);
      return;
    }

    if (msg.t === 'chime' && mode === 'slave' && slaveSession && msg.sid === slaveSession.sid) {
      slaveSession.lastMasterAt = now;
      const offset = typeof msg.clockOffsetMs === 'number' ? msg.clockOffsetMs : (slaveSession.clockOffsetMs || 0);
      const targetLocalMs = Number(msg.playAtMasterMs || now) + offset;
      const waitMs = sf.clamp(targetLocalMs - nowMs(), 0, 1200);
      broadcastAll('soundfield-play-chime', { kind: msg.kind || 'locate', delayMs: waitMs });
      return;
    }

    if (msg.t === 'report' && mode === 'master' && msg.sid === sessionId) {
      const s = slaves.get(String(msg.slaveId || ''));
      if (s) {
        s.lastSeen = now;
        if (typeof msg.outputLatencyMs === 'number' && msg.outputLatencyMs > 0) {
          const nextLat = sf.clamp(Math.round(msg.outputLatencyMs), 15, 280);
          if (Math.abs(nextLat - (s.outputLatencyMs || 0)) >= 2) {
            s.outputLatencyMs = nextLat;
            recomputeMasterLatencyBudget(true);
          }
        }
      }
    }
  }

  function handleMessage(buf, rinfo) {
    const remoteAddr = String(rinfo?.address || '').replace(/^::ffff:/, '');
    if (!buf || buf.length < 6) return;
    if (buf[0] === 0x4C && buf[1] === 0x58 && buf[2] === 0x53 && buf[3] === 0x46) {
      const ctrl = sf.decodeCtrlPacket(buf);
      if (ctrl) handleCtrl(ctrl, remoteAddr);
      return;
    }
    if (buf[0] === 0x4C && buf[1] === 0x58 && buf[2] === 0x50 && buf[3] === 0x41) {
      if (mode !== 'slave' || !slaveSession) return;
      const pkt = sf.decodePcmPacket(buf);
      if (!pkt || pkt.sessionHash !== slaveSession.sessionHash) return;
      slaveSession.lastMasterAt = nowMs();
      slaveSession.modeKind = 'pcm';
      // Intercept silent 48kHz quadrature audio-quality probe packets (NEVER sent to speakers!)
      if ((pkt.flags & sf.PCM_FLAG_PROBE) !== 0) {
        if (slavePendingBarrier && !slavePendingBarrier.sent) {
          const check = sf.verifyProbePcmInt16(pkt.pcm, pkt.sampleRate, pkt.channels, pkt.seq);
          if (check.ok) {
            slavePendingBarrier.probePassed += 1;
            if (check.snrDb < slavePendingBarrier.minSnrDb) slavePendingBarrier.minSnrDb = check.snrDb;
            tryEmitSlaveBarrierReady();
          } else {
            slavePendingBarrier.probeFailed += 1;
          }
        }
        return;
      }
      const targetLocalMs = pkt.playAtMasterMs + (slaveSession.clockOffsetMs || 0);
      slavePcmBatch.push({
        seq: pkt.seq,
        targetLocalMs,
        sampleRate: pkt.sampleRate,
        channels: pkt.channels,
        flags: pkt.flags,
        pcm: Uint8Array.from(pkt.pcm),
      });
      if (slavePcmBatch.length >= 4) {
        flushSlavePcmBatch();
      } else if (!slavePcmBatchTimer) {
        slavePcmBatchTimer = setTimeout(flushSlavePcmBatch, 18);
      }
    }
  }

  function saveCurrentRoomPreset(name) {
    const label = String(name || '').trim() || `声场方案 ${roomPresets.length + 1}`;
    const snap = getSnapshot();
    const item = {
      id: `sfp-${Date.now().toString(36)}`,
      name: label,
      preset: snap.preset,
      savedAt: nowMs(),
      nodes: snap.nodes.map(n => ({
        id: n.id,
        name: n.name,
        platform: n.platform,
        isSelf: n.isSelf,
        x: n.x,
        y: n.y,
        role: n.role,
        gain: n.gain,
        delayMs: n.delayMs,
      })),
    };
    roomPresets = [item, ...roomPresets.filter(p => p.name !== label)].slice(0, 16);
    saveRoomPresets();
    emitState(true);
    return getSnapshot();
  }

  function deleteRoomPreset(presetId) {
    roomPresets = roomPresets.filter(p => p.id !== presetId);
    saveRoomPresets();
    emitState(true);
    return getSnapshot();
  }

  function applyRoomPreset(presetId) {
    const saved = roomPresets.find(p => p.id === presetId);
    if (!saved) throw new Error('未找到该房间方案');
    if (mode === 'slave') {
      sendPeerCmd({ action: 'apply-preset', presetId: saved.preset || 'auto' });
      return { snapshot: getSnapshot(), invited: 0 };
    }
    activePreset = saved.preset || 'auto';
    const idObj = identity();
    let invited = 0;
    for (const node of saved.nodes || []) {
      if (node.isSelf || node.id === idObj.id) {
        masterNode.x = sf.clamp(node.x, -1, 1);
        masterNode.y = sf.clamp(node.y, -1, 1);
        masterNode.role = sf.ROLES.includes(node.role) ? node.role : 'auto';
        masterNode.gain = sf.clamp(node.gain, 0, 1.5);
        masterNode.delayMs = sf.clamp(node.delayMs, -180, 180);
      } else {
        const online = findLanDevice(node.id);
        if (online) {
          try {
            inviteDevice(node.id, node);
            invited++;
          } catch (_) {}
        }
      }
    }
    broadcastStateToAllSlaves();
    emitState(true);
    return { snapshot: getSnapshot(), invited };
  }

  function start() {
    if (started) return;
    started = true;
    try {
      udp = dgram.createSocket({ type: 'udp4', reuseAddr: true });
      udp.on('error', () => {});
      udp.on('message', handleMessage);
      udp.bind(sf.SOUNDFIELD_PORT);
    } catch (_) {
      udp = null;
    }
  }

  function stop() {
    dissolve();
    started = false;
    if (udp) {
      try { udp.close(); } catch (_) {}
      udp = null;
    }
  }

  function registerIpc(trusted) {
    const handle = (ch, fn) => {
      ipcMain.handle('soundfield-' + ch, (event, ...args) => {
        if (!trusted(event)) throw new Error('不受信任的调用页面');
        return fn(...args);
      });
    };
    handle('state', () => getSnapshot());
    handle('invite', (deviceId, opts) => inviteDevice(String(deviceId || ''), opts || {}));
    handle('remove', (deviceId) => removeDevice(String(deviceId || '')));
    handle('dissolve', () => dissolve());
    handle('update-node', (deviceId, patch) => updateNode(String(deviceId || ''), patch || {}));
    handle('set-preset', (presetId) => applyPreset(String(presetId || 'auto')));
    handle('chime', (deviceId, kind, leadMs) => triggerChime(String(deviceId || ''), String(kind || 'locate'), Number(leadMs) || 160));
    handle('respond-invite', (accept) => respondInvite(accept === true));
    handle('leave-slave', () => {
      if (mode === 'slave') leaveSlaveSession(true);
      else if (mode === 'master') dissolve();
      return getSnapshot();
    });
    handle('set-slave-gain', (gain) => {
      if (slaveSession) {
        slaveSession.gain = sf.clamp(Number(gain) || 1, 0, 1.5);
        sendPeerCmd({ action: 'update-node', targetId: identity().id, patch: { gain: slaveSession.gain } });
        emitState(true);
      }
      return getSnapshot();
    });
    handle('recheck', (reason) => {
      triggerLightAlign(String(reason || 'manual'));
      return getSnapshot();
    });
    handle('fetch-leader-lyrics', () => fetchLeaderLyrics());
    handle('remote-playback', (op, posMs) => {
      if (mode === 'slave' && slaveSession) {
        sendPeerCmd({ action: 'playback', op: String(op || 'toggle'), posMs: Number(posMs) || 0 });
        return { forwarded: true };
      }
      return { forwarded: false };
    });
    handle('remote-play-song', (song) => {
      if (mode === 'slave' && slaveSession) {
        sendPeerCmd({ action: 'play-song', song: normalizeSongObj(song) });
        return { forwarded: true };
      }
      return { forwarded: false };
    });
    handle('save-room-preset', (name) => saveCurrentRoomPreset(name));
    handle('delete-room-preset', (id) => deleteRoomPreset(String(id || '')));
    handle('apply-room-preset', (id) => applyRoomPreset(String(id || '')));
    handle('detect-chirp', (samples, sampleRate) => {
      const f32 = samples instanceof Float32Array ? samples : new Float32Array(samples || []);
      return sf.detectChirpArrival(f32, Number(sampleRate) || sf.DEFAULT_SAMPLE_RATE, 4);
    });

    ipcMain.on('soundfield-master-pcm', (event, payload) => {
      if (!trusted(event) || !payload || !payload.pcm) return;
      pushMasterPcm(
        payload.pcm,
        payload.sampleRate || sf.DEFAULT_SAMPLE_RATE,
        payload.captureDelayMs,
        payload.outputLatencyMs,
      );
    });
    ipcMain.on('soundfield-master-latency', (event, payload) => {
      if (!trusted(event) || !payload) return;
      const lat = Number(payload.outputLatencyMs);
      if (Number.isFinite(lat) && lat > 0) {
        localOutputLatencyMs = sf.clamp(Math.round(lat), 15, 220);
        masterNode.outputLatencyMs = localOutputLatencyMs;
        recomputeMasterLatencyBudget(true);
      }
    });
    ipcMain.on('soundfield-playback-meta', (event, meta) => {
      if (!trusted(event) || !meta) return;
      updatePlaybackMeta(meta);
    });
    ipcMain.on('soundfield-barrier-ready-local', (event, payload) => {
      if (!trusted(event) || !payload) return;
      const lat = Number(payload.outputLatencyMs);
      if (Number.isFinite(lat) && lat > 0) localOutputLatencyMs = sf.clamp(lat, 15, 220);
      if (mode === 'slave' && slaveSession && slaveSession.masterAddr) {
        const bid = Number(payload.barrierId) || 0;
        if (slavePendingBarrier && slavePendingBarrier.id === bid) {
          slavePendingBarrier.rendererReady = true;
          slavePendingBarrier.rendererAudioOk = payload.audioOk !== false;
          slavePendingBarrier.outputLatencyMs = localOutputLatencyMs;
          slavePendingBarrier.seekLatencyMs = Number(payload.seekLatencyMs) || 0;
          tryEmitSlaveBarrierReady();
        } else {
          sendCtrl(slaveSession.masterAddr, {
            t: 'barrier-ready',
            sid: slaveSession.sid,
            barrierId: bid,
            deviceId: identity().id,
            ready: true,
            audioOk: payload.audioOk !== false,
            modeKind: String(payload.modeKind || slaveSession.modeKind || 'pcm'),
            outputLatencyMs: localOutputLatencyMs,
            seekLatencyMs: Number(payload.seekLatencyMs) || 0,
          });
        }
      }
    });
  }

  return {
    start,
    stop,
    registerIpc,
    getSnapshot,
    getLeaderLyricsPayload,
    dissolve,
  };
}

module.exports = { createSoundfieldManager };
