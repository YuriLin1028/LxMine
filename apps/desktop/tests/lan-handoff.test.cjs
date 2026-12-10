const test = require('node:test');
const assert = require('node:assert/strict');
const dgram = require('node:dgram');
const { EventEmitter } = require('node:events');
const { createLanSyncTransport, PROTOCOL } = require('../desktop/lansync/transport.cjs');

function createMockUdpBus() {
  const sockets = [];
  const sentPackets = [];
  const orig = dgram.createSocket;
  dgram.createSocket = () => {
    const sock = new EventEmitter();
    sock.bind = (...args) => { const cb = args.at(-1); if (typeof cb === 'function') cb(); };
    sock.setBroadcast = () => {};
    sock.send = (bytes, _port, address) => {
      const buf = Buffer.isBuffer(bytes) ? bytes : Buffer.from(bytes);
      sentPackets.push({ address, data: JSON.parse(buf.toString()) });
      for (const peer of sockets) {
        if (peer !== sock) {
          peer.emit('message', buf, { address: '127.0.0.1' });
        }
      }
    };
    sock.close = () => {
      const i = sockets.indexOf(sock);
      if (i >= 0) sockets.splice(i, 1);
    };
    sockets.push(sock);
    return sock;
  };
  return {
    sockets,
    sentPackets,
    restore() { dgram.createSocket = orig; },
  };
}

test('LAN handoff announces playing/paused state and transfers queue + exact position via HTTP', async t => {
  const bus = createMockUdpBus();
  let sourcePlaying = true;
  let receivedClaim = null;
  const track = {
    source: 'wy',
    id: '1901371647',
    name: '孤勇者',
    singer: '陈奕迅',
    albumName: '孤勇者',
    durationMs: 256000,
    coverUrl: 'https://p1.music.126.net/example.jpg',
  };
  const nextTrack = {
    source: 'tx',
    id: '0039MnYb0qxYhV',
    name: '晴天',
    singer: '周杰伦',
    durationMs: 269000,
  };
  const source = createLanSyncTransport({
    deviceId: 'dev-pc',
    deviceName: 'Windows PC',
    platform: 'win32',
    getPlayback: () => ({
      rev: 1710000001000,
      songKey: 'wy:1901371647',
      ...track,
      positionMs: 42800,
      playing: sourcePlaying,
      updatedAt: Date.now() - 250,
    }),
    onHandoffClaim: (claim) => {
      receivedClaim = claim;
      const wasPlaying = sourcePlaying;
      if (claim.pausePeer) sourcePlaying = false;
      return {
        accepted: true,
        paused: wasPlaying && claim.pausePeer,
        song: track,
        queue: [track, nextTrack],
        positionMs: 43150,
        playing: wasPlaying,
      };
    },
  });
  let devicesChangedCount = 0;
  const receiver = createLanSyncTransport({
    deviceId: 'dev-phone',
    deviceName: 'Mate 70',
    platform: 'harmony',
    onDevicesChanged: () => { devicesChangedCount += 1; },
  });
  t.after(() => {
    source.stop();
    receiver.stop();
    bus.restore();
  });

  try {
    await source.start();
    await receiver.start();
  } finally {
    bus.restore();
  }

  source.announceNow();
  const peers = receiver.listDevices();
  assert.equal(peers.length, 1);
  assert.equal(peers[0].id, 'dev-pc');
  assert.ok(peers[0].playback, 'Receiver should see source playback summary');
  assert.equal(peers[0].playback.songKey, 'wy:1901371647');
  assert.equal(peers[0].playback.playing, true);
  assert.equal(peers[0].playback.positionMs, 42800);
  assert.ok(peers[0].playback.peerClockAgeMs >= 0 && peers[0].playback.peerClockAgeMs <= 5000);

  // Claim handoff via HTTP: returns full queue + exact position and pauses source.
  const res = await receiver.claimHandoff('dev-pc', 'wy:1901371647');
  assert.equal(res.accepted, true);
  assert.equal(res.paused, true);
  assert.equal(res.positionMs, 43150);
  assert.equal(res.song.id, '1901371647');
  assert.equal(res.queue.length, 2);
  assert.equal(res.queue[1].id, '0039MnYb0qxYhV');
  assert.equal(sourcePlaying, false);
  assert.equal(receivedClaim.peerId, 'dev-phone');
  assert.equal(Boolean(receivedClaim.viaUdp), false);

  // Paused state is ALSO advertised so another device can still resume/handoff it.
  const beforePausedCount = devicesChangedCount;
  source.announceNow();
  assert.ok(devicesChangedCount > beforePausedCount, 'devices-changed should fire when peer transitions from playing to paused');
  const pausedPeer = receiver.listDevices()[0];
  assert.equal(pausedPeer.playback.playing, false);
});

test('LAN handoff falls back to UDP pause claim when peer HTTP port is unreachable', async t => {
  const bus = createMockUdpBus();
  let udpClaimReceived = null;
  const source = createLanSyncTransport({
    deviceId: 'dev-android',
    deviceName: 'Android Phone',
    platform: 'android',
    onHandoffClaim: (claim) => {
      udpClaimReceived = claim;
      return { accepted: true, paused: true };
    },
  });
  const receiver = createLanSyncTransport({
    deviceId: 'dev-win',
    deviceName: 'Windows PC',
    platform: 'win32',
  });
  t.after(() => {
    source.stop();
    receiver.stop();
    bus.restore();
  });

  try {
    await source.start();
    await receiver.start();
  } finally {
    bus.restore();
  }

  // Inject a peer whose HTTP port is unreachable (port 1) directly into receiver's UDP socket.
  const receiverSocket = bus.sockets[1];
  receiverSocket.emit('message', Buffer.from(JSON.stringify({
    protocol: PROTOCOL,
    type: 'announce',
    id: 'dev-android',
    name: 'Android Phone',
    platform: 'android',
    port: 1,
    receiveMode: 'pull',
    ts: Date.now(),
    playback: {
      rev: Date.now(),
      songKey: 'tx:0039MnYb0qxYhV',
      source: 'tx',
      id: '0039MnYb0qxYhV',
      name: '晴天',
      singer: '周杰伦',
      durationMs: 269000,
      positionMs: 12000,
      playing: true,
      updatedAt: Date.now(),
    },
  })), { address: '127.0.0.1' });

  const res = await receiver.claimHandoff('dev-android', 'tx:0039MnYb0qxYhV');
  assert.equal(res.accepted, false);
  assert.equal(res.viaUdp, true);
  assert.ok(udpClaimReceived, 'Source should receive UDP fallback handoff-claim');
  assert.equal(udpClaimReceived.viaUdp, true);
  assert.equal(udpClaimReceived.peerId, 'dev-win');
  assert.equal(udpClaimReceived.songKey, 'tx:0039MnYb0qxYhV');
});
