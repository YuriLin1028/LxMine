import { socket, connection } from '@kit.NetworkKit';
import { wifiManager } from '@kit.ConnectivityKit';
import { buffer } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';

// 鸿蒙端局域网发现：与 Windows 端共用 docs/LANSYNC.md 的 UDP 广播协议。
// 只负责「看见谁在线」，推送与接收由后续 LanSyncService 负责。

export interface LanPlaybackSummary {
  rev: number;
  songKey: string;
  source: string;
  id: string;
  name: string;
  singer: string;
  albumName: string;
  albumId?: string;
  coverUrl: string;
  durationMs: number;
  positionMs: number;
  playing: boolean;
  updatedAt: number;
  receivedAt?: number;
  peerClockAgeMs?: number;
  hash?: string;
  strMediaMid?: string;
  songId?: string;
}

export interface LanHandoffClaimRequest {
  peerId: string;
  peerName: string;
  peerPlatform: string;
  songKey: string;
  pausePeer: boolean;
  viaUdp?: boolean;
}

export interface LanDevice {
  id: string;
  name: string;
  platform: string;
  address: string;
  port: number;
  lastSeen: number;
  ssid?: string;
  receiveMode?: string;
  autoSyncPlaylists?: boolean;
  syncDigest?: string;
  playback?: LanPlaybackSummary | null;
}

export interface PullSyncRequest { id: string; receiverId: string; kind?: string; }

export interface AnnounceMessage {
  protocol?: string;
  type?: string;
  id?: string;
  name?: string;
  platform?: string;
  port?: number;
  ssid?: string;
  receiveMode?: string;
  autoSyncPlaylists?: boolean;
  syncDigest?: string;
  playback?: LanPlaybackSummary | null;
  ts?: number;
  fromId?: string;
  fromName?: string;
  fromPlatform?: string;
  targetId?: string;
  songKey?: string;
}

interface OutgoingAnnouncePayload {
  protocol: string;
  type: string;
  id: string;
  name: string;
  platform: string;
  port: number;
  autoSyncPlaylists: boolean;
  syncDigest: string;
  pullRequests: PullSyncRequest[];
  ssid: string;
  ts: number;
  playback?: LanPlaybackSummary;
}

function sanitizeLanPlayback(raw: LanPlaybackSummary | null | undefined, msgTs?: number): LanPlaybackSummary | null {
  if (!raw || typeof raw !== 'object') return null;
  const id = typeof raw.id === 'string' ? raw.id.trim() : '';
  const source = typeof raw.source === 'string' ? raw.source.trim() : '';
  const name = typeof raw.name === 'string' ? raw.name.trim() : '';
  if (!id || !name || source === 'local' || id.startsWith('local:')) return null;
  const now = Date.now();
  const updatedAt = typeof raw.updatedAt === 'number' && Number.isFinite(raw.updatedAt) ? raw.updatedAt : (msgTs ?? now);
  const refTs = typeof msgTs === 'number' && Number.isFinite(msgTs) ? msgTs : now;
  const peerClockAgeMs = Math.max(0, Math.min(5000, refTs - updatedAt));
  const durationMs = typeof raw.durationMs === 'number' && Number.isFinite(raw.durationMs) ? Math.max(0, Math.round(raw.durationMs)) : 0;
  const positionMs = typeof raw.positionMs === 'number' && Number.isFinite(raw.positionMs) ? Math.max(0, Math.round(raw.positionMs)) : 0;
  const srcClean = source || 'wy';
  const songKey = (typeof raw.songKey === 'string' && raw.songKey.trim()) ? raw.songKey.trim().slice(0, 120) : `${srcClean}:${id}`;
  const out: LanPlaybackSummary = {
    rev: typeof raw.rev === 'number' && Number.isFinite(raw.rev) ? raw.rev : updatedAt,
    songKey,
    source: srcClean.slice(0, 24),
    id: id.slice(0, 100),
    name: name.slice(0, 96),
    singer: typeof raw.singer === 'string' ? raw.singer.slice(0, 80) : '',
    albumName: typeof raw.albumName === 'string' ? raw.albumName.slice(0, 80) : '',
    albumId: typeof raw.albumId === 'string' ? raw.albumId.slice(0, 64) : '',
    coverUrl: typeof raw.coverUrl === 'string' && /^https?:\/\//i.test(raw.coverUrl) ? raw.coverUrl.slice(0, 260) : '',
    durationMs,
    positionMs,
    playing: raw.playing === true,
    updatedAt,
    receivedAt: now,
    peerClockAgeMs,
  };
  if (typeof raw.hash === 'string' && raw.hash) out.hash = raw.hash.slice(0, 80);
  if (typeof raw.strMediaMid === 'string' && raw.strMediaMid) out.strMediaMid = raw.strMediaMid.slice(0, 80);
  if (typeof raw.songId === 'string' && raw.songId) out.songId = raw.songId.slice(0, 64);
  return out;
}

function lanPlaybackChanged(prev: LanPlaybackSummary | null | undefined, next: LanPlaybackSummary | null | undefined): boolean {
  if (!prev && !next) return false;
  if (!prev || !next) return true;
  if (prev.songKey !== next.songKey || prev.playing !== next.playing) return true;
  if (prev.name !== next.name || prev.singer !== next.singer || prev.coverUrl !== next.coverUrl) return true;
  if (prev.rev !== next.rev) return true;
  const prevRecv = prev.receivedAt ?? prev.updatedAt;
  const nextRecv = next.receivedAt ?? Date.now();
  const prevLive = prev.playing ? (prev.positionMs + (prev.peerClockAgeMs ?? 0) + Math.max(0, nextRecv - prevRecv)) : prev.positionMs;
  const nextLive = next.positionMs + (next.peerClockAgeMs ?? 0);
  return Math.abs(nextLive - prevLive) >= 2500;
}

const PROTOCOL = 'lxlia-lansync/1';
const DISCOVERY_PORT = 41234;
const ANNOUNCE_INTERVAL_MS = 3000;
const STALE_MS = 10000;

export class LanDiscovery {
  private generation: number = 0;
  private restarting: Promise<void> | null = null;
  private udp: socket.UDPSocket | null = null;
  private devices: Map<string, LanDevice> = new Map();
  private announceTimer: number = -1;
  private pruneTimer: number = -1;
  private deviceId: string;
  private deviceName: string;
  private port: number = 0;
  private ssid: string = '';
  private localIp: string = '';
  private autoSyncPlaylists: boolean = false;
  private listener: ((devices: LanDevice[]) => void) | null = null;
  private broadcasts: string[] = ['255.255.255.255'];
  private gatewayTargets: string[] = [];
  private lastReplyAt: Map<string, number> = new Map();
  private lastNetworkRefresh: number = 0;
  pendingRequests: () => PullSyncRequest[] = () => [];
  syncDigestProvider: () => string = () => '';
  playbackProvider: () => LanPlaybackSummary | null = () => null;
  onHandoffClaimUdp: ((claim: LanHandoffClaimRequest) => void) | null = null;

  constructor(deviceId: string, deviceName: string) {
    this.deviceId = deviceId;
    this.deviceName = deviceName;
  }

  /** 同步服务实际监听的端口；0 表示只发现、不接收推送。 */
  setPort(port: number): void {
    this.port = port;
  }

  onDevices(callback: (devices: LanDevice[]) => void): void {
    this.listener = callback;
  }

  recentPeer(id: string): LanDevice | undefined {
    const peer = this.devices.get(id);
    if (!peer) return undefined;
    const age = Date.now() - peer.lastSeen;
    return age >= 0 && age <= STALE_MS ? peer : undefined;
  }

  /** 当前 Wi-Fi 名称，用于向用户解释设备不在同一网络的情况。 */
  getSsid(): string { return this.ssid; }
  getLocalIp(): string { return this.localIp; }
  setAutoSync(enabled: boolean): void {
    if (this.autoSyncPlaylists === enabled) return;
    this.autoSyncPlaylists = enabled;
    this.announce();
  }

  async start(): Promise<void> {
    if (this.udp) return;
    const generation = this.generation;
    const udp = socket.constructUDPSocketInstance();
    const local: socket.NetAddress = { address: '0.0.0.0', port: DISCOVERY_PORT, family: 1 };
    try {
      await udp.bind(local);
      await udp.setExtraOptions({ broadcast: true, reuseAddress: true });
      if (generation !== this.generation) { await udp.close().catch(() => {}); return; }
    } catch (error) { await udp.close().catch(() => {}); throw new Error((error as BusinessError).message); }
    udp.on('message', (info: socket.SocketMessageInfo) => this.handleMessage(info));
    udp.on('error', (error: BusinessError) => console.warn(`[LanDiscovery] socket error: ${error.message}`));
    this.udp = udp;
    await this.refreshNetworks();
    await this.refreshSsid();
    if (generation !== this.generation || this.udp !== udp) return;
    console.info(`[LanDiscovery] listening :${DISCOVERY_PORT} sync=${this.port} ssid=${this.ssid || '-'} targets=${this.broadcasts.join(',')}`);
    this.announce();
    this.announceTimer = setInterval(() => this.announce(), ANNOUNCE_INTERVAL_MS);
    this.pruneTimer = setInterval(() => this.prune(), ANNOUNCE_INTERVAL_MS);
  }

  private detach(): socket.UDPSocket | null {
    this.generation++;
    if (this.announceTimer >= 0) clearInterval(this.announceTimer);
    if (this.pruneTimer >= 0) clearInterval(this.pruneTimer);
    this.announceTimer = -1; this.pruneTimer = -1;
    const udp = this.udp; this.udp = null;
    return udp;
  }
  stop(): void {
    const udp = this.detach();
    if (!udp) return;
    const bye = JSON.stringify({ protocol: PROTOCOL, type: 'bye', id: this.deviceId });
    const targets: Set<string> = new Set(this.broadcasts);
    this.devices.forEach((dev: LanDevice) => { if (dev.address) targets.add(dev.address); });
    targets.forEach((host: string) => {
      const target: socket.NetAddress = { address: host, port: DISCOVERY_PORT, family: 1 };
      udp.send({ data: bye, address: target }).catch(() => {});
    });
    udp.close().catch(() => {});
  }
  async restart(): Promise<void> {
    if (this.restarting) return this.restarting;
    this.restarting = this.resume();
    try { await this.restarting; } finally { this.restarting = null; }
  }
  private async resume(): Promise<void> {
    const old = this.detach(); const generation = this.generation;
    if (old) await old.close().catch(() => {});
    if (generation !== this.generation) return;
    this.devices.clear(); this.emit();
    await this.start();
  }

  private isExcludedLanInterface(iface: string): boolean {
    if (!iface) return false;
    const lower = iface.toLowerCase();
    return lower.startsWith('ancowlan') || lower.startsWith('p2p') ||
      lower.startsWith('rmnet') || lower.startsWith('ccmni') ||
      lower.startsWith('tun') || lower.startsWith('ppp') ||
      lower === 'lo' || lower.startsWith('docker') ||
      lower.startsWith('virbr') || lower.startsWith('veth');
  }

  private async refreshNetworks(): Promise<void> {
    this.lastNetworkRefresh = Date.now();
    const targets: Set<string> = new Set(['255.255.255.255']);
    const gateways: Set<string> = new Set();
    const selfIps: Set<string> = new Set();
    let resolvedIp = '';
    try {
      for (const net of await connection.getAllNets()) {
        const properties = await connection.getConnectionProperties(net);
        const iface = properties.interfaceName ?? '';
        // Exclude Wi-Fi Direct (ancowlan0) and cellular/VPN/virtual interfaces,
        // while allowing both wlan* and wired Ethernet (eth*/en*) on HarmonyOS 2in1 PC.
        if (this.isExcludedLanInterface(iface)) continue;
        for (const link of properties.linkAddresses) {
          const parts = link.address.address.split('.').map((part: string) => Number(part));
          if (parts.length !== 4 || parts[0] === 127 || (parts[0] === 169 && parts[1] === 254) || link.prefixLength < 1 || link.prefixLength > 30) continue;
          if (parts[0] === 172 && parts[1] === 17) continue;
          selfIps.add(link.address.address);
          if (!resolvedIp) resolvedIp = link.address.address;
          const ip = ((parts[0] << 24) | (parts[1] << 16) | (parts[2] << 8) | parts[3]) >>> 0;
          const mask = (0xffffffff << (32 - link.prefixLength)) >>> 0;
          const broadcast = (ip | ~mask) >>> 0;
          targets.add([24, 16, 8, 0].map((shift: number) => (broadcast >>> shift) & 255).join('.'));
          const gw = ((ip & mask) | 1) >>> 0;
          const gwStr = [24, 16, 8, 0].map((shift: number) => (gw >>> shift) & 255).join('.');
          if (!selfIps.has(gwStr)) gateways.add(gwStr);
        }
      }
      // 手机开启个人热点（SoftAP）时 getAllNets 可能不列出热点网口，补充常见热点子网广播兜底。
      let hotspotOn = false;
      try { hotspotOn = wifiManager.isHotspotActive(); } catch (_) {}
      if (hotspotOn) {
        targets.add('192.168.43.255');
        targets.add('192.168.137.255');
        targets.add('192.168.49.255');
      }
      if (resolvedIp) this.localIp = resolvedIp;
      this.broadcasts = Array.from(targets);
      this.gatewayTargets = Array.from(gateways).filter((g: string) => !selfIps.has(g));
    } catch (_) {}
  }
  private async refreshSsid(): Promise<void> {
    try {
      const info = await wifiManager.getLinkedInfo();
      this.ssid = info.ssid || '';
      console.info(`[LanDiscovery] wifi ${this.ssid || '-'} bssid=${info.bssid || '-'} band=${info.band}`);
    } catch (error) {
      console.info(`[LanDiscovery] wifi info unavailable: ${(error as BusinessError).message}`);
    }
  }

  private announce(address?: string): void {
    if (!this.udp) return;
    const bodyObj: OutgoingAnnouncePayload = {
      protocol: PROTOCOL,
      type: 'announce',
      id: this.deviceId,
      name: this.deviceName,
      platform: 'harmony',
      port: this.port,
      autoSyncPlaylists: this.autoSyncPlaylists,
      syncDigest: this.syncDigestProvider(),
      pullRequests: this.pendingRequests(),
      ssid: this.ssid,
      ts: Date.now(),
    };
    const pb = this.playbackProvider();
    if (pb && pb.id && pb.name && pb.source !== 'local' && !pb.id.startsWith('local:')) {
      bodyObj.playback = pb;
    }
    const payload = JSON.stringify(bodyObj);
    if (!address && Date.now() - this.lastNetworkRefresh > 15000) this.refreshNetworks().catch(() => {});
    const sendTargets: Set<string> = new Set();
    if (address) {
      sendTargets.add(address);
    } else {
      for (const h of this.broadcasts) sendTargets.add(h);
      for (const g of this.gatewayTargets) sendTargets.add(g);
      this.devices.forEach((dev: LanDevice) => { if (dev.address) sendTargets.add(dev.address); });
    }
    sendTargets.forEach((host: string) => {
      const target: socket.NetAddress = { address: host, port: DISCOVERY_PORT, family: 1 };
      this.udp?.send({ data: payload, address: target }).catch((error: BusinessError) => {
        console.warn(`[LanDiscovery] announce failed: ${error.message}`);
      });
    });
  }

  /** 接收来自 TCP /lxlia-sync/announce 或 UDP 发现的对端宣告，持续单播回礼保障热点双向可见。 */
  injectPeer(parsed: AnnounceMessage, remoteAddress: string, replyUdp: boolean = true): void {
    if (!parsed || parsed.protocol !== PROTOCOL || parsed.id === this.deviceId || !parsed.id) return;
    if (parsed.type === 'bye') {
      if (this.devices.delete(parsed.id)) this.emit();
      return;
    }
    if (!parsed.port || parsed.port < 1 || parsed.port > 65535) return;
    const cleanAddr = remoteAddress.replace(/^::ffff:/, '').trim();
    if (!cleanAddr) return;
    const now = Date.now();
    const previous = this.devices.get(parsed.id);
    const firstSeen = !previous;
    const nextPlayback = sanitizeLanPlayback(parsed.playback, parsed.ts);
    const device: LanDevice = {
      id: parsed.id,
      name: parsed.name ?? 'LxMine',
      platform: parsed.platform ?? 'unknown',
      address: cleanAddr,
      port: parsed.port ?? 0,
      lastSeen: now,
      ssid: parsed.ssid ?? '',
      receiveMode: parsed.receiveMode === 'pull' ? 'pull' : 'direct',
      autoSyncPlaylists: parsed.autoSyncPlaylists === true,
      syncDigest: typeof parsed.syncDigest === 'string' ? parsed.syncDigest : '',
      playback: nextPlayback,
    };
    this.devices.set(device.id, device);
    const lastReplied = this.lastReplyAt.get(device.id) ?? 0;
    if (replyUdp && (firstSeen || now - lastReplied >= 2000)) {
      this.lastReplyAt.set(device.id, now);
      if (firstSeen) {
        console.info(`[LanDiscovery] seen ${device.name} ${device.address}:${device.port} ssid=${device.ssid || '-'}`);
      }
      this.announce(cleanAddr);
    }
    const changed = !previous ||
      previous.name !== device.name ||
      previous.address !== device.address ||
      previous.port !== device.port ||
      previous.ssid !== device.ssid ||
      previous.receiveMode !== device.receiveMode ||
      previous.autoSyncPlaylists !== device.autoSyncPlaylists ||
      previous.syncDigest !== device.syncDigest ||
      lanPlaybackChanged(previous.playback, device.playback);
    if (changed) this.emit();
  }

  private handleMessage(info: socket.SocketMessageInfo): void {
    let parsed: AnnounceMessage;
    try {
      parsed = JSON.parse(buffer.from(info.message).toString()) as AnnounceMessage;
    } catch (error) {
      return;
    }
    if (parsed.type === 'handoff-claim') {
      if (parsed.protocol === PROTOCOL && parsed.targetId === this.deviceId && parsed.fromId && parsed.fromId !== this.deviceId) {
        this.onHandoffClaimUdp?.({
          peerId: parsed.fromId,
          peerName: parsed.fromName ?? 'LxMine',
          peerPlatform: parsed.fromPlatform ?? 'unknown',
          songKey: parsed.songKey ?? '',
          pausePeer: true,
          viaUdp: true,
        });
      }
      return;
    }
    if (parsed.type !== 'bye' && parsed.type !== 'announce') return;
    this.injectPeer(parsed, info.remoteInfo.address, true);
  }

  sendUdpHandoffClaim(address: string, targetId: string, songKey: string): void {
    if (!this.udp || !address || !targetId) return;
    const payload = JSON.stringify({
      protocol: PROTOCOL,
      type: 'handoff-claim',
      fromId: this.deviceId,
      fromName: this.deviceName,
      fromPlatform: 'harmony',
      targetId,
      songKey,
      ts: Date.now(),
    });
    const target: socket.NetAddress = { address, port: DISCOVERY_PORT, family: 1 };
    this.udp.send({ data: payload, address: target }).catch(() => {});
  }

  announceTo(address: string): void {
    if (address) this.announce(address);
    this.announce();
  }

  private prune(): void {
    const now = Date.now();
    let changed = false;
    const stale: string[] = [];
    this.devices.forEach((device: LanDevice) => {
      if (now - device.lastSeen > STALE_MS) stale.push(device.id);
    });
    for (const id of stale) {
      this.devices.delete(id);
      changed = true;
    }
    if (changed) this.emit();
  }

  announceNow(): void { this.announce(); }

  private emit(): void {
    if (!this.listener) return;
    const list: LanDevice[] = [];
    this.devices.forEach((device: LanDevice) => list.push(device));
    this.listener(list);
  }
}
