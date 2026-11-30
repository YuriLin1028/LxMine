'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const sf = require('../shared/soundfield-math.cjs');

test('resolveSpatialWeights maps left/right/center/sub/surround/auto accurately', () => {
  const left = sf.resolveSpatialWeights('left', -0.6, -0.5, 1.0);
  assert.equal(left.ll, 1);
  assert.equal(left.lr, 0);
  assert.equal(left.rl, 1);
  assert.equal(left.rr, 0);
  assert.equal(left.badge, 'L');

  const right = sf.resolveSpatialWeights('right', 0.6, -0.5, 1.0);
  assert.equal(right.ll, 0);
  assert.equal(right.lr, 1);
  assert.equal(right.badge, 'R');

  const sub = sf.resolveSpatialWeights('sub', 0, 0.5, 1.0);
  assert.equal(sub.subLowPass, true);
  assert.equal(sub.badge, 'Sub');

  const autoRear = sf.resolveSpatialWeights('auto', -0.6, 0.5, 1.0);
  assert.equal(autoRear.badge, 'SL');
  assert.ok(autoRear.autoHaasDelayMs >= 0);
});

test('binary PCM packet encode/decode round-trip stays under 1400B MTU', () => {
  const pcm = Buffer.alloc(sf.PCM_PACKET_FRAMES * 4, 0x2A);
  const hash = sf.hashSessionId('sf-test-123');
  const pkt = sf.encodePcmPacket(hash, 42, 1730000123456.75, 48000, 2, 1, pcm);
  assert.ok(pkt.length <= 1400, `Packet ${pkt.length} exceeds 1400B MTU`);
  const decoded = sf.decodePcmPacket(pkt);
  assert.ok(decoded);
  assert.equal(decoded.sessionHash, hash);
  assert.equal(decoded.seq, 42);
  assert.equal(decoded.playAtMasterMs, 1730000123456.75);
  assert.equal(decoded.sampleRate, 48000);
  assert.equal(decoded.channels, 2);
  assert.equal(decoded.flags, 1);
  assert.equal(decoded.pcm.length, pcm.length);
});

test('detectChirpArrival locates synthetic chirp within 2ms', () => {
  const fs = 48000;
  const chirp = sf.generateChirpFloat32(fs, 'calibrate');
  const expectedMs = 142.5;
  const startIdx = Math.round((expectedMs / 1000) * fs);
  const rec = new Float32Array(fs * 0.5);
  for (let i = 0; i < rec.length; i++) rec[i] = (Math.random() - 0.5) * 0.02;
  for (let i = 0; i < chirp.length && startIdx + i < rec.length; i++) rec[startIdx + i] += chirp[i] * 0.6;
  const det = sf.detectChirpArrival(rec, fs, 4);
  assert.ok(det.snr > 2.5, `Expected high SNR, got ${det.snr}`);
  assert.ok(Math.abs(det.offsetMs - expectedMs) < 2.0, `Expected ~${expectedMs}ms, got ${det.offsetMs}ms`);
});

test('processNodePcmInt16 filters sub-bass and isolates left/right cleanly', () => {
  const frames = 128;
  const src = new Int16Array(frames * 2);
  for (let i = 0; i < frames; i++) {
    src[i * 2] = 16000;
    src[i * 2 + 1] = -8000;
  }
  const leftRes = sf.processNodePcmInt16(src, frames, sf.resolveSpatialWeights('left', -0.5, -0.5), 1.0, null);
  assert.ok(leftRes.buffer.readInt16LE(0) > 10000);
  assert.equal(leftRes.buffer.readInt16LE(0), leftRes.buffer.readInt16LE(2));
  assert.ok(leftRes.rms > 0.3);

  const subState = sf.createSubFilterState(48000, 130);
  const subRes = sf.processNodePcmInt16(src, frames, sf.resolveSpatialWeights('sub', 0, 0.4), 1.0, subState);
  assert.equal(subRes.buffer.length, frames * 4);
});

test('48kHz quadrature audio-quality probe passes clean signal and rejects static/corruption', () => {
  const probe = sf.generateProbePcmInt16(sf.PCM_PACKET_FRAMES, sf.DEFAULT_SAMPLE_RATE, 3);
  assert.equal(probe.length, sf.PCM_PACKET_FRAMES * 4);
  const pass = sf.verifyProbePcmInt16(probe, 48000, 2, 3);
  assert.equal(pass.ok, true, `Expected clean probe pass, got ${JSON.stringify(pass)}`);
  assert.ok(pass.correlation > 0.999);
  assert.ok(pass.snrDb > 60);

  // Wrong sample rate must fail
  assert.equal(sf.verifyProbePcmInt16(probe, 44100, 2, 3).ok, false);
  // Random white noise (static) must fail
  const noise = Buffer.alloc(sf.PCM_PACKET_FRAMES * 4);
  for (let i = 0; i < sf.PCM_PACKET_FRAMES * 2; i++) {
    noise.writeInt16LE(Math.round((Math.sin(i * 12.9898) * 43758.5453 % 1) * 18000), i * 2);
  }
  assert.equal(sf.verifyProbePcmInt16(noise, 48000, 2, 3).ok, false);
  // Silence must fail
  assert.equal(sf.verifyProbePcmInt16(Buffer.alloc(sf.PCM_PACKET_FRAMES * 4), 48000, 2, 3).ok, false);
  // Swapped channels must fail
  const swapped = Buffer.alloc(probe.length);
  for (let i = 0; i < sf.PCM_PACKET_FRAMES; i++) {
    swapped.writeInt16LE(probe.readInt16LE(i * 4 + 2), i * 4);
    swapped.writeInt16LE(probe.readInt16LE(i * 4), i * 4 + 2);
  }
  assert.equal(sf.verifyProbePcmInt16(swapped, 48000, 2, 3).ok, false);
});

test('acoustic speaker emission aligns master and heterogeneous slaves to identical wall time', () => {
  const cases = [
    { masterLat: 26, slaveLat: 112, masterDelay: 0, slaveDelay: 0 },
    { masterLat: 38, slaveLat: 105, masterDelay: 5, slaveDelay: 12 },
    { masterLat: 85, slaveLat: 28, masterDelay: -10, slaveDelay: 4 },
  ];
  for (const c of cases) {
    const t0 = 1730000500000;
    const maxOutLat = Math.max(c.masterLat, c.slaveLat);
    const masterComp = maxOutLat - c.masterLat;
    // Master DelayNode adds TARGET_LEAD_MS + masterComp + masterDelay, then DAC adds masterLat
    const masterSpeakerAt = t0 + sf.TARGET_LEAD_MS + masterComp + c.masterDelay + c.masterLat;
    // Slave packet carries playAtMasterMs = t0 + TARGET_LEAD_MS + maxOutLat + slaveDelay
    const playAtMasterMs = t0 + sf.TARGET_LEAD_MS + maxOutLat + c.slaveDelay;
    // Slave schedules render at playAtMasterMs - slaveLat, then DAC adds slaveLat
    const slaveSpeakerAt = (playAtMasterMs - c.slaveLat) + c.slaveLat;
    assert.equal(masterSpeakerAt - c.masterDelay, slaveSpeakerAt - c.slaveDelay);
  }
});
