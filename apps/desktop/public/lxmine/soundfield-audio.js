(function () {
  'use strict';

  const DEFAULT_SR = 48000;

  let masterAttached = null;
  let isMasterActive = false;
  let masterBarrierHeld = false;
  let currentMasterNode = null;
  let lastMasterSnapshot = null;
  let currentLeadMs = 180;
  let masterLatencyCompMs = 0;

  // Continuous SPSC ring buffer + fractional linear-interpolation PLL for glitch-free Windows slave PCM
  const SLAVE_RING_FRAMES = 32768; // ~682ms @ 48kHz (power of 2)
  const SLAVE_RING_MASK = SLAVE_RING_FRAMES - 1;
  const SLAVE_PROC_FRAMES = 1024; // ~21.33ms @ 48kHz (glitch-free on Windows WASAPI/Electron main thread)
  let lastAppliedMasterDelaySec = -1;
  let urlCommitGraceUntil = 0;
  let urlLastSeekAt = 0;
  let urlSmoothedRate = 1.0;
  let slaveCtx = null;
  let slaveGain = null;
  let slaveProc = null;
  let slaveRingL = new Float32Array(SLAVE_RING_FRAMES);
  let slaveRingR = new Float32Array(SLAVE_RING_FRAMES);
  let slaveRingRead = 0;
  let slaveRingReadFrac = 0;
  let slaveRingWrite = 0;
  let slaveRingPrimed = false;
  let slaveRingDrain = false;
  let slaveRingStartMs = 0;
  let slaveTargetFillFrames = 0; // Snapped to exact desiredFill on first prime packet (never hardcoded 6400!)
  let slavePllRate = 1.0;
  let slaveLastOutL = 0;
  let slaveLastOutR = 0;
  let slaveReorderMap = new Map();
  let slaveExpectedSeq = 0;
  let slaveBarrierHold = false;
  let slaveActive = false;
  let slaveLocalGain = 1.0;
  let slaveBarrierAcceptAfterMs = 0;

  // Fallback sync-url player (used when HarmonyOS is audio leader)
  let urlAudio = null;
  let urlCtx = null;
  let urlSource = null;
  let urlOutGain = null;
  let urlLL = null, urlRL = null, urlLR = null, urlRR = null;
  let urlCurrentSrc = '';
  let urlSyncTimer = null;
  let urlCommitTimer = null;
  let urlLastSync = null;
  let urlLastBarrierId = 0;

  let chimeCtx = null;

  function clamp(v, lo, hi) {
    const n = Number(v);
    if (!Number.isFinite(n)) return lo;
    return Math.max(lo, Math.min(hi, n));
  }

  function measureOutputLatencyMs(ctx) {
    const target = ctx || slaveCtx || (masterAttached && masterAttached.ctx) || urlCtx;
    if (target) {
      const base = Number(target.baseLatency) || 0.012;
      const out = Number(target.outputLatency) || 0.026;
      const total = Math.round((base + out) * 1000);
      if (Number.isFinite(total) && total >= 15 && total <= 220) return total;
    }
    return 38;
  }

  function resolveWeightsLocal(role, x, y) {
    const r = String(role || 'auto');
    if (r === 'left') return { ll: 1, lr: 0, rl: 1, rr: 0, subLowPass: false };
    if (r === 'right') return { ll: 0, lr: 1, rl: 0, rr: 1, subLowPass: false };
    if (r === 'center') return { ll: 0.65, lr: 0.65, rl: 0.65, rr: 0.65, subLowPass: false };
    if (r === 'sub') return { ll: 0.72, lr: 0.72, rl: 0.72, rr: 0.72, subLowPass: true };
    if (r === 'surround') return { ll: 0.62, lr: -0.38, rl: -0.38, rr: 0.62, subLowPass: false };
    if (r === 'full') return { ll: 1, lr: 0, rl: 0, rr: 1, subLowPass: false };
    const nx = clamp(x, -1, 1);
    const ny = clamp(y, -1, 1);
    const pan = clamp(nx * 1.18, -1, 1);
    const angle = ((pan + 1) * Math.PI) / 4;
    const wL = Math.cos(angle);
    const wR = Math.sin(angle);
    if (ny > 0.28) return { ll: wL * 0.85 + 0.18, lr: wR * 0.55 - 0.18, rl: wL * 0.55 - 0.18, rr: wR * 0.85 + 0.18, subLowPass: false };
    if (Math.abs(nx) < 0.16 && ny < -0.12) return { ll: 0.78, lr: 0.36, rl: 0.36, rr: 0.78, subLowPass: false };
    if (nx <= -0.35) return { ll: Math.min(1, wL * 1.15), lr: wR * 0.35, rl: Math.min(1, wL * 1.05), rr: wR * 0.45, subLowPass: false };
    if (nx >= 0.35) return { ll: wL * 0.45, lr: Math.min(1, wR * 1.05), rl: wL * 0.35, rr: Math.min(1, wR * 1.15), subLowPass: false };
    return { ll: wL * 1.12, lr: wR * 0.28, rl: wL * 0.28, rr: wR * 1.12, subLowPass: false };
  }

  function applyMatrixToGains(g, weights, gainVal, now) {
    if (!g) return;
    const t = now != null ? now : g.ctx.currentTime;
    const w = weights || { ll: 1, lr: 0, rl: 0, rr: 1, subLowPass: false };
    const outG = clamp(gainVal == null ? 1 : gainVal, 0, 1.5);
    const ll = Number.isFinite(w.ll) ? w.ll : 1;
    const lr = Number.isFinite(w.lr) ? w.lr : 0;
    const rl = Number.isFinite(w.rl) ? w.rl : 0;
    const rr = Number.isFinite(w.rr) ? w.rr : 1;
    const isSub = Boolean(w.subLowPass || w.sub);
    g.ll.gain.setTargetAtTime(ll, t, 0.02);
    g.rl.gain.setTargetAtTime(lr, t, 0.02);
    g.lr.gain.setTargetAtTime(rl, t, 0.02);
    g.rr.gain.setTargetAtTime(rr, t, 0.02);
    if (g.subWet && g.dryPass) {
      g.subWet.gain.setTargetAtTime(isSub ? 1.35 : 0, t, 0.02);
      g.dryPass.gain.setTargetAtTime(isSub ? 0 : 1, t, 0.02);
    }
    if (g.outGain) g.outGain.gain.setTargetAtTime(outG, t, 0.02);
  }

  function attachMasterGraph(ctx, masterOutBus) {
    if (!ctx || !masterOutBus) return null;
    if (masterAttached && masterAttached.ctx === ctx) return masterAttached;

    const delayNode = ctx.createDelay(0.65);
    delayNode.delayTime.value = 0;

    const splitter = ctx.createChannelSplitter(2);
    const merger = ctx.createChannelMerger(2);
    const ll = ctx.createGain(); ll.gain.value = 1;
    const rl = ctx.createGain(); rl.gain.value = 0;
    const lr = ctx.createGain(); lr.gain.value = 0;
    const rr = ctx.createGain(); rr.gain.value = 1;

    const dryPass = ctx.createGain(); dryPass.gain.value = 1;
    const subLp1 = ctx.createBiquadFilter(); subLp1.type = 'lowpass'; subLp1.frequency.value = 130; subLp1.Q.value = 0.7071;
    const subLp2 = ctx.createBiquadFilter(); subLp2.type = 'lowpass'; subLp2.frequency.value = 130; subLp2.Q.value = 0.7071;
    const subWet = ctx.createGain(); subWet.gain.value = 0;
    const outGain = ctx.createGain(); outGain.gain.value = 1;

    masterOutBus.connect(delayNode);
    delayNode.connect(splitter);
    splitter.connect(ll, 0); splitter.connect(lr, 0);
    splitter.connect(rl, 1); splitter.connect(rr, 1);
    ll.connect(merger, 0, 0); rl.connect(merger, 0, 0);
    lr.connect(merger, 0, 1); rr.connect(merger, 0, 1);

    merger.connect(dryPass); dryPass.connect(outGain);
    merger.connect(subLp1); subLp1.connect(subLp2); subLp2.connect(subWet); subWet.connect(outGain);
    outGain.connect(ctx.destination);

    const srcSr = Math.max(8000, Math.round(Number(ctx.sampleRate) || DEFAULT_SR));
    const tapBufSize = srcSr > 96000 ? 4096 : (srcSr > 50000 ? 2048 : 1024);
    const tapNode = ctx.createScriptProcessor(tapBufSize, 2, 2);
    const silentSink = ctx.createGain();
    silentSink.gain.value = 0;

    // Resample any host WASAPI sampleRate (44.1k / 48k / 96k / 192k!) -> exact 48000 Hz stereo Int16LE,
    // packed into exact 640-frame (2 x 320 = 13.33ms) blocks with exact sample-0 captureDelayMs!
    const OUT_SR = DEFAULT_SR;
    const TX_BLOCK_FRAMES = 1280; // 4 x 320 = 26.67ms (~37.5 IPCs/sec, half IPC load vs 640)
    const txInt16 = new Int16Array(TX_BLOCK_FRAMES * 2);
    let txFillFrames = 0;
    let rsPhase = 0;
    let rsPrevL = 0;
    let rsPrevR = 0;
    let rsWasActive = false;

    const flushTxBlock = (remainingInputMs) => {
      if (txFillFrames <= 0) return;
      const flushedFrames = txFillFrames;
      const copy = new Uint8Array(flushedFrames * 4);
      copy.set(new Uint8Array(txInt16.buffer, 0, flushedFrames * 4));
      txFillFrames = 0;
      const blockDurMs = (flushedFrames / OUT_SR) * 1000;
      const captureDelayMs = Math.max(4, remainingInputMs + blockDurMs);
      window.soundfield.pushMasterPcm(copy, OUT_SR, captureDelayMs, measureOutputLatencyMs(ctx));
    };

    const pushSample48k = (l, r, remainingInputMs) => {
      const cl = l > 1 ? 1 : (l < -1 ? -1 : l);
      const cr = r > 1 ? 1 : (r < -1 ? -1 : r);
      const idx = txFillFrames * 2;
      txInt16[idx] = cl < 0 ? (cl * 32768) | 0 : (cl * 32767) | 0;
      txInt16[idx + 1] = cr < 0 ? (cr * 32768) | 0 : (cr * 32767) | 0;
      txFillFrames += 1;
      if (txFillFrames >= TX_BLOCK_FRAMES) flushTxBlock(remainingInputMs);
    };

    tapNode.onaudioprocess = (ev) => {
      if (!isMasterActive || masterBarrierHeld || !window.soundfield || !window.soundfield.pushMasterPcm) {
        if (rsWasActive) {
          rsWasActive = false;
          txFillFrames = 0;
          rsPhase = 0;
          rsPrevL = 0;
          rsPrevR = 0;
        }
        return;
      }
      rsWasActive = true;
      const inL = ev.inputBuffer.getChannelData(0);
      const inR = ev.inputBuffer.numberOfChannels > 1 ? ev.inputBuffer.getChannelData(1) : inL;
      const len = inL.length;
      if (len <= 0) return;
      const curSr = Math.max(8000, Math.round(Number(ctx.sampleRate) || OUT_SR));
      const invSrMs = 1000 / curSr;

      if (curSr === OUT_SR) {
        for (let i = 0; i < len; i++) {
          pushSample48k(inL[i], inR[i], (len - (i + 1)) * invSrMs);
        }
      } else {
        const ratio = curSr / OUT_SR; // e.g. 4.0 for 192kHz -> 48kHz, 2.0 for 96kHz, 0.91875 for 44.1kHz
        if (ratio > 1.05) {
          // Fractional-weighted anti-aliased box decimation across [rsPhase, rsPhase + ratio)
          // Eliminates both high-rate aliasing (96k/192k) and fractional phase roughness (88.2k)!
          while (rsPhase + ratio <= len) {
            const winStart = rsPhase;
            const winEnd = rsPhase + ratio;
            const iStart = Math.floor(winStart);
            const iEnd = Math.min(len, Math.ceil(winEnd));
            let sumL = 0;
            let sumR = 0;
            let wSum = 0;
            for (let k = iStart; k < iEnd; k++) {
              const lo = k > winStart ? k : winStart;
              const hi = (k + 1) < winEnd ? (k + 1) : winEnd;
              const w = hi - lo;
              if (w > 0) {
                sumL += inL[k] * w;
                sumR += inR[k] * w;
                wSum += w;
              }
            }
            const inv = wSum > 0 ? (1 / wSum) : 1;
            pushSample48k(sumL * inv, sumR * inv, Math.max(0, len - winEnd) * invSrMs);
            rsPhase = winEnd;
          }
          rsPhase -= len;
          if (rsPhase < 0) rsPhase = 0;
        } else {
          // Smooth linear interpolation (e.g. 44.1kHz -> 48kHz) with carry-over across callbacks
          while (rsPhase < len) {
            const i0 = Math.floor(rsPhase);
            const frac = rsPhase - i0;
            let l0, r0, l1, r1;
            if (i0 < 0) {
              l0 = rsPrevL; r0 = rsPrevR;
              l1 = inL[0]; r1 = inR[0];
            } else {
              l0 = inL[i0]; r0 = inR[i0];
              const i1 = i0 + 1 < len ? i0 + 1 : i0;
              l1 = inL[i1]; r1 = inR[i1];
            }
            pushSample48k(l0 + (l1 - l0) * frac, r0 + (r1 - r0) * frac, Math.max(0, len - rsPhase) * invSrMs);
            rsPhase += ratio;
          }
          rsPrevL = inL[len - 1];
          rsPrevR = inR[len - 1];
          rsPhase -= len;
        }
      }
    };

    masterOutBus.connect(tapNode);
    tapNode.connect(silentSink);
    silentSink.connect(ctx.destination);

    masterAttached = { ctx, delayNode, ll, rl, lr, rr, dryPass, subWet, outGain, tapNode };
    window.soundfield?.reportMasterLatency?.(measureOutputLatencyMs(ctx));
    if (lastMasterSnapshot) {
      applyMasterSnapshot(lastMasterSnapshot);
    }
    return masterAttached;
  }

  function applyMasterSnapshot(snap) {
    lastMasterSnapshot = snap || null;
    const active = Boolean(snap && snap.mode === 'master' && Array.isArray(snap.nodes) && snap.nodes.length > 1);
    isMasterActive = active;
    currentLeadMs = Number(snap && snap.leadMs) || 180;
    const selfNode = active ? (snap.nodes.find(n => n.isSelf) || snap.nodes[0]) : null;
    currentMasterNode = selfNode;
    if (!masterAttached) return;
    if (active && masterAttached.ctx && masterAttached.ctx.state === 'suspended') {
      masterAttached.ctx.resume().catch(() => {});
    }
    const now = masterAttached.ctx.currentTime;
    if (!active || !selfNode) {
      masterLatencyCompMs = 0;
      if (lastAppliedMasterDelaySec !== 0) {
        lastAppliedMasterDelaySec = 0;
        masterAttached.delayNode.delayTime.setTargetAtTime(0, now, 0.025);
      }
      applyMatrixToGains(masterAttached, { ll: 1, lr: 0, rl: 0, rr: 1, subLowPass: false }, 1.0, now);
      return;
    }
    const targetDelaySec = clamp((currentLeadMs + masterLatencyCompMs + (Number(selfNode.effectiveDelayMs) || 0)) / 1000, 0, 0.60);
    if (lastAppliedMasterDelaySec < 0 || Math.abs(targetDelaySec - lastAppliedMasterDelaySec) >= 0.008) {
      lastAppliedMasterDelaySec = targetDelaySec;
      masterAttached.delayNode.delayTime.setTargetAtTime(targetDelaySec, now, 0.035);
    }
    applyMatrixToGains(masterAttached, selfNode.weights || resolveWeightsLocal(selfNode.role, selfNode.x, selfNode.y), selfNode.gain, now);
  }

  function setMasterBarrierCompensation(compMs) {
    masterLatencyCompMs = clamp(compMs, 0, 240);
    if (masterAttached && isMasterActive && currentMasterNode) {
      const now = masterAttached.ctx.currentTime;
      const targetDelaySec = clamp((currentLeadMs + masterLatencyCompMs + (Number(currentMasterNode.effectiveDelayMs) || 0)) / 1000, 0, 0.60);
      if (lastAppliedMasterDelaySec < 0 || Math.abs(targetDelaySec - lastAppliedMasterDelaySec) >= 0.008) {
        lastAppliedMasterDelaySec = targetDelaySec;
        masterAttached.delayNode.delayTime.setTargetAtTime(targetDelaySec, now, 0.03);
      }
    }
  }

  function setMasterBarrierHold(held) {
    masterBarrierHeld = Boolean(held);
  }

  function resetSlaveRing() {
    slaveRingL.fill(0);
    slaveRingR.fill(0);
    slaveRingRead = 0;
    slaveRingReadFrac = 0;
    slaveRingWrite = 0;
    slaveRingPrimed = false;
    slaveRingDrain = false;
    slaveRingStartMs = 0;
    slaveTargetFillFrames = 0;
    slavePllRate = 1.0;
    slaveReorderMap.clear();
    slaveExpectedSeq = 0;
  }

  function ensureSlaveCtx(sampleRate) {
    const sr = Number(sampleRate) || DEFAULT_SR;
    if (!slaveCtx || slaveCtx.state === 'closed') {
      const AudioCtx = window.AudioContext || window.webkitAudioContext;
      slaveCtx = new AudioCtx({ sampleRate: sr, latencyHint: 'interactive' });
      slaveGain = slaveCtx.createGain();
      slaveGain.gain.value = slaveLocalGain;
      slaveGain.connect(slaveCtx.destination);
      resetSlaveRing();

      // Single continuous streaming output node with sub-block start alignment & smooth fractional PLL.
      slaveProc = slaveCtx.createScriptProcessor(SLAVE_PROC_FRAMES, 0, 2);
      slaveProc.onaudioprocess = (ev) => {
        const outL = ev.outputBuffer.getChannelData(0);
        const outR = ev.outputBuffer.getChannelData(1);
        const len = outL.length;

        if (!slaveActive || slaveBarrierHold || !slaveRingPrimed) {
          for (let i = 0; i < len; i++) {
            slaveLastOutL *= 0.94;
            slaveLastOutR *= 0.94;
            outL[i] = slaveLastOutL;
            outR[i] = slaveLastOutR;
          }
          return;
        }

        let startOffset = 0;
        const ctxSr = Math.max(8000, Number(slaveCtx.sampleRate) || DEFAULT_SR);
        if (!slaveRingDrain) {
          const waitMs = slaveRingStartMs - Date.now();
          const blockMs = (len * 1000) / ctxSr;
          if (waitMs >= blockMs) {
            for (let i = 0; i < len; i++) {
              slaveLastOutL *= 0.94;
              slaveLastOutR *= 0.94;
              outL[i] = slaveLastOutL;
              outR[i] = slaveLastOutR;
            }
            return;
          }
          if (waitMs > 0) {
            startOffset = Math.max(0, Math.min(len - 1, Math.round((waitMs * ctxSr) / 1000)));
            for (let i = 0; i < startOffset; i++) {
              slaveLastOutL *= 0.94;
              slaveLastOutR *= 0.94;
              outL[i] = slaveLastOutL;
              outR[i] = slaveLastOutR;
            }
          }
          slaveRingDrain = true;
        }

        let avail = (slaveRingWrite - slaveRingRead) & SLAVE_RING_MASK;
        const target = clamp(slaveTargetFillFrames > 0 ? slaveTargetFillFrames : 5760, 1920, 15360);
        const err = avail - target;
        let fadeInFromPrev = false;

        if (avail > target + 3840) {
          // Behind by >80ms: consumer-owned forward catch-up with clickless 64-sample crossfade
          const skip = Math.min(avail - Math.round(target), avail - 1920);
          if (skip > 0) {
            slaveRingRead = (slaveRingRead + skip) & SLAVE_RING_MASK;
            slaveRingReadFrac = 0;
            avail = (slaveRingWrite - slaveRingRead) & SLAVE_RING_MASK;
            fadeInFromPrev = true;
          }
        } else if (avail < 96) {
          // Underrun: smoothly fade to silence & re-prime cleanly (zero static!)
          slaveRingPrimed = false;
          slaveRingDrain = false;
          for (let i = startOffset; i < len; i++) {
            slaveLastOutL *= 0.94;
            slaveLastOutR *= 0.94;
            outL[i] = slaveLastOutL;
            outR[i] = slaveLastOutR;
          }
          return;
        }

        // Smooth fractional PLL: gentle ±0.6% slew keeps audio silky without pitch wobble
        const gainP = Math.abs(err) > 480 ? 0.000014 : 0.000006;
        const desiredRate = clamp(1.0 + err * gainP, 0.994, 1.006);
        slavePllRate += (desiredRate - slavePllRate) * 0.12;
        const srcSrRatio = DEFAULT_SR / ctxSr;
        const step = slavePllRate * srcSrRatio;
        const xfadeStartL = slaveLastOutL;
        const xfadeStartR = slaveLastOutR;

        for (let i = startOffset; i < len; i++) {
          const curAvail = (slaveRingWrite - slaveRingRead) & SLAVE_RING_MASK;
          if (curAvail >= 2) {
            const idx0 = slaveRingRead;
            const idx1 = (slaveRingRead + 1) & SLAVE_RING_MASK;
            const frac = slaveRingReadFrac;
            let l = slaveRingL[idx0] + (slaveRingL[idx1] - slaveRingL[idx0]) * frac;
            let r = slaveRingR[idx0] + (slaveRingR[idx1] - slaveRingR[idx0]) * frac;
            if (fadeInFromPrev && (i - startOffset) < 64) {
              const a = (i - startOffset + 1) / 64;
              l = xfadeStartL * (1 - a) + l * a;
              r = xfadeStartR * (1 - a) + r * a;
            }
            slaveLastOutL = l;
            slaveLastOutR = r;
            outL[i] = l;
            outR[i] = r;
            slaveRingReadFrac += step;
            const adv = Math.floor(slaveRingReadFrac);
            if (adv > 0) {
              slaveRingRead = (slaveRingRead + adv) & SLAVE_RING_MASK;
              slaveRingReadFrac -= adv;
            }
          } else {
            slaveLastOutL *= 0.95;
            slaveLastOutR *= 0.95;
            outL[i] = slaveLastOutL;
            outR[i] = slaveLastOutR;
          }
        }
      };
      slaveProc.connect(slaveGain);
    }
    if (slaveCtx.state === 'suspended') {
      slaveCtx.resume().catch(() => {});
    }
    return slaveCtx;
  }

  function stopSlaveUrlPlayer() {
    if (urlSyncTimer) { clearInterval(urlSyncTimer); urlSyncTimer = null; }
    if (urlCommitTimer) { clearTimeout(urlCommitTimer); urlCommitTimer = null; }
    urlLastSync = null;
    if (urlAudio) {
      try { urlAudio.pause(); urlAudio.removeAttribute('src'); urlAudio.load(); } catch (_) {}
      urlCurrentSrc = '';
    }
  }

  function handleSlaveStart(payload) {
    slaveActive = true;
    slaveBarrierHold = false;
    slaveBarrierAcceptAfterMs = 0;
    resetSlaveRing();
    ensureSlaveCtx(payload && payload.sampleRate);
  }

  function handleSlaveStop() {
    slaveActive = false;
    slaveBarrierHold = false;
    slaveBarrierAcceptAfterMs = 0;
    resetSlaveRing();
    stopSlaveUrlPlayer();
    if (slaveProc) {
      try { slaveProc.disconnect(); } catch (_) {}
      slaveProc = null;
    }
    if (slaveCtx && slaveCtx.state !== 'closed') {
      slaveCtx.close().catch(() => {});
    }
    slaveCtx = null;
    slaveGain = null;
  }

  function setSlaveGain(g) {
    slaveLocalGain = clamp(g, 0, 1.5);
    if (slaveGain && slaveCtx) {
      slaveGain.gain.setTargetAtTime(slaveLocalGain, slaveCtx.currentTime, 0.02);
    }
    if (urlOutGain && urlCtx) {
      urlOutGain.gain.setTargetAtTime(slaveLocalGain, urlCtx.currentTime, 0.02);
    }
  }

  function writeSlaveOrderedPcm(pkt, ctx) {
    const sr = Number(pkt.sampleRate) || DEFAULT_SR;
    const ch = Math.max(1, Math.min(2, Number(pkt.channels) || 2));
    const bytes = pkt.pcm instanceof Uint8Array ? pkt.pcm : new Uint8Array(pkt.pcm);
    const frameBytes = ch * 2;
    const frames = Math.floor(bytes.byteLength / frameBytes);
    if (frames <= 0) return;

    const nowWall = Date.now();
    const procLatMs = Math.round((SLAVE_PROC_FRAMES / Math.max(8000, Number(ctx.sampleRate) || DEFAULT_SR)) * 1000);
    const myOutLatMs = measureOutputLatencyMs(ctx) + procLatMs;
    const targetWall = Number(pkt.targetLocalMs || nowWall) - myOutLatMs;
    if (slaveBarrierAcceptAfterMs > 0 && Number(pkt.targetLocalMs || nowWall) < slaveBarrierAcceptAfterMs - 25) return;
    const deltaMs = targetWall - nowWall;
    if (deltaMs < -140) return;

    const dv = new DataView(bytes.buffer, bytes.byteOffset, frames * frameBytes);
    for (let i = 0; i < frames; i++) {
      const nextW = (slaveRingWrite + 1) & SLAVE_RING_MASK;
      if (nextW === slaveRingRead) break; // Never mutate slaveRingRead from producer!
      if (ch === 2) {
        slaveRingL[slaveRingWrite] = dv.getInt16(i * 4, true) / 32768;
        slaveRingR[slaveRingWrite] = dv.getInt16(i * 4 + 2, true) / 32768;
      } else {
        const s = dv.getInt16(i * 2, true) / 32768;
        slaveRingL[slaveRingWrite] = s;
        slaveRingR[slaveRingWrite] = s;
      }
      slaveRingWrite = nextW;
    }

    const availFrames = (slaveRingWrite - slaveRingRead) & SLAVE_RING_MASK;
    const availMs = (availFrames * 1000) / sr;
    const chunkDurMs = (frames * 1000) / sr;
    const desiredFillMs = clamp(Math.max(18, deltaMs) + chunkDurMs, 24, 320);
    const desiredFrames = (desiredFillMs * sr) / 1000;
    if (slaveTargetFillFrames <= 0 || !slaveRingPrimed) {
      slaveTargetFillFrames = desiredFrames;
    } else {
      slaveTargetFillFrames += (desiredFrames - slaveTargetFillFrames) * 0.14;
    }

    if (!slaveRingPrimed) {
      slaveRingStartMs = Math.max(nowWall, targetWall - Math.max(0, availMs - chunkDurMs));
      if (availFrames >= Math.max(2880, frames * 4)) {
        slaveRingPrimed = true;
      }
    }
  }

  function handleSlavePcmSingle(pkt) {
    if (!slaveActive || slaveBarrierHold || !pkt || !pkt.pcm) return;
    if ((Number(pkt.flags) & 1) !== 0) return; // Silent probe packets NEVER reach speakers!
    stopSlaveUrlPlayer();
    const ctx = ensureSlaveCtx(Number(pkt.sampleRate) || DEFAULT_SR);

    const seq = (Number(pkt.seq) || 0) >>> 0;
    if (slaveExpectedSeq === 0 || seq > slaveExpectedSeq + 24 || (slaveExpectedSeq > 24 && seq < slaveExpectedSeq - 24)) {
      slaveReorderMap.clear();
      slaveExpectedSeq = seq;
    }
    if (seq < slaveExpectedSeq) return;
    slaveReorderMap.set(seq, pkt);

    while (slaveReorderMap.has(slaveExpectedSeq)) {
      const next = slaveReorderMap.get(slaveExpectedSeq);
      slaveReorderMap.delete(slaveExpectedSeq);
      slaveExpectedSeq = (slaveExpectedSeq + 1) >>> 0;
      if (next) writeSlaveOrderedPcm(next, ctx);
    }

    if (slaveReorderMap.size >= 4) {
      let minSeq = -1;
      for (const k of slaveReorderMap.keys()) {
        if (minSeq < 0 || k < minSeq) minSeq = k;
      }
      if (minSeq >= 0) {
        slaveExpectedSeq = minSeq;
        while (slaveReorderMap.has(slaveExpectedSeq)) {
          const next = slaveReorderMap.get(slaveExpectedSeq);
          slaveReorderMap.delete(slaveExpectedSeq);
          slaveExpectedSeq = (slaveExpectedSeq + 1) >>> 0;
          if (next) writeSlaveOrderedPcm(next, ctx);
        }
      }
    }
  }

  function handleSlavePcm(pkt) {
    if (!pkt) return;
    if (Array.isArray(pkt.batch)) {
      for (let i = 0; i < pkt.batch.length; i++) {
        handleSlavePcmSingle(pkt.batch[i]);
      }
      return;
    }
    handleSlavePcmSingle(pkt);
  }

  function ensureUrlAudioGraph() {
    if (!urlAudio) {
      urlAudio = document.createElement('audio');
      urlAudio.crossOrigin = 'anonymous';
      urlAudio.preload = 'auto';
    }
    if (!urlCtx) {
      const AudioCtx = window.AudioContext || window.webkitAudioContext;
      urlCtx = new AudioCtx();
      urlSource = urlCtx.createMediaElementSource(urlAudio);
      const splitter = urlCtx.createChannelSplitter(2);
      const merger = urlCtx.createChannelMerger(2);
      urlLL = urlCtx.createGain(); urlRL = urlCtx.createGain();
      urlLR = urlCtx.createGain(); urlRR = urlCtx.createGain();
      urlOutGain = urlCtx.createGain();
      urlOutGain.gain.value = slaveLocalGain;
      urlSource.connect(splitter);
      splitter.connect(urlLL, 0); splitter.connect(urlLR, 0);
      splitter.connect(urlRL, 1); splitter.connect(urlRR, 1);
      urlLL.connect(merger, 0, 0); urlRL.connect(merger, 0, 0);
      urlLR.connect(merger, 0, 1); urlRR.connect(merger, 0, 1);
      merger.connect(urlOutGain);
      urlOutGain.connect(urlCtx.destination);
    }
    if (urlCtx.state === 'suspended') urlCtx.resume().catch(() => {});
  }

  function proxyUrlIfNeeded(rawUrl) {
    const s = String(rawUrl || '');
    if (!s) return '';
    return /^https?:\/\//i.test(s) && !s.startsWith(location.origin)
      ? (location.origin + '/api/audio?url=' + encodeURIComponent(s))
      : s;
  }

  function syncUrlNow() {
    if (!urlLastSync || !urlAudio) return;
    if (!urlLastSync.playing) {
      if (!urlAudio.paused) urlAudio.pause();
      return;
    }
    if (urlAudio.seeking) return;
    const now = Date.now();
    const myLat = measureOutputLatencyMs(urlCtx);
    const compMs = urlLastSync.isHeartbeat
      ? 0
      : Math.max(0, (Number(urlLastSync.maxOutputLatencyMs) || (myLat + 18)) - (myLat + 18));
    const targetWall = Number(urlLastSync.playAtMasterMs || now) + Number(urlLastSync.clockOffsetMs || 0);
    const elapsedMs = now - (targetWall + compMs + (Number(urlLastSync.delayMs) || 0));
    if (elapsedMs < 0) {
      if (!urlAudio.paused) urlAudio.pause();
      return;
    }
    const expectedSec = Math.max(0, (Number(urlLastSync.posMs) || 0) / 1000 + elapsedMs / 1000);
    if (urlAudio.readyState >= 1) {
      if (now >= urlCommitGraceUntil) {
        const diff = expectedSec - (urlAudio.currentTime || 0);
        if (Math.abs(diff) > 0.25 && now - urlLastSeekAt >= 2500) {
          urlLastSeekAt = now;
          try { urlAudio.currentTime = expectedSec; } catch (_) {}
          urlSmoothedRate = 1.0;
          urlAudio.playbackRate = 1.0;
        } else if (Math.abs(diff) > 0.035) {
          const desired = clamp(1.0 + diff * 0.14, 0.985, 1.015);
          urlSmoothedRate += (desired - urlSmoothedRate) * 0.25;
          urlAudio.playbackRate = urlSmoothedRate;
        } else {
          urlSmoothedRate += (1.0 - urlSmoothedRate) * 0.35;
          urlAudio.playbackRate = Math.abs(urlSmoothedRate - 1.0) < 0.001 ? 1.0 : urlSmoothedRate;
        }
      } else {
        urlSmoothedRate = 1.0;
        urlAudio.playbackRate = 1.0;
      }
    }
    if (urlAudio.paused) urlAudio.play().catch(() => {});
  }

  function handleSlaveSyncUrl(payload) {
    if (!slaveActive || !payload || !payload.url) return;
    ensureUrlAudioGraph();
    urlLastSync = Object.assign({}, urlLastSync || {}, payload);
    const proxied = proxyUrlIfNeeded(payload.url);

    const weights = resolveWeightsLocal(payload.role, payload.x, payload.y);
    applyMatrixToGains({ ctx: urlCtx, ll: urlLL, rl: urlRL, lr: urlLR, rr: urlRR, outGain: urlOutGain }, weights, payload.gain != null ? payload.gain : slaveLocalGain);

    if (proxied !== urlCurrentSrc) {
      urlCurrentSrc = proxied;
      urlAudio.src = proxied;
      urlAudio.load();
    }

    syncUrlNow();
    if (!urlSyncTimer) {
      urlSyncTimer = setInterval(syncUrlNow, 260);
    }
  }

  // Smart Self-Check Barrier Prepare on Peer (Windows)
  async function handleSlaveBarrierPrepare(payload) {
    if (!payload) return;
    const bid = Number(payload.barrierId) || 0;
    urlLastBarrierId = bid;
    if (urlCommitTimer) { clearTimeout(urlCommitTimer); urlCommitTimer = null; }
    const modeKind = String(payload.modeKind || 'pcm');

    if (modeKind === 'url' && payload.url) {
      ensureUrlAudioGraph();
      const proxied = proxyUrlIfNeeded(payload.url);
      const weights = resolveWeightsLocal(payload.role, payload.x, payload.y);
      applyMatrixToGains({ ctx: urlCtx, ll: urlLL, rl: urlRL, lr: urlLR, rr: urlRR, outGain: urlOutGain }, weights, payload.gain != null ? payload.gain : slaveLocalGain);

      try { urlAudio.pause(); } catch (_) {}
      if (urlSyncTimer) { clearInterval(urlSyncTimer); urlSyncTimer = null; }

      const t0 = performance.now();
      if (proxied !== urlCurrentSrc) {
        urlCurrentSrc = proxied;
        urlAudio.src = proxied;
        urlAudio.load();
      }

      if (urlAudio.readyState < 3) {
        await new Promise((resolve) => {
          let settled = false;
          const finish = () => {
            if (settled) return;
            settled = true;
            clearTimeout(tm);
            urlAudio.removeEventListener('canplay', finish);
            urlAudio.removeEventListener('canplaythrough', finish);
            urlAudio.removeEventListener('loadeddata', finish);
            urlAudio.removeEventListener('error', finish);
            resolve();
          };
          const tm = setTimeout(finish, 1500);
          urlAudio.addEventListener('canplay', finish, { once: true });
          urlAudio.addEventListener('canplaythrough', finish, { once: true });
          urlAudio.addEventListener('loadeddata', finish, { once: true });
          urlAudio.addEventListener('error', finish, { once: true });
        });
      }

      const targetSec = Math.max(0, (Number(payload.targetPosMs) || 0) / 1000);
      if (urlAudio.readyState >= 1 && Math.abs((urlAudio.currentTime || 0) - targetSec) > 0.04) {
        await new Promise((resolve) => {
          let settled = false;
          const finish = () => {
            if (settled) return;
            settled = true;
            clearTimeout(tm);
            urlAudio.removeEventListener('seeked', finish);
            resolve();
          };
          const tm = setTimeout(finish, 450);
          urlAudio.addEventListener('seeked', finish, { once: true });
          try { urlAudio.currentTime = targetSec; } catch (_) { finish(); }
        });
      }
      const seekLatencyMs = Math.round(performance.now() - t0);
      if (urlLastBarrierId === bid) {
        window.soundfield?.reportBarrierReady?.({
          barrierId: bid,
          modeKind: 'url',
          audioOk: urlAudio.readyState >= 2 && !urlAudio.error,
          outputLatencyMs: measureOutputLatencyMs(urlCtx) + 18,
          seekLatencyMs,
        });
      }
      return;
    }

    // PCM mode: cleanly mute & flush streaming ring buffer during self-check barrier, warm up 48kHz AudioContext
    slaveBarrierHold = true;
    resetSlaveRing();
    slaveBarrierAcceptAfterMs = Date.now() + 200;
    const ctx = ensureSlaveCtx(DEFAULT_SR);
    if (ctx.state === 'suspended') {
      try { await ctx.resume(); } catch (_) {}
    }
    window.soundfield?.reportBarrierReady?.({
      barrierId: bid,
      modeKind: 'pcm',
      audioOk: Boolean(ctx && ctx.state !== 'closed'),
      outputLatencyMs: measureOutputLatencyMs(ctx) + Math.round((SLAVE_PROC_FRAMES / DEFAULT_SR) * 1000),
      seekLatencyMs: 0,
    });
  }

  // Smart Self-Check Barrier Commit on Peer (Windows)
  function handleSlaveBarrierCommit(payload) {
    if (!payload) return;
    const modeKind = String(payload.modeKind || 'pcm');
    if (urlCommitTimer) { clearTimeout(urlCommitTimer); urlCommitTimer = null; }

    if (modeKind === 'url' && urlAudio) {
      const myLat = measureOutputLatencyMs(urlCtx) + 18;
      const maxLat = Number(payload.maxOutputLatencyMs) || myLat;
      const compMs = maxLat - myLat;
      const startAtLocalMs = Number(payload.startAtMasterMs || Date.now()) + Number(payload.clockOffsetMs || 0) + compMs + (Number(payload.delayMs) || 0);
      urlLastSync = {
        url: urlCurrentSrc,
        playing: Boolean(payload.wantPlaying),
        posMs: Number(payload.targetPosMs) || 0,
        playAtMasterMs: Number(payload.startAtMasterMs) || Date.now(),
        clockOffsetMs: Number(payload.clockOffsetMs) || 0,
        delayMs: Number(payload.delayMs) || 0,
        maxOutputLatencyMs: maxLat,
        isHeartbeat: false,
      };
      if (!payload.wantPlaying) {
        try { urlAudio.pause(); } catch (_) {}
        return;
      }
      const waitMs = Math.max(0, startAtLocalMs - Date.now());
      urlCommitTimer = setTimeout(() => {
        urlCommitTimer = null;
        if (!urlAudio || !urlLastSync || !urlLastSync.playing) return;
        urlCommitGraceUntil = Date.now() + 1500;
        urlSmoothedRate = 1.0;
        urlAudio.playbackRate = 1.0;
        urlAudio.play().catch(() => {});
        if (!urlSyncTimer) {
          urlSyncTimer = setInterval(syncUrlNow, 380);
        }
      }, waitMs);
      return;
    }

    // PCM mode: release barrier hold & accept packets at or after committed barrier timestamp
    resetSlaveRing();
    slaveBarrierHold = false;
    slaveBarrierAcceptAfterMs = (Number(payload.startAtMasterMs) || Date.now()) + (Number(payload.clockOffsetMs) || 0) - 60;
  }

  function playChime(kind, delayMs) {
    const AudioCtx = window.AudioContext || window.webkitAudioContext;
    if (!chimeCtx || chimeCtx.state === 'closed') {
      chimeCtx = new AudioCtx({ sampleRate: DEFAULT_SR });
    }
    if (chimeCtx.state === 'suspended') chimeCtx.resume().catch(() => {});
    const sr = chimeCtx.sampleRate || DEFAULT_SR;
    const isCal = kind === 'calibrate';
    const durSec = isCal ? 0.09 : 0.28;
    const len = Math.floor(sr * durSec);
    const buf = chimeCtx.createBuffer(1, len, sr);
    const data = buf.getChannelData(0);
    if (isCal) {
      const f0 = 1200, f1 = 3600;
      const k = (f1 - f0) / durSec;
      for (let i = 0; i < len; i++) {
        const t = i / sr;
        const win = 0.5 * (1 - Math.cos((2 * Math.PI * i) / (len - 1)));
        data[i] = Math.sin(2 * Math.PI * (f0 * t + 0.5 * k * t * t)) * win * 0.72;
      }
    } else {
      for (let i = 0; i < len; i++) {
        const t = i / sr;
        const env = Math.min(1, t / 0.008) * Math.exp(-t * 11.5);
        data[i] = (Math.sin(2 * Math.PI * 880 * t) * 0.65 + Math.sin(2 * Math.PI * 1320 * t) * 0.35) * env * 0.58;
      }
    }
    const src = chimeCtx.createBufferSource();
    src.buffer = buf;
    src.connect(chimeCtx.destination);
    const when = chimeCtx.currentTime + Math.max(0.01, (Number(delayMs) || 0) / 1000);
    src.start(when);
  }

  // Acoustic calibration works from ANY device in the Soundfield!
  async function runCalibration(snapshot, onProgress) {
    const nodes = (snapshot && Array.isArray(snapshot.nodes)) ? snapshot.nodes : [];
    const others = nodes.filter(n => !n.isSelf && n.status === 'connected');
    if (!others.length) {
      throw new Error('请先在声场舞台中添加至少 1 台已就绪设备');
    }

    if (window.desktopWindow && typeof window.desktopWindow.requestEarMonitorMicPermission === 'function') {
      await window.desktopWindow.requestEarMonitorMicPermission().catch(() => {});
    }

    let stream = null;
    let recCtx = null;
    try {
      stream = await navigator.mediaDevices.getUserMedia({
        audio: { echoCancellation: false, noiseSuppression: false, autoGainControl: false },
        video: false,
      });
      const AudioCtx = window.AudioContext || window.webkitAudioContext;
      recCtx = new AudioCtx({ sampleRate: DEFAULT_SR });
      const sr = recCtx.sampleRate || DEFAULT_SR;
      const src = recCtx.createMediaStreamSource(stream);
      const proc = recCtx.createScriptProcessor(2048, 1, 1);
      const zero = recCtx.createGain(); zero.gain.value = 0;

      let recording = false;
      let chunks = [];
      let recLen = 0;
      proc.onaudioprocess = (ev) => {
        if (!recording) return;
        const ch = ev.inputBuffer.getChannelData(0);
        const copy = new Float32Array(ch.length);
        copy.set(ch);
        chunks.push(copy);
        recLen += copy.length;
      };
      src.connect(proc);
      proc.connect(zero);
      zero.connect(recCtx.destination);

      const captureWindow = async (durationMs, triggerFn) => {
        chunks = [];
        recLen = 0;
        recording = true;
        const t0 = performance.now();
        if (triggerFn) triggerFn();
        await new Promise(r => setTimeout(r, durationMs));
        recording = false;
        const merged = new Float32Array(recLen);
        let off = 0;
        for (const c of chunks) { merged.set(c, off); off += c.length; }
        return { samples: merged, elapsedMs: performance.now() - t0 };
      };

      onProgress?.('正在测量本机声学基准…');
      const leadSelf = 120;
      const baseCap = await captureWindow(560, () => playChime('calibrate', leadSelf));
      const baseDet = await window.soundfield.detectChirp(baseCap.samples, sr);
      if (!baseDet || baseDet.confidence < 2.2) {
        throw new Error('未清晰采集到本机校准声，请调大音量并靠近麦克风重试');
      }
      const selfAcousticOffsetMs = baseDet.arrivalMs - leadSelf;

      const results = [];
      for (let i = 0; i < others.length; i++) {
        const s = others[i];
        onProgress?.(`正在声学校准「${s.name}」(${i + 1}/${others.length})…`);
        await new Promise(r => setTimeout(r, 220));
        const leadOther = 180;
        const cap = await captureWindow(720, () => {
          window.soundfield.chime(s.id, 'calibrate', leadOther).catch(() => {});
        });
        const det = await window.soundfield.detectChirp(cap.samples, sr);
        if (det && det.confidence >= 2.2) {
          const otherAcousticOffsetMs = det.arrivalMs - leadOther;
          const deltaMs = otherAcousticOffsetMs - selfAcousticOffsetMs;
          const nextDelay = clamp(Math.round((Number(s.delayMs) || 0) - deltaMs), -180, 180);
          const ratio = baseDet.peak > 1e-4 && det.peak > 1e-4 ? clamp(baseDet.peak / det.peak, 0.72, 1.35) : 1.0;
          const nextGain = clamp(Math.round((Number(s.gain) || 1) * (0.7 + 0.3 * ratio) * 100) / 100, 0.3, 1.4);
          await window.soundfield.updateNode(s.id, { delayMs: nextDelay, gain: nextGain });
          results.push({ name: s.name, ok: true, deltaMs: Math.round(deltaMs), nextDelay });
        } else {
          results.push({ name: s.name, ok: false });
        }
      }
      return results;
    } finally {
      if (stream) {
        for (const tr of stream.getTracks()) { try { tr.stop(); } catch (_) {} }
      }
      if (recCtx && recCtx.state !== 'closed') {
        recCtx.close().catch(() => {});
      }
    }
  }

  function wireEvents() {
    if (!window.soundfield) return;
    window.soundfield.onSlaveStart(handleSlaveStart);
    window.soundfield.onSlaveStop(handleSlaveStop);
    window.soundfield.onSlavePcm(handleSlavePcm);
    window.soundfield.onSlaveSyncUrl(handleSlaveSyncUrl);
    window.soundfield.onSlaveBarrierPrepare(handleSlaveBarrierPrepare);
    window.soundfield.onSlaveBarrierCommit(handleSlaveBarrierCommit);
    window.soundfield.onMasterComp?.((p) => {
      if (p && typeof p.masterLatencyCompMs === 'number') {
        setMasterBarrierCompensation(p.masterLatencyCompMs);
      }
    });
    window.soundfield.onPlayChime((p) => playChime(p && p.kind, p && p.delayMs));
  }

  wireEvents();

  window.LxMineSoundfieldAudio = {
    attachMasterGraph,
    applyMasterSnapshot,
    setMasterBarrierCompensation,
    setMasterBarrierHold,
    setSlaveGain,
    playChime,
    runCalibration,
    measureOutputLatencyMs,
    isMasterActive: () => isMasterActive,
    isSlaveActive: () => slaveActive,
  };
})();
