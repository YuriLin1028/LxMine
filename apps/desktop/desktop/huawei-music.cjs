'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const http = require('node:http');
const os = require('node:os');
const path = require('node:path');
const {
  DEFAULT_DESKTOP_REDIRECT_URI,
  HUAWEI_MUSIC_USER_AGENT,
  MAX_RESPONSE_BYTES,
  HUAWEI_MUSIC_ENDPOINTS,
  HuaweiApiError,
  isHuaweiAuthExpiredError,
  isHuaweiPreviewPlayback,
  maskHuaweiAccount,
  defaultHuaweiConfig,
  normalizeHuaweiConfig,
  publicHuaweiConfig,
  generatePkcePair,
  generateOAuthState,
  buildAuthorizationUrl,
  parseCallbackInput,
  decodeIdTokenProfile,
  buildBaselineDigestHeader,
  buildQueryString,
  parseHuaweiApiResponse,
  extractCoverUrl,
  normalizeHuaweiSong,
  normalizeHuaweiPlaylistEntry,
  normalizeHuaweiArtist,
  normalizeHuaweiAlbum,
  normalizeSubscription,
} = require('../shared/huawei-music-catalog.cjs');
const { toMineTrack, qualityOf } = require('../shared/lxmine-track.cjs');

const STATE_FILE_NAME = 'huawei-music-state.json';
const VAULT_FILE_NAME = 'huawei-music-vault.json';
const CREDENTIALS_FILE_NAME = '.huawei-music-credentials.json';
const AUTH_TIMEOUT_MS = 5 * 60 * 1000;
const SESSION_PROACTIVE_REFRESH_MS = 10 * 60 * 1000;
const OAUTH_REFRESH_LEAD_MS = 10 * 60 * 1000;
const KEEP_ALIVE_INTERVAL_MS = 8 * 60 * 1000;
const SILENT_RELOGIN_COOLDOWN_MS = 60 * 1000;
const SILENT_RELOGIN_VERIFY_COOLDOWN_MS = 3 * 60 * 1000;
const SILENT_RELOGIN_TIMEOUT_MS = 12 * 1000;
const MAX_FAVORITE_PAGES = 20;
const MAX_PLAYLIST_LIST_PAGES = 10;
const MAX_PLAYLIST_TRACK_PAGES = 20;
const PAGE_LIMIT = 50;

function buildHuaweiAutofillScript(account, password) {
  const safeAccount = JSON.stringify(String(account || ''));
  const safePassword = JSON.stringify(String(password || ''));
  return `(function(){
    try {
      const account = ${safeAccount};
      const password = ${safePassword};
      const txt = (document.body && document.body.innerText || '').slice(0, 6000);
      const hasVisible = (sel) => {
        const list = document.querySelectorAll(sel);
        for (const el of list) {
          const r = el.getBoundingClientRect();
          const st = window.getComputedStyle(el);
          if (r.width > 12 && r.height > 12 && st.visibility !== 'hidden' && st.display !== 'none' && Number(st.opacity || 1) > 0.05) return true;
        }
        return false;
      };
      if (/账号或密码错误|密码错误|密码不正确|帐号或密码错误/.test(txt)) {
        return { status: 'invalid-credentials', message: '华为账号或密码错误，请重新核对后登录' };
      }
      const isVisibleInput = (el) => {
        if (!el || el.disabled || el.readOnly) return false;
        const r = el.getBoundingClientRect();
        const st = window.getComputedStyle(el);
        return r.width > 40 && r.height > 14 && st.visibility !== 'hidden' && st.display !== 'none' && Number(st.opacity || 1) > 0.05;
      };
      const strictChallengeSelectors = [
        'iframe[src*="captcha"]','iframe[src*="geetest"]','[class*="sliderVerify"]','[class*="captchaBox"]',
        'input[name*="authCode"]','input[name*="smsCode"]','input[placeholder*="短信验证码"]','input[placeholder*="邮箱验证码"]','input[placeholder*="图形验证码"]'
      ];
      if (strictChallengeSelectors.some(hasVisible)) {
        return { status: 'challenge' };
      }
      const pwdEl = document.querySelector('input[ht="input_pwdlogin_pwd"]') ||
        Array.from(document.querySelectorAll('input[type="password"]')).find(isVisibleInput) || null;
      const hasVisiblePwd = Boolean(pwdEl && isVisibleInput(pwdEl));
      // 注意：华为标准密码登录页自带「短信验证码登录」页签按钮，绝不能仅凭「短信验证码」四字误判为安全验证！
      const explicitChallengeRe = /请完成安全验证|需要安全验证|拖动滑块|拼图验证|图形验证|双重验证|二次验证|验证您的身份|身份验证|请输入短信验证码|请输入邮箱验证码|请输入图形验证码/;
      if (!hasVisiblePwd) {
        const tabCandidates = Array.from(document.querySelectorAll('a,button,span,div,[role="tab"]'));
        const pwdTab = tabCandidates.find((el) => {
          const t = (el.textContent || '').trim();
          if (t.length < 2 || t.length > 14) return false;
          if (!/密码登录|账号密码|帐号密码/.test(t)) return false;
          const r = el.getBoundingClientRect();
          return r.width > 16 && r.height > 12;
        });
        if (pwdTab && !window.__lxHwSwitchedPwdTab) {
          window.__lxHwSwitchedPwdTab = true;
          pwdTab.click();
          return { status: 'switching-tab' };
        }
        if (explicitChallengeRe.test(txt)) {
          return { status: 'challenge' };
        }
        return { status: 'waiting' };
      }
      if (window.__lxHwAutofillSubmitted) {
        if (explicitChallengeRe.test(txt)) {
          return { status: 'challenge' };
        }
        return { status: 'submitted' };
      }
      const rawAcct = document.querySelector('input[ht="input_pwdlogin_account"]');
      const acctEl = (rawAcct && isVisibleInput(rawAcct))
        ? rawAcct
        : (Array.from(document.querySelectorAll('input[type="text"],input[type="tel"],input[type="email"],input:not([type])')).find((el) => {
            if (!isVisibleInput(el)) return false;
            const meta = ((el.name || '') + ' ' + (el.id || '') + ' ' + (el.placeholder || '') + ' ' + (el.getAttribute('ht') || '') + ' ' + (el.getAttribute('autocomplete') || '')).toLowerCase();
            if (/captcha|verify|code|search/.test(meta)) return false;
            return true;
          }) || null);
      if (!acctEl || !pwdEl) return { status: 'waiting' };
      const setNative = (el, val) => {
        const proto = Object.getPrototypeOf(el);
        const desc = Object.getOwnPropertyDescriptor(proto, 'value') || Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value');
        if (desc && typeof desc.set === 'function') desc.set.call(el, val);
        else el.value = val;
        el.dispatchEvent(new Event('input', { bubbles: true }));
        el.dispatchEvent(new Event('change', { bubbles: true }));
        el.dispatchEvent(new KeyboardEvent('keyup', { bubbles: true, key: 'a' }));
      };
      if (acctEl.value !== account) {
        acctEl.focus();
        setNative(acctEl, account);
      }
      if (pwdEl.value !== password) {
        pwdEl.focus();
        setNative(pwdEl, password);
      }
      const rememberBox = document.querySelector('input[type="checkbox"][name*="remember"],input[type="checkbox"][id*="remember"]');
      if (rememberBox && !rememberBox.checked) {
        try { rememberBox.click(); } catch (_) {}
      }
      const btnCandidates = Array.from(document.querySelectorAll('.hwid-login-btn,button,input[type="submit"],[role="button"],.hwid-btn,.hwid-btn-primary')).filter((el) => {
        const r = el.getBoundingClientRect();
        const st = window.getComputedStyle(el);
        return r.width > 40 && r.height > 20 && st.visibility !== 'hidden' && st.display !== 'none';
      });
      const submitBtn = btnCandidates.find((el) => {
        const t = (el.textContent || el.value || '').trim();
        const cls = String(el.className || '');
        const ht = String(el.getAttribute('ht') || '');
        if (/取消|注册|忘记|扫码|短信|验证码/.test(t)) return false;
        return /^登录$|^登\\s*录$|sign\\s*in|log\\s*in/i.test(t) || /hwid-login-btn|btn-primary|login_btn|submit/i.test(cls + ' ' + ht);
      });
      if (!submitBtn) return { status: 'filled-no-submit' };
      const isDisabled = Boolean(submitBtn.disabled) || /disabled/i.test(String(submitBtn.className || ''));
      if (isDisabled) {
        try { pwdEl.blur(); } catch (_) {}
        return { status: 'waiting-enable' };
      }
      window.__lxHwAutofillSubmitted = true;
      setTimeout(() => { try { submitBtn.click(); } catch (_) {} }, 160);
      return { status: 'submitting' };
    } catch (e) {
      return { status: 'error', message: String(e && e.message || e) };
    }
  })()`;
}

function renderAuthResultHtml(ok, message) {
  const title = ok ? '华为账号授权成功' : '华为账号授权未完成';
  const color = ok ? '#34C759' : '#FF453A';
  const safeMsg = String(message || '').replace(/[&<>"]/g, (ch) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[ch]));
  return `<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><title>${title} - LxMine</title>
<style>body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;background:#111317;color:#f5f7fa;}
.card{max-width:420px;padding:28px 32px;border-radius:20px;background:rgba(255,255,255,.07);border:1px solid rgba(255,255,255,.12);text-align:center;}
.dot{width:14px;height:14px;border-radius:50%;background:${color};margin:0 auto 14px;}
h1{font-size:19px;margin:0 0 10px;}p{font-size:13px;line-height:1.6;color:rgba(245,247,250,.76);margin:0;}</style></head>
<body><div class="card"><div class="dot"></div><h1>${title}</h1><p>${safeMsg}</p></div></body></html>`;
}

function readJsonFileSafe(filePath) {
  try {
    if (!filePath || !fs.existsSync(filePath)) return null;
    const raw = fs.readFileSync(filePath, 'utf8');
    const parsed = JSON.parse(raw);
    return parsed && typeof parsed === 'object' ? parsed : null;
  } catch (_) {
    return null;
  }
}

function readEnvCredentials() {
  const env = process.env || {};
  const map = {
    clientId: env.HUAWEI_MUSIC_CLIENT_ID || env.HMS_CLIENT_ID || '',
    clientSecret: env.HUAWEI_MUSIC_CLIENT_SECRET || env.HMS_CLIENT_SECRET || '',
    redirectUri: env.HUAWEI_MUSIC_REDIRECT_URI || '',
    scopes: env.HUAWEI_MUSIC_SCOPES || '',
    oauthAuthorizeUrl: env.HUAWEI_MUSIC_OAUTH_AUTHORIZE_URL || '',
    oauthTokenUrl: env.HUAWEI_MUSIC_OAUTH_TOKEN_URL || '',
    apiHost: env.HUAWEI_MUSIC_API_HOST || '',
    digestUsername: env.HUAWEI_MUSIC_DIGEST_USERNAME || '',
    digestSecret: env.HUAWEI_MUSIC_DIGEST_SECRET || '',
    digestMode: env.HUAWEI_MUSIC_DIGEST_MODE || '',
  };
  const out = {};
  for (const [k, v] of Object.entries(map)) {
    if (String(v || '').trim()) out[k] = String(v).trim();
  }
  return out;
}

class HuaweiMusicService {
  constructor({ userDataPath, appDir = '', library = null, shell = null, fetchImpl = null, silentReloginImpl = null, onChange = null } = {}) {
    this.userDataPath = String(userDataPath || '');
    this.appDir = String(appDir || '');
    this.library = library;
    this.shell = shell;
    this._customFetch = typeof fetchImpl === 'function';
    this.fetchImpl = this._customFetch ? fetchImpl : (...args) => globalThis.fetch(...args);
    this.silentReloginImpl = typeof silentReloginImpl === 'function' ? silentReloginImpl : null;
    this.onChange = typeof onChange === 'function' ? onChange : () => {};
    this.statePath = this.userDataPath ? path.join(this.userDataPath, STATE_FILE_NAME) : '';
    this.vaultPath = this.userDataPath ? path.join(this.userDataPath, VAULT_FILE_NAME) : '';

    this.state = {
      config: defaultHuaweiConfig(DEFAULT_DESKTOP_REDIRECT_URI),
      oauth: { accessToken: '', refreshToken: '', expiresAt: 0, idToken: '', scope: '' },
      session: { token: '', snsUserID: '', updatedAt: 0 },
      account: { displayName: '', avatarUrl: '', sub: '' },
      membership: null,
      syncStats: null,
      cachedFavorites: [],
      localAddedFavorites: [],
      localRemovedFavoriteIds: [],
      cachedRecent: [],
      cachedPlaylists: [],
      manuallyLoggedOut: false,
      lastError: '',
    };

    this.pendingAuth = null;
    this.activeLoginWindow = null;
    this.silentLoginWindow = null;
    this.urlCache = new Map();
    this.blockedCdnHosts = new Map();
    this.refreshPromise = null;
    this.silentReloginPromise = null;
    this.lastSilentReloginAt = 0;
    this.lastSilentReloginNeedsVerify = false;
    this.keepAliveTimer = null;
    this.startupKeepAliveTimer = null;
    this.syncPromise = null;
    this._vaultSummary = { saved: false, maskedAccount: '', autoRelogin: false, updatedAt: 0 };
    this._loadPersistedState();
    this._loadVaultSummary();
    this._syncKeepAliveTimer();
  }

  _loadExternalDefaults() {
    const candidates = [
      process.env.HUAWEI_MUSIC_CONFIG_FILE,
      this.userDataPath ? path.join(this.userDataPath, CREDENTIALS_FILE_NAME) : '',
      this.appDir ? path.join(this.appDir, CREDENTIALS_FILE_NAME) : '',
    ].filter(Boolean);
    let merged = {};
    for (const file of candidates) {
      const data = readJsonFileSafe(file);
      if (data) merged = { ...merged, ...data };
    }
    return { ...merged, ...readEnvCredentials() };
  }

  _loadPersistedState() {
    const external = this._loadExternalDefaults();
    const persisted = readJsonFileSafe(this.statePath);
    const mergedConfig = {
      ...external,
      ...(persisted && persisted.config && typeof persisted.config === 'object' ? persisted.config : {}),
    };
    // 若磁盘未填 clientId / digestUsername，则允许由本机凭据文件或环境变量补齐。
    if (!mergedConfig.clientId && external.clientId) mergedConfig.clientId = external.clientId;
    if (!mergedConfig.clientSecret && external.clientSecret) mergedConfig.clientSecret = external.clientSecret;
    if (!mergedConfig.digestUsername && external.digestUsername) mergedConfig.digestUsername = external.digestUsername;
    if (!mergedConfig.digestSecret && external.digestSecret) mergedConfig.digestSecret = external.digestSecret;
    this.state.config = normalizeHuaweiConfig(mergedConfig, DEFAULT_DESKTOP_REDIRECT_URI);

    if (persisted && persisted.oauth && typeof persisted.oauth === 'object') {
      this.state.oauth = {
        accessToken: String(persisted.oauth.accessToken || ''),
        refreshToken: String(persisted.oauth.refreshToken || ''),
        expiresAt: Number(persisted.oauth.expiresAt || 0) || 0,
        idToken: String(persisted.oauth.idToken || ''),
        scope: String(persisted.oauth.scope || ''),
      };
    }
    if (persisted && persisted.session && typeof persisted.session === 'object') {
      this.state.session = {
        token: String(persisted.session.token || ''),
        snsUserID: String(persisted.session.snsUserID || ''),
        updatedAt: Number(persisted.session.updatedAt || 0) || 0,
      };
    }
    if (persisted && persisted.account && typeof persisted.account === 'object') {
      this.state.account = {
        displayName: String(persisted.account.displayName || ''),
        avatarUrl: String(persisted.account.avatarUrl || ''),
        sub: String(persisted.account.sub || ''),
      };
    }
    if (persisted && persisted.membership && typeof persisted.membership === 'object') {
      this.state.membership = persisted.membership;
    }
    if (persisted && persisted.syncStats && typeof persisted.syncStats === 'object') {
      this.state.syncStats = persisted.syncStats;
    }
    if (persisted && Array.isArray(persisted.cachedFavorites)) {
      this.state.cachedFavorites = persisted.cachedFavorites.slice(0, 2000);
    }
    if (persisted && Array.isArray(persisted.localAddedFavorites)) {
      this.state.localAddedFavorites = persisted.localAddedFavorites.slice(0, 1000);
    }
    if (persisted && Array.isArray(persisted.localRemovedFavoriteIds)) {
      this.state.localRemovedFavoriteIds = persisted.localRemovedFavoriteIds.slice(0, 1000);
    }
    if (persisted && Array.isArray(persisted.cachedRecent)) {
      this.state.cachedRecent = persisted.cachedRecent.slice(0, 500);
    }
    if (persisted && Array.isArray(persisted.cachedPlaylists)) {
      this.state.cachedPlaylists = persisted.cachedPlaylists.slice(0, 100);
    }
    if (persisted && typeof persisted.manuallyLoggedOut === 'boolean') {
      this.state.manuallyLoggedOut = persisted.manuallyLoggedOut;
    }
  }

  _deriveVaultKey() {
    let user = 'local';
    try { user = os.userInfo().username || 'local'; } catch (_) {}
    const seed = `${os.hostname()}|${user}|${this.userDataPath}|lxmine-hw-vault-v1`;
    return crypto.scryptSync(seed, 'lxmine-huawei-credential-salt-2026', 32);
  }

  _encryptVaultPayload(payload) {
    const json = JSON.stringify(payload);
    try {
      const electron = require('electron');
      if (electron && electron.safeStorage && typeof electron.safeStorage.isEncryptionAvailable === 'function' && electron.safeStorage.isEncryptionAvailable()) {
        const cipherBuf = electron.safeStorage.encryptString(json);
        return { v: 1, mode: 'dpapi', data: cipherBuf.toString('base64') };
      }
    } catch (_) {}
    const key = this._deriveVaultKey();
    const iv = crypto.randomBytes(12);
    const cipher = crypto.createCipheriv('aes-256-gcm', key, iv);
    const enc = Buffer.concat([cipher.update(json, 'utf8'), cipher.final()]);
    const tag = cipher.getAuthTag();
    return {
      v: 1,
      mode: 'aes-256-gcm',
      iv: iv.toString('base64'),
      tag: tag.toString('base64'),
      data: enc.toString('base64'),
    };
  }

  _decryptVaultPayload(rawObj) {
    if (!rawObj || typeof rawObj !== 'object' || !rawObj.data) return null;
    try {
      let jsonText = '';
      if (rawObj.mode === 'dpapi') {
        const electron = require('electron');
        if (!electron || !electron.safeStorage || typeof electron.safeStorage.decryptString !== 'function') return null;
        jsonText = electron.safeStorage.decryptString(Buffer.from(String(rawObj.data), 'base64'));
      } else if (rawObj.mode === 'aes-256-gcm') {
        const key = this._deriveVaultKey();
        const iv = Buffer.from(String(rawObj.iv || ''), 'base64');
        const tag = Buffer.from(String(rawObj.tag || ''), 'base64');
        const enc = Buffer.from(String(rawObj.data), 'base64');
        const decipher = crypto.createDecipheriv('aes-256-gcm', key, iv);
        decipher.setAuthTag(tag);
        jsonText = Buffer.concat([decipher.update(enc), decipher.final()]).toString('utf8');
      } else {
        return null;
      }
      const parsed = JSON.parse(jsonText);
      if (!parsed || typeof parsed !== 'object') return null;
      const account = String(parsed.account || '').trim();
      const password = String(parsed.password || '');
      if (!account || !password) return null;
      return {
        account,
        password,
        autoRelogin: parsed.autoRelogin !== false,
        updatedAt: Number(parsed.updatedAt || 0) || 0,
      };
    } catch (_) {
      return null;
    }
  }

  _readSavedCredential() {
    if (!this.vaultPath) return null;
    const raw = readJsonFileSafe(this.vaultPath);
    if (!raw) return null;
    return this._decryptVaultPayload(raw);
  }

  _loadVaultSummary() {
    const raw = readJsonFileSafe(this.vaultPath);
    if (!raw) {
      this._vaultSummary = { saved: false, maskedAccount: '', autoRelogin: false, updatedAt: 0 };
      return;
    }
    const decrypted = this._decryptVaultPayload(raw);
    if (decrypted) {
      this._vaultSummary = {
        saved: true,
        maskedAccount: maskHuaweiAccount(decrypted.account),
        autoRelogin: decrypted.autoRelogin !== false,
        updatedAt: decrypted.updatedAt || Number(raw.updatedAt || 0) || 0,
      };
    } else {
      this._vaultSummary = {
        saved: Boolean(raw.maskedAccount),
        maskedAccount: String(raw.maskedAccount || ''),
        autoRelogin: raw.autoRelogin === true,
        updatedAt: Number(raw.updatedAt || 0) || 0,
      };
    }
  }

  getVaultSummary() {
    return { ...this._vaultSummary };
  }

  savePasswordCredential({ account = '', password = '', autoRelogin = true } = {}) {
    if (!this.vaultPath) throw new Error('无法访问本机存储目录');
    const existing = this._readSavedCredential();
    const cleanAccount = String(account || (existing && existing.account) || '').trim();
    const cleanPassword = String(password || (existing && existing.password) || '');
    if (!cleanAccount || !cleanPassword) {
      throw new Error('请输入完整的华为账号与密码');
    }
    const updatedAt = Date.now();
    const record = this._encryptVaultPayload({
      account: cleanAccount,
      password: cleanPassword,
      autoRelogin: Boolean(autoRelogin),
      updatedAt,
    });
    const maskedAccount = maskHuaweiAccount(cleanAccount);
    const envelope = {
      ...record,
      maskedAccount,
      autoRelogin: Boolean(autoRelogin),
      updatedAt,
    };
    fs.mkdirSync(path.dirname(this.vaultPath), { recursive: true });
    const tmp = `${this.vaultPath}.${process.pid}.${Date.now()}.tmp`;
    fs.writeFileSync(tmp, JSON.stringify(envelope, null, 2), { encoding: 'utf8', mode: 0o600 });
    fs.renameSync(tmp, this.vaultPath);
    this._vaultSummary = {
      saved: true,
      maskedAccount,
      autoRelogin: Boolean(autoRelogin),
      updatedAt,
    };
    this._syncKeepAliveTimer();
    this._emitChange();
    return this.getStatus();
  }

  clearPasswordCredential() {
    try {
      if (this.vaultPath && fs.existsSync(this.vaultPath)) {
        fs.unlinkSync(this.vaultPath);
      }
    } catch (_) {}
    this._vaultSummary = { saved: false, maskedAccount: '', autoRelogin: false, updatedAt: 0 };
    this._syncKeepAliveTimer();
    this._emitChange();
    return this.getStatus();
  }

  _syncKeepAliveTimer() {
    const shouldKeepAlive = Boolean(
      (this.state.session && this.state.session.token) ||
      (!this.state.manuallyLoggedOut && this._vaultSummary.saved && this._vaultSummary.autoRelogin)
    );
    if (!shouldKeepAlive) {
      if (this.keepAliveTimer) {
        clearInterval(this.keepAliveTimer);
        this.keepAliveTimer = null;
      }
      if (this.startupKeepAliveTimer) {
        clearTimeout(this.startupKeepAliveTimer);
        this.startupKeepAliveTimer = null;
      }
      return;
    }
    if (!this.keepAliveTimer) {
      this.keepAliveTimer = setInterval(() => {
        this.keepAliveTick().catch(() => {});
      }, KEEP_ALIVE_INTERVAL_MS);
      if (typeof this.keepAliveTimer.unref === 'function') {
        this.keepAliveTimer.unref();
      }
      const qaSuppressed = process.env.MINERADIO_STARTUP_QA_HIDDEN === '1' || process.env.LXMINE_DISABLE_STARTUP_KEEPALIVE === '1';
      if (!qaSuppressed && !this.startupKeepAliveTimer && this.needsSessionRefresh()) {
        this.startupKeepAliveTimer = setTimeout(() => {
          this.startupKeepAliveTimer = null;
          this.keepAliveTick().catch(() => {});
        }, 800);
        if (typeof this.startupKeepAliveTimer.unref === 'function') {
          this.startupKeepAliveTimer.unref();
        }
      }
    }
  }

  needsSessionRefresh() {
    if (this.state.manuallyLoggedOut) return false;
    if (this.refreshPromise || this.silentReloginPromise) return true;
    const now = Date.now();
    if (this.state.session && this.state.session.token) {
      const sessionAge = this.state.session.updatedAt ? now - this.state.session.updatedAt : SESSION_PROACTIVE_REFRESH_MS + 1;
      const oauthNearExpiry = Boolean(this.state.oauth.expiresAt && this.state.oauth.expiresAt <= now + OAUTH_REFRESH_LEAD_MS);
      return sessionAge >= SESSION_PROACTIVE_REFRESH_MS || oauthNearExpiry;
    }
    return Boolean(this._vaultSummary.saved && this._vaultSummary.autoRelogin);
  }

  async keepAliveTick() {
    if (this.state.manuallyLoggedOut) return false;
    const now = Date.now();
    const hasSession = Boolean(this.state.session && this.state.session.token);
    if (hasSession) {
      const sessionAge = this.state.session.updatedAt ? now - this.state.session.updatedAt : SESSION_PROACTIVE_REFRESH_MS + 1;
      const oauthNearExpiry = Boolean(this.state.oauth.expiresAt && this.state.oauth.expiresAt <= now + OAUTH_REFRESH_LEAD_MS);
      if (sessionAge >= SESSION_PROACTIVE_REFRESH_MS || oauthNearExpiry) {
        await this.refreshSessionIfNeeded(true);
        return true;
      }
      return false;
    }
    if (this._vaultSummary.saved && this._vaultSummary.autoRelogin) {
      const res = await this.trySilentRelogin('keep-alive');
      return Boolean(res && res.ok);
    }
    return false;
  }

  _persist() {
    if (!this.statePath) return;
    try {
      fs.mkdirSync(path.dirname(this.statePath), { recursive: true });
      const tmp = `${this.statePath}.${process.pid}.${Date.now()}.tmp`;
      fs.writeFileSync(tmp, JSON.stringify(this.state, null, 2), 'utf8');
      fs.renameSync(tmp, this.statePath);
    } catch (_) {}
  }

  _emitChange() {
    try {
      this.onChange(this.getStatus());
    } catch (_) {}
  }

  getEffectiveFavoriteTracks() {
    const removedSet = new Set(this.state.localRemovedFavoriteIds || []);
    const out = [];
    const seen = new Set();
    const push = (t) => {
      if (!t || !t.id) return;
      const key = `${t.lxSource || t.source || 'hw'}:${t.id}`;
      if (removedSet.has(key) || seen.has(key)) return;
      seen.add(key);
      out.push(t);
    };
    for (const t of this.state.localAddedFavorites || []) push(t);
    for (const t of this.state.cachedFavorites || []) push(t);
    return out;
  }

  getCachedTracks() {
    return {
      favorites: this.getEffectiveFavoriteTracks(),
      recent: (this.state.cachedRecent || []).slice(),
      playlists: (this.state.cachedPlaylists || []).slice(),
      mergeFavorites: this.state.config.mergeFavorites === true,
      mergeRecent: this.state.config.mergeRecent === true,
    };
  }

  async reconcileLibraryForMergeModes() {
    if (!this.library) return;
    const cfg = this.state.config;
    const favTracks = this.getEffectiveFavoriteTracks();
    const recentTracks = this.state.cachedRecent || [];
    if (cfg.mergeFavorites) {
      if (typeof this.library.deleteByPortableId === 'function') {
        await this.library.deleteByPortableId('huawei-favorites').catch(() => {});
      }
    } else if (favTracks.length && typeof this.library.upsertSyncedLists === 'function') {
      await this.library.upsertSyncedLists([{
        portableId: 'huawei-favorites',
        name: '华为音乐 · 收藏',
        customCover: (favTracks[0] && (favTracks[0].cover || favTracks[0].coverUrl)) || '',
        tracks: favTracks,
      }]).catch(() => {});
    }

    if (cfg.mergeRecent) {
      if (typeof this.library.deleteByPortableId === 'function') {
        await this.library.deleteByPortableId('huawei-recent').catch(() => {});
      }
    } else if (recentTracks.length && typeof this.library.upsertSyncedLists === 'function') {
      await this.library.upsertSyncedLists([{
        portableId: 'huawei-recent',
        name: '华为音乐 · 最近播放',
        customCover: (recentTracks[0] && (recentTracks[0].cover || recentTracks[0].coverUrl)) || '',
        tracks: recentTracks,
      }]).catch(() => {});
    }
  }

  async resolveHuaweiSongCode(song) {
    if (!song) return '';
    const src = song.lxSource || (song.provider === 'huawei' ? 'hw' : (song.source === 'huawei' ? 'hw' : (song.source || '')));
    if (src === 'hw' && song.id) return String(song.id).trim();
    const name = String(song.name || song.title || '').trim();
    const artist = String(song.singer || song.artist || '').trim();
    if (!name) return '';
    try {
      const q = artist ? `${name} ${artist.split(/[/,&、]/)[0].trim()}` : name;
      const res = await this.search({ query: q, type: 'music', page: 1, limit: 10 });
      const list = Array.isArray(res && res.items) ? res.items : [];
      const norm = (s) => String(s || '').toLowerCase().replace(/[\s\-_()（）【】[\]·.,'"]+/g, '');
      const targetName = norm(name);
      const targetArtist = norm(artist.split(/[/,&、]/)[0] || '');
      const targetDur = Number(song.durationMs || song.dt || 0) || 0;
      const durOk = (c) => targetDur <= 0 || !c.durationMs || Math.abs(Number(c.durationMs) - targetDur) <= 8000;
      const exact = list.find((c) => norm(c.name) === targetName && (!targetArtist || norm(c.singer || c.artist).includes(targetArtist)) && durOk(c))
        || list.find((c) => norm(c.name) === targetName && (!targetArtist || norm(c.singer || c.artist).includes(targetArtist)));
      const partial = exact
        || list.find((c) => (norm(c.name).includes(targetName) || targetName.includes(norm(c.name))) && (!targetArtist || norm(c.singer || c.artist).includes(targetArtist)) && durOk(c))
        || list.find((c) => (norm(c.name).includes(targetName) || targetName.includes(norm(c.name))) && durOk(c))
        || (!targetArtist ? list.find((c) => norm(c.name).includes(targetName) || targetName.includes(norm(c.name))) : null);
      return partial && partial.id ? String(partial.id).trim() : '';
    } catch (_) {
      return '';
    }
  }

  async toggleHuaweiFavoriteLocal(song, wantOverride) {
    if (!song || !song.id) throw new Error('无效曲目');
    const src = song.lxSource || (song.provider === 'huawei' ? 'hw' : (song.source === 'huawei' ? 'hw' : (song.source || 'hw')));
    const key = `${src}:${song.id}`;
    const eff = this.getEffectiveFavoriteTracks();
    const exists = eff.some((t) => `${t.lxSource || t.source || 'hw'}:${t.id}` === key || (song.name && t.name === song.name && (t.artist || t.singer) === (song.artist || song.singer)));
    const want = typeof wantOverride === 'boolean' ? wantOverride : !exists;

    let cloudSynced = false;
    let cloudNote = '';
    let matchedHwId = src === 'hw' ? String(song.id) : '';
    if (this.state.session && this.state.session.token) {
      try {
        if (!matchedHwId) matchedHwId = await this.resolveHuaweiSongCode(song);
        if (matchedHwId) {
          await this.call(want ? 'favorite-create' : 'favorite-delete', {
            body: { contentType: '1', contentID: matchedHwId },
          });
          cloudSynced = true;
        } else {
          cloudNote = '华为曲库未匹配到同曲目，已保存在本地同步列表';
        }
      } catch (err) {
        cloudNote = `云端同步失败（${err && err.message ? err.message : '请稍后重试'}）`;
      }
    }

    const added = want;
    const hwKey = matchedHwId ? `hw:${matchedHwId}` : key;
    if (!want) {
      this.state.localAddedFavorites = (this.state.localAddedFavorites || []).filter((t) => {
        const tk = `${t.lxSource || t.source || 'hw'}:${t.id}`;
        return tk !== key && tk !== hwKey;
      });
      this.state.cachedFavorites = (this.state.cachedFavorites || []).filter((t) => {
        const tk = `${t.lxSource || t.source || 'hw'}:${t.id}`;
        return tk !== key && tk !== hwKey;
      });
      if (!this.state.localRemovedFavoriteIds.includes(key)) this.state.localRemovedFavoriteIds.unshift(key);
      if (hwKey !== key && !this.state.localRemovedFavoriteIds.includes(hwKey)) this.state.localRemovedFavoriteIds.unshift(hwKey);
    } else {
      this.state.localRemovedFavoriteIds = (this.state.localRemovedFavoriteIds || []).filter((k) => k !== key && k !== hwKey);
      const track = matchedHwId
        ? toMineTrack({ ...song, id: matchedHwId, source: 'hw' }, 'hw')
        : ((song.provider && song.lxSource) ? song : (() => {
            try { return toMineTrack({ ...song, source: src }, src); } catch (_) { return { ...song, id: String(song.id) }; }
          })());
      this.state.localAddedFavorites = [track, ...(this.state.localAddedFavorites || []).filter((t) => {
        const tk = `${t.lxSource || t.source || 'hw'}:${t.id}`;
        return tk !== key && tk !== hwKey;
      })];
    }
    this._persist();
    await this.reconcileLibraryForMergeModes();
    this._emitChange();
    return { added, cloudSynced, cloudNote, count: this.getEffectiveFavoriteTracks().length, status: this.getStatus() };
  }

  async createOwnedPlaylist(name, songs = []) {
    await this.refreshSessionIfNeeded(false);
    const cleanName = String(name || '').trim().slice(0, 40);
    if (!cleanName) throw new Error('歌单名称不能为空');
    const songCodes = [];
    for (const s of Array.isArray(songs) ? songs.slice(0, 100) : []) {
      const code = typeof s === 'string' ? s.trim() : await this.resolveHuaweiSongCode(s);
      if (code && !songCodes.includes(code)) songCodes.push(code);
    }
    const now = new Date();
    const pad = (n) => String(n).padStart(2, '0');
    const createTime = `${now.getUTCFullYear()}${pad(now.getUTCMonth() + 1)}${pad(now.getUTCDate())}${pad(now.getUTCHours())}${pad(now.getUTCMinutes())}${pad(now.getUTCSeconds())}`;
    const doc = await this.call('playlist-create', {
      body: { playListName: cleanName, songCodes, shareFlag: '0', createTime },
    });
    const playListID = String(doc.playListID || doc.playlistId || '').trim();
    if (!playListID) throw new Error('华为音乐未返回新建歌单编号');
    const portableId = `huawei-owned-${playListID}`;
    const tracks = (Array.isArray(songs) ? songs : []).filter((s) => s && typeof s === 'object').map((s) => toMineTrack(s, s.lxSource || s.source || 'hw'));
    if (this.library && typeof this.library.upsertSyncedLists === 'function') {
      await this.library.upsertSyncedLists([{ portableId, name: cleanName, customCover: '', tracks }]);
    }
    this.state.cachedPlaylists = [{ id: playListID, hwKind: 'owned-playlist', name: cleanName, cover: '', count: tracks.length, source: 'hw' }, ...(this.state.cachedPlaylists || []).filter((p) => p.id !== playListID)];
    this._persist();
    this._emitChange();
    return { ok: true, id: playListID, portableId, name: cleanName, status: this.getStatus() };
  }

  async deleteOwnedPlaylist(playListID) {
    await this.refreshSessionIfNeeded(false);
    const pid = String(playListID || '').trim();
    if (!pid) throw new Error('缺少华为自建歌单编号');
    await this.call('playlist-delete', { body: { playListID: pid } });
    this.state.cachedPlaylists = (this.state.cachedPlaylists || []).filter((p) => p.id !== pid);
    if (this.library && typeof this.library.deleteByPortableId === 'function') {
      await this.library.deleteByPortableId(`huawei-owned-${pid}`).catch(() => {});
    }
    this._persist();
    this._emitChange();
    return { ok: true, id: pid, status: this.getStatus() };
  }

  async changeOwnedPlaylistSong(playListID, song, add = true) {
    await this.refreshSessionIfNeeded(false);
    const pid = String(playListID || '').trim();
    if (!pid) throw new Error('缺少华为自建歌单编号');
    const code = typeof song === 'string' ? song.trim() : await this.resolveHuaweiSongCode(song);
    if (!code) return { ok: false, cloudSynced: false, note: '华为曲库未匹配到同曲目，已仅保存本地' };
    await this.call(add ? 'playlist-song-create' : 'playlist-song-delete', {
      body: { playListID: pid, songCodes: [code] },
    });
    return { ok: true, cloudSynced: true, songCode: code };
  }

  isVipEntitled() {
    if (!this.state.session || !this.state.session.token) return false;
    const m = this.state.membership;
    if (!m || !m.isVip) return false;
    if (m.expireMs > 0 && m.expireMs <= Date.now()) return false;
    return true;
  }

  async resolvePlaybackUrl(song, quality = '128k', opts = {}) {
    if (!this.state.session || !this.state.session.token) return null;
    const excludeUrlSet = new Set(Array.isArray(opts.excludeUrls) ? opts.excludeUrls.filter(Boolean) : []);
    const rawSrc = String(song && (song.lxSource || song.source || song.provider) || '').trim().toLowerCase();
    const src = (rawSrc === 'hw' || rawSrc === 'huawei') ? 'hw' : rawSrc;
    const songCode = src === 'hw' && song.id ? String(song.id).trim() : (opts.allowCrossPlatform ? await this.resolveHuaweiSongCode(song) : '');
    if (!songCode) return null;

    const qRaw = String(quality || '').trim().toLowerCase();
    const normQuality = qRaw === 'spatial' ? 'spatial' : qualityOf(quality);
    const cacheKey = `hw:${songCode}:${normQuality}:${this.state.session.snsUserID || ''}`;
    if (!opts.forceResolve && excludeUrlSet.size === 0) {
      const cached = this.urlCache.get(cacheKey);
      if (cached && Date.now() < cached.expiresAt) return cached.hit;
    }

    try {
      await this.refreshSessionIfNeeded(false);
    } catch (_) {}

    const isVip = this.isVipEntitled();
    const tierOrder = normQuality === 'spatial'
      ? (isVip ? ['6', '5', '3', '2', '1'] : ['1'])
      : normQuality === 'flac24bit'
        ? (isVip ? ['5', '3', '2', '1'] : ['1'])
        : normQuality === 'flac'
          ? (isVip ? ['3', '2', '1'] : ['1'])
          : normQuality === '320k'
            ? (isVip ? ['2', '1'] : ['1'])
            : ['1'];
    const qualityMap = { '1': '128k', '2': '320k', '3': 'flac', '4': 'spatial', '5': 'flac24bit', '6': 'spatial' };

    const collectUrls = (doc) => {
      if (!doc || typeof doc !== 'object') return [];
      const raw = [
        doc.fileURL,
        doc.fileUrl,
        ...(Array.isArray(doc.bakFileURls) ? doc.bakFileURls : []),
        ...(Array.isArray(doc.bakFileUrls) ? doc.bakFileUrls : []),
        doc.playURL,
        doc.playUrl,
        doc.url,
      ];
      const out = [];
      for (const item of raw) {
        let u = String(item || '').trim();
        if (u.startsWith('//')) u = 'https:' + u;
        if (/^https?:\/\//i.test(u) && !out.includes(u)) out.push(u);
      }
      return out;
    };

    const extractHost = (u) => {
      const m = /^https?:\/\/([^/?#]+)/i.exec(String(u || '').trim());
      return m ? m[1].toLowerCase() : '';
    };

    const probeHuaweiUrl = async (targetUrl) => {
      if (this._customFetch && !this._enableProbeInMock) return true;
      const host = extractHost(targetUrl);
      if (host) {
        const blockedUntil = this.blockedCdnHosts.get(host) || 0;
        if (blockedUntil > Date.now()) return false;
      }
      try {
        const res = await this.fetchImpl(targetUrl, {
          method: 'GET',
          headers: { Range: 'bytes=0-1' },
          redirect: 'follow',
          signal: AbortSignal.timeout(2500),
        });
        const st = Number(res && res.status) || 0;
        const ct = String(res && res.headers && typeof res.headers.get === 'function' ? (res.headers.get('content-type') || '') : '').toLowerCase();
        try { await res?.body?.cancel?.(); } catch (_) {}
        const badType = Boolean(ct && (ct.includes('application/json') || ct.includes('text/html') || ct.includes('application/xml')));
        if (st >= 400 || badType) {
          if (host && (st === 403 || badType)) {
            this.blockedCdnHosts.set(host, Date.now() + 5 * 60_000);
          }
          return false;
        }
        return true;
      } catch (_) {
        return true;
      }
    };

    for (let attempt = 0; attempt < 2; attempt += 1) {
      let sawVipOrPreview = false;
      let noCopyright = false;
      for (const qCode of tierOrder) {
        // 华为 CDN 会在 dbankcdn.cn 与 tingmall.com 间调度，若命中 404 Geo-Block，缓存受限主机并快速重拉切换可用节点。
        for (let cdnTry = 0; cdnTry < 5; cdnTry += 1) {
          try {
            const doc = await this.call('play-song', {
              body: { contentCode: songCode, contentType: '1', qualityType: qCode },
            });
            const urls = collectUrls(doc).filter((u) => !excludeUrlSet.has(u));
            if (!urls.length) break;
            if (isHuaweiPreviewPlayback(doc, urls[0])) {
              sawVipOrPreview = true;
              if (attempt === 0 && isVip) {
                cdnTry = 99;
                break;
              }
              break;
            }
            let reachableUrl = '';
            for (const cand of urls) {
              if (await probeHuaweiUrl(cand)) {
                reachableUrl = cand;
                break;
              }
            }
            if (!reachableUrl) {
              // 当前节点返回 404/非音频（如 tingmall Geo Block），重试同档位以获取 dbankcdn.cn 节点
              continue;
            }
            const reported = String(doc.playQuality || doc.qualityType || qCode);
            const hit = {
              url: reachableUrl,
              provider: song.provider || 'huawei',
              source: 'hw',
              level: qualityMap[reported] || normQuality || '128k',
              lxSource: false,
              origin: 'account',
              accountVip: isVip,
              sourceId: 'account:hw',
              sourceName: isVip ? '华为音乐会员账号' : '华为音乐账号',
              switched: src !== 'hw',
              ...(src !== 'hw' ? { switchedPlatform: 'hw' } : {}),
            };
            this.urlCache.set(cacheKey, { hit, expiresAt: Date.now() + 90_000 });
            if (this.urlCache.size > 100) {
              const first = this.urlCache.keys().next().value;
              if (first) this.urlCache.delete(first);
            }
            return hit;
          } catch (err) {
            const code = String(err && err.resultCode || '');
            const msg = String((err && (err.detail || err.message)) || '');
            if (code === '142400' || code === '142409' || code === '142411' || /only\s+.*vip|membership|会员|付费/i.test(msg)) {
              sawVipOrPreview = true;
              if (attempt === 0 && isVip && qCode !== '5' && qCode !== '6') {
                cdnTry = 99;
              }
              break;
            }
            if (code === '200001' || code === '200002' || /无版权|no copyright|copyright expired|copyright issue|content not exist|已下架|content is offline|\boffline\b|登录态已失效|请先登录|尚未登录/i.test(msg)) {
              noCopyright = true;
              sawVipOrPreview = false;
              break;
            }
            break;
          }
        }
        if (noCopyright) break;
        if (attempt === 0 && isVip && sawVipOrPreview && qCode !== '5' && qCode !== '6') break;
      }
      if (attempt === 0 && isVip && sawVipOrPreview) {
        try {
          await this.refreshSessionIfNeeded(true);
          this.urlCache.delete(cacheKey);
          continue;
        } catch (_) {
          break;
        }
      }
      break;
    }
    return null;
  }

  getStatus() {
    const cfg = this.state.config;
    const loggedIn = Boolean(this.state.session && this.state.session.token);
    const favCount = this.getEffectiveFavoriteTracks().length;
    const recentCount = (this.state.cachedRecent || []).length;
    return {
      configured: Boolean(cfg.clientId),
      digestConfigured: Boolean(cfg.digestUsername),
      loggedIn,
      authPending: Boolean(this.pendingAuth),
      syncing: Boolean(this.syncPromise),
      config: publicHuaweiConfig(cfg),
      account: loggedIn
        ? {
            snsUserID: this.state.session.snsUserID || '',
            displayName: this.state.account.displayName || '',
            avatarUrl: this.state.account.avatarUrl || '',
            sub: this.state.account.sub || '',
            tokenExpiresAt: this.state.oauth.expiresAt || 0,
            sessionUpdatedAt: this.state.session.updatedAt || 0,
            hasRefreshToken: Boolean(this.state.oauth.refreshToken),
          }
        : null,
      savedCredential: this.getVaultSummary(),
      keepAliveActive: Boolean(this.keepAliveTimer),
      membership: loggedIn ? this.state.membership : null,
      syncStats: this.state.syncStats,
      cachedCounts: { favorites: favCount, recent: recentCount, playlists: (this.state.cachedPlaylists || []).length },
      lastError: this.state.lastError || '',
    };
  }

  async saveConfig(patch = {}) {
    const src = patch && typeof patch === 'object' ? patch : {};
    const prevMergeFav = this.state.config.mergeFavorites;
    const prevMergeRecent = this.state.config.mergeRecent;
    const nextRaw = { ...this.state.config };
    for (const key of [
      'clientId', 'redirectUri', 'scopes', 'oauthAuthorizeUrl', 'oauthTokenUrl',
      'apiHost', 'digestUsername', 'digestMode', 'syncFavorites', 'syncPlaylists',
      'syncRecent', 'autoSyncOnLogin', 'mergeFavorites', 'mergeRecent',
    ]) {
      if (Object.prototype.hasOwnProperty.call(src, key)) nextRaw[key] = src[key];
    }
    // 密钥字段：未传时保持不变；显式传 clear* 为 true 时清空；传入非空字符串时更新。
    if (src.clearClientSecret === true) nextRaw.clientSecret = '';
    else if (typeof src.clientSecret === 'string' && src.clientSecret.trim()) nextRaw.clientSecret = src.clientSecret.trim();

    if (src.clearDigestSecret === true) nextRaw.digestSecret = '';
    else if (typeof src.digestSecret === 'string' && src.digestSecret.trim()) nextRaw.digestSecret = src.digestSecret.trim();

    if (src.customHeaders && typeof src.customHeaders === 'object') {
      nextRaw.customHeaders = src.customHeaders;
    }
    this.state.config = normalizeHuaweiConfig(nextRaw, DEFAULT_DESKTOP_REDIRECT_URI);
    this.state.lastError = '';
    this._persist();
    if (prevMergeFav !== this.state.config.mergeFavorites || prevMergeRecent !== this.state.config.mergeRecent) {
      await this.reconcileLibraryForMergeModes();
    }
    this._emitChange();
    return this.getStatus();
  }

  importCredentialsJson(rawText) {
    let parsed;
    try {
      parsed = JSON.parse(String(rawText || ''));
    } catch (_) {
      throw new Error('凭据文件不是有效的 JSON 格式');
    }
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
      throw new Error('凭据文件顶层必须为 JSON 对象');
    }
    const target = parsed.huawei && typeof parsed.huawei === 'object' ? parsed.huawei : parsed;
    const normalized = normalizeHuaweiConfig({ ...this.state.config, ...target }, DEFAULT_DESKTOP_REDIRECT_URI);
    this.state.config = normalized;
    this.state.lastError = '';
    this._persist();
    this._emitChange();
    return this.getStatus();
  }

  cancelBrowserLogin() {
    if (this.activeLoginWindow && !this.activeLoginWindow.isDestroyed()) {
      try { this.activeLoginWindow.close(); } catch (_) {}
      this.activeLoginWindow = null;
    }
    if (this.silentLoginWindow && !this.silentLoginWindow.isDestroyed()) {
      try { this.silentLoginWindow.close(); } catch (_) {}
      this.silentLoginWindow = null;
    }
    if (!this.pendingAuth) return this.getStatus();
    const pending = this.pendingAuth;
    this.pendingAuth = null;
    if (pending.timer) clearTimeout(pending.timer);
    if (pending.server) {
      try { pending.server.close(); } catch (_) {}
    }
    this._emitChange();
    return this.getStatus();
  }

  async startWebLogin(ownerWindow, opts = {}) {
    const cfg = this.state.config;
    if (!cfg.clientId) throw new Error('华为账号登录配置暂不可用，请重启应用后重试');
    const { BrowserWindow, session } = require('electron');
    const silent = opts && opts.silent === true;
    const credentials = opts && opts.credentials && opts.credentials.account && opts.credentials.password
      ? opts.credentials
      : null;
    if (!silent) this.cancelBrowserLogin();

    const pkce = generatePkcePair();
    const state = generateOAuthState();
    const effectiveRedirect = cfg.redirectUri || DEFAULT_DESKTOP_REDIRECT_URI;
    const authUrl = buildAuthorizationUrl({ ...cfg, redirectUri: effectiveRedirect }, {
      state,
      codeChallenge: pkce.challenge,
    });
    const partition = 'persist:lxmine-hw-login';
    const webSession = session.fromPartition(partition);
    if (opts && opts.freshSession === true) {
      await webSession.clearStorageData({ storages: ['cookies', 'localstorage', 'indexdb', 'cachestorage'] }).catch(() => {});
    }

    if (!silent) {
      this.pendingAuth = {
        state,
        codeVerifier: pkce.verifier,
        redirectUri: effectiveRedirect,
        server: null,
        timer: null,
        startedAt: Date.now(),
      };
      this.state.lastError = '';
      this._emitChange();
    }

    const callbackPrefix = effectiveRedirect.toLowerCase();
    const captured = await new Promise((resolve) => {
      let settled = false;
      let autofillTimer = null;
      let revealTimer = null;
      let timeoutTimer = null;
      let autofillTicks = 0;

      const win = new BrowserWindow({
        width: 900,
        height: 740,
        minWidth: 680,
        minHeight: 540,
        parent: (!silent && ownerWindow && !ownerWindow.isDestroyed()) ? ownerWindow : undefined,
        modal: false,
        show: false,
        autoHideMenuBar: true,
        title: credentials ? '华为账号登录 · 自动填充中' : '华为账号登录 · 华为音乐',
        backgroundColor: '#121316',
        webPreferences: {
          partition,
          contextIsolation: true,
          nodeIntegration: false,
          sandbox: true,
        },
      });
      if (silent) this.silentLoginWindow = win;
      else this.activeLoginWindow = win;

      const clearTimers = () => {
        if (autofillTimer) { clearInterval(autofillTimer); autofillTimer = null; }
        if (revealTimer) { clearTimeout(revealTimer); revealTimer = null; }
        if (timeoutTimer) { clearTimeout(timeoutTimer); timeoutTimer = null; }
      };

      const revealForUser = (title) => {
        if (silent || settled || !win || win.isDestroyed()) return;
        if (title) { try { win.setTitle(title); } catch (_) {} }
        if (!win.isVisible()) {
          try { win.show(); win.focus(); } catch (_) {}
        }
      };

      const finish = (res) => {
        if (settled) return;
        settled = true;
        clearTimers();
        try { webSession.webRequest.onBeforeRequest(null); } catch (_) {}
        if (this.activeLoginWindow === win) this.activeLoginWindow = null;
        if (this.silentLoginWindow === win) this.silentLoginWindow = null;
        if (win && !win.isDestroyed()) {
          try { win.close(); } catch (_) {}
        }
        resolve(res);
      };

      const maybeHandleUrl = (rawUrl) => {
        const u = String(rawUrl || '');
        if (!u) return false;
        const lower = u.toLowerCase();
        if (lower.startsWith(callbackPrefix) || lower.startsWith('hms://redirect_url') || (u.includes('code=') && u.includes('state='))) {
          finish({ ok: true, callbackUrl: u });
          return true;
        }
        return false;
      };

      const runAutofillProbe = () => {
        if (settled || !win || win.isDestroyed()) return;
        const currentUrl = String(win.webContents.getURL() || '');
        if (!/^https:\/\/[^/]*(huawei|hicloud)\.(com|cn)\//i.test(currentUrl)) return;
        if (!credentials) return;
        autofillTicks += 1;
        win.webContents.executeJavaScript(buildHuaweiAutofillScript(credentials.account, credentials.password), true)
          .then((res) => {
            if (settled || !res || typeof res !== 'object') return;
            if (res.status === 'challenge') {
              if (silent) {
                finish({
                  ok: false,
                  needsVerification: true,
                  message: '华为账号需要安全验证，请点击「密码登录器登录」或「官方网页登录」完成验证',
                });
              } else {
                revealForUser('华为账号安全验证 · 请完成验证后自动登录');
              }
            } else if (res.status === 'invalid-credentials') {
              if (silent) {
                finish({
                  ok: false,
                  invalidCredentials: true,
                  message: res.message || '华为账号或密码已失效，请在密码登录器中重新更新',
                });
              } else {
                revealForUser('华为账号登录 · 请核对账号与密码');
              }
            } else if (res.status === 'filled-no-submit' && !silent) {
              revealForUser('华为账号登录 · 请点击登录完成授权');
            }
          })
          .catch(() => {});
        if (autofillTicks >= 16 && autofillTimer) {
          clearInterval(autofillTimer);
          autofillTimer = null;
        }
      };

      try {
        webSession.webRequest.onBeforeRequest((details, callback) => {
          if (details && details.url && maybeHandleUrl(details.url)) {
            callback({ cancel: true });
            return;
          }
          callback({ cancel: false });
        });
      } catch (_) {}

      win.webContents.on('will-redirect', (event, navUrl) => {
        if (maybeHandleUrl(navUrl)) event.preventDefault();
      });
      win.webContents.on('will-navigate', (event, navUrl) => {
        if (maybeHandleUrl(navUrl)) event.preventDefault();
      });
      win.webContents.on('did-fail-load', (_event, _code, _desc, validatedUrl) => {
        maybeHandleUrl(validatedUrl);
      });
      win.webContents.on('did-finish-load', () => {
        if (credentials) {
          runAutofillProbe();
          if (!autofillTimer) {
            autofillTimer = setInterval(runAutofillProbe, 650);
          }
        }
      });
      win.webContents.setWindowOpenHandler(({ url }) => {
        if (maybeHandleUrl(url)) return { action: 'deny' };
        if (/^https?:\/\//i.test(url)) win.loadURL(url).catch(() => {});
        return { action: 'deny' };
      });
      win.on('ready-to-show', () => {
        if (settled || win.isDestroyed() || silent) return;
        if (!credentials) {
          win.show();
        } else {
          // 密码登录器先尝试静默 SSO / 自动填充，若 4.5 秒内未自动完成则展示官方窗口交由用户处理安全验证。
          if (!revealTimer) {
            revealTimer = setTimeout(() => {
              revealForUser('华为账号登录 · 如需安全验证请直接操作');
            }, 4500);
          }
        }
      });
      win.on('closed', () => {
        if (!settled) finish({ ok: false, cancelled: true, message: '华为登录窗口已关闭' });
      });

      if (silent) {
        timeoutTimer = setTimeout(() => {
          finish({
            ok: false,
            needsVerification: true,
            message: '后台无感续登超时（可能需要安全验证），请手动点击续登',
          });
        }, SILENT_RELOGIN_TIMEOUT_MS);
      }

      win.loadURL(authUrl).catch((err) => finish({ ok: false, error: err && err.message || '无法打开华为登录页' }));
    });

    if (!captured || !captured.ok || !captured.callbackUrl) {
      if (!silent) this.cancelBrowserLogin();
      if (captured && (captured.needsVerification || captured.invalidCredentials) && captured.message) {
        this.state.lastError = captured.message;
        this._persist();
        this._emitChange();
      }
      return {
        ok: false,
        cancelled: Boolean(captured && captured.cancelled),
        needsVerification: Boolean(captured && captured.needsVerification),
        invalidCredentials: Boolean(captured && captured.invalidCredentials),
        message: (captured && (captured.message || captured.error)) || '未完成华为账号登录',
        status: this.getStatus(),
      };
    }

    const parsed = parseCallbackInput(captured.callbackUrl);
    if (!silent) this.cancelBrowserLogin();
    if (parsed.kind === 'error') {
      throw new Error(`华为账号授权失败：${parsed.error}${parsed.errorDescription ? `（${parsed.errorDescription}）` : ''}`);
    }
    if (parsed.kind !== 'code' || !parsed.code) {
      throw new Error('未获取到华为授权码，请重试');
    }
    if (parsed.state && parsed.state !== state) {
      throw new Error('授权状态校验不匹配，请重新登录');
    }
    await this._finishAuthorizationCode(parsed.code, pkce.verifier, effectiveRedirect, { skipPostSync: silent });
    return {
      ok: true,
      webLogin: true,
      silent,
      status: this.getStatus(),
    };
  }

  async loginWithPassword({ account = '', password = '', remember = true, autoRelogin = true, silent = false } = {}, ownerWindow) {
    const saved = this._readSavedCredential();
    const useAccount = String(account || (saved && saved.account) || '').trim();
    const usePassword = String(password || (saved && saved.password) || '');
    if (!useAccount || !usePassword) {
      throw new Error('请输入华为账号和密码');
    }
    if (remember && account && password) {
      this.savePasswordCredential({ account: useAccount, password: usePassword, autoRelogin });
    } else if (saved && typeof autoRelogin === 'boolean' && saved.autoRelogin !== autoRelogin && !account && !password) {
      this.savePasswordCredential({ account: saved.account, password: saved.password, autoRelogin });
    }
    this.state.manuallyLoggedOut = false;
    return this.startWebLogin(ownerWindow, {
      credentials: { account: useAccount, password: usePassword },
      silent: Boolean(silent),
    });
  }

  async reloginNow(ownerWindow) {
    const saved = this._readSavedCredential();
    this.state.manuallyLoggedOut = false;
    if (saved) {
      return this.loginWithPassword({
        account: saved.account,
        password: saved.password,
        remember: false,
        autoRelogin: saved.autoRelogin,
        silent: false,
      }, ownerWindow);
    }
    return this.startWebLogin(ownerWindow, { silent: false });
  }

  async trySilentRelogin(reason = 'auto') {
    if (this.state.manuallyLoggedOut) return { ok: false, skipped: true };
    if (this.silentReloginPromise) return this.silentReloginPromise;
    const now = Date.now();
    const cooldownMs = this.lastSilentReloginNeedsVerify ? SILENT_RELOGIN_VERIFY_COOLDOWN_MS : SILENT_RELOGIN_COOLDOWN_MS;
    if (reason !== 'manual' && now - this.lastSilentReloginAt < cooldownMs) {
      return { ok: false, cooldown: true };
    }
    this.lastSilentReloginAt = now;
    this.silentReloginPromise = (async () => {
      try {
        if (this.silentReloginImpl) {
          const ok = await this.silentReloginImpl({ reason, saved: this._readSavedCredential() });
          this.lastSilentReloginNeedsVerify = false;
          return { ok: Boolean(ok), status: this.getStatus() };
        }
        const saved = this._readSavedCredential();
        let res;
        if (saved && saved.autoRelogin) {
          res = await this.loginWithPassword({
            account: saved.account,
            password: saved.password,
            remember: false,
            autoRelogin: true,
            silent: true,
          }, null);
        } else {
          // 无已保存密码时，也可先尝试利用持久 Huawei SSO Cookie 静默续登（不会弹窗打扰）
          try {
            const electron = require('electron');
            if (electron && electron.BrowserWindow) {
              res = await this.startWebLogin(null, { silent: true });
            }
          } catch (_) {}
        }
        this.lastSilentReloginNeedsVerify = Boolean(res && (res.needsVerification || res.invalidCredentials));
        return res || { ok: false };
      } catch (err) {
        this.lastSilentReloginNeedsVerify = false;
        return { ok: false, message: err && err.message ? err.message : '静默续登失败' };
      }
    })();
    try {
      return await this.silentReloginPromise;
    } finally {
      this.silentReloginPromise = null;
    }
  }

  async startBrowserLogin(ownerWindow) {
    const cfg = this.state.config;
    if (!cfg.clientId) {
      throw new Error('华为账号登录配置暂不可用，请重启应用后重试');
    }
    const initialRedirect = cfg.redirectUri || DEFAULT_DESKTOP_REDIRECT_URI;
    if (initialRedirect.toLowerCase().startsWith('hms://') && ownerWindow !== false) {
      try {
        const electron = require('electron');
        if (electron && electron.BrowserWindow) {
          return await this.startWebLogin(ownerWindow);
        }
      } catch (_) {}
    }
    this.cancelBrowserLogin();

    const pkce = generatePkcePair();
    const state = generateOAuthState();
    let effectiveRedirect = cfg.redirectUri || DEFAULT_DESKTOP_REDIRECT_URI;
    let server = null;
    let listeningLoopback = false;

    try {
      const parsedRedirect = new URL(effectiveRedirect);
      const isLoopback = parsedRedirect.protocol === 'http:' &&
        (parsedRedirect.hostname === '127.0.0.1' || parsedRedirect.hostname === 'localhost');
      if (isLoopback) {
        const expectedPath = (parsedRedirect.pathname || '/callback').replace(/\/+$/, '') || '/';
        const port = Number(parsedRedirect.port || 43881);
        server = http.createServer((req, res) => {
          this._handleLoopbackCallback(req, res, expectedPath, state).catch(() => {});
        });
        await new Promise((resolve, reject) => {
          server.once('error', reject);
          server.listen(port, '127.0.0.1', () => {
            server.removeListener('error', reject);
            resolve();
          });
        });
        const addr = server.address();
        if (addr && typeof addr === 'object' && addr.port) {
          parsedRedirect.port = String(addr.port);
          effectiveRedirect = parsedRedirect.toString();
        }
        listeningLoopback = true;
      }
    } catch (error) {
      if (server) {
        try { server.close(); } catch (_) {}
        server = null;
      }
      throw new Error(`无法启动本地授权回调监听（${error && error.message ? error.message : '端口占用'}），请检查回调地址端口`);
    }

    const authUrl = buildAuthorizationUrl({ ...cfg, redirectUri: effectiveRedirect }, {
      state,
      codeChallenge: pkce.challenge,
    });
    const timer = setTimeout(() => {
      if (this.pendingAuth && this.pendingAuth.state === state) {
        this.state.lastError = '浏览器授权已超时，请重新发起登录';
        this.cancelBrowserLogin();
      }
    }, AUTH_TIMEOUT_MS);

    this.pendingAuth = {
      state,
      codeVerifier: pkce.verifier,
      redirectUri: effectiveRedirect,
      server,
      timer,
      startedAt: Date.now(),
    };
    this.state.lastError = '';
    this._emitChange();

    if (this.shell && typeof this.shell.openExternal === 'function') {
      try {
        await this.shell.openExternal(authUrl);
      } catch (error) {
        this.cancelBrowserLogin();
        throw new Error(`无法打开系统浏览器：${error && error.message ? error.message : '请检查默认浏览器设置'}`);
      }
    }
    return {
      ok: true,
      authUrl,
      redirectUri: effectiveRedirect,
      listeningLoopback,
      status: this.getStatus(),
    };
  }

  async _handleLoopbackCallback(req, res, expectedPath, expectedState) {
    try {
      const reqUrl = new URL(req.url || '/', 'http://127.0.0.1');
      const pathname = (reqUrl.pathname || '/').replace(/\/+$/, '') || '/';
      if (pathname !== expectedPath) {
        res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
        res.end('Not Found');
        return;
      }
      const errParam = reqUrl.searchParams.get('error');
      const errDesc = reqUrl.searchParams.get('error_description') || '';
      const code = reqUrl.searchParams.get('code') || '';
      const gotState = reqUrl.searchParams.get('state') || '';
      if (errParam) {
        this.state.lastError = `华为账号授权已取消或失败（${errParam}${errDesc ? `：${errDesc}` : ''}）`;
        this.cancelBrowserLogin();
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
        res.end(renderAuthResultHtml(false, this.state.lastError));
        return;
      }
      if (!code || gotState !== expectedState) {
        const msg = !code ? '回调缺少授权码 code' : '授权状态校验失败（state 不匹配），请重新登录';
        this.state.lastError = msg;
        this.cancelBrowserLogin();
        res.writeHead(400, { 'Content-Type': 'text/html; charset=utf-8' });
        res.end(renderAuthResultHtml(false, msg));
        return;
      }
      const pending = this.pendingAuth;
      this.cancelBrowserLogin();
      try {
        await this._finishAuthorizationCode(code, pending ? pending.codeVerifier : '', pending ? pending.redirectUri : this.state.config.redirectUri);
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
        res.end(renderAuthResultHtml(true, '已完成华为账号登录并建立音乐会话，可以关闭此页面返回 LxMine。'));
      } catch (error) {
        this.state.lastError = error && error.message ? error.message : '换取华为音乐会话失败';
        this._persist();
        this._emitChange();
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
        res.end(renderAuthResultHtml(false, this.state.lastError));
      }
    } catch (_) {
      try {
        res.writeHead(500, { 'Content-Type': 'text/plain; charset=utf-8' });
        res.end('Internal Error');
      } catch (_) {}
    }
  }

  async completeManualLogin(rawInput) {
    const parsed = parseCallbackInput(rawInput);
    if (parsed.kind === 'empty') {
      throw new Error('请输入浏览器授权回调链接或 HMS OAuth Access Token');
    }
    if (parsed.kind === 'error') {
      throw new Error(`华为账号授权失败：${parsed.error}${parsed.errorDescription ? `（${parsed.errorDescription}）` : ''}`);
    }
    if (parsed.kind === 'code') {
      const pending = this.pendingAuth;
      if (pending && parsed.state && parsed.state !== pending.state) {
        throw new Error('授权状态 state 校验不匹配，请使用本次登录打开的浏览器回调链接');
      }
      const verifier = pending ? pending.codeVerifier : '';
      const redirectUri = pending ? pending.redirectUri : this.state.config.redirectUri;
      this.cancelBrowserLogin();
      await this._finishAuthorizationCode(parsed.code, verifier, redirectUri);
      return this.getStatus();
    }
    // 直接传入合法获取的 HMS OAuth Access Token
    this.cancelBrowserLogin();
    const expiresAt = parsed.expiresIn > 0 ? Date.now() + parsed.expiresIn * 1000 : Date.now() + 3600 * 1000;
    this.state.oauth = {
      accessToken: parsed.accessToken,
      refreshToken: parsed.refreshToken || '',
      expiresAt,
      idToken: parsed.idToken || '',
      scope: this.state.config.scopes,
    };
    const profile = decodeIdTokenProfile(parsed.idToken || '');
    if (profile.displayName || profile.avatarUrl || profile.sub) {
      this.state.account = { ...this.state.account, ...profile };
    }
    await this._exchangeMusicSession(parsed.accessToken);
    await this._postLoginRefresh();
    return this.getStatus();
  }

  async _finishAuthorizationCode(code, codeVerifier, redirectUri, { skipPostSync = false } = {}) {
    const cfg = this.state.config;
    if (!cfg.clientId) throw new Error('缺少华为开发者 Client ID，无法换取令牌');
    const form = new URLSearchParams();
    form.set('grant_type', 'authorization_code');
    form.set('code', String(code));
    form.set('client_id', cfg.clientId);
    form.set('redirect_uri', redirectUri || cfg.redirectUri);
    if (cfg.clientSecret) form.set('client_secret', cfg.clientSecret);
    if (codeVerifier) form.set('code_verifier', codeVerifier);

    const res = await this.fetchImpl(cfg.oauthTokenUrl, {
      method: 'POST',
      redirect: 'manual',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded',
        Accept: 'application/json',
      },
      body: form.toString(),
      signal: AbortSignal.timeout(15000),
    });
    const text = await res.text();
    let json = {};
    try { json = JSON.parse(text || '{}'); } catch (_) {}
    if (!res.ok || !json.access_token) {
      const errCode = json.error || json.sub_error || `HTTP ${res.status}`;
      const errDesc = json.error_description || '';
      throw new Error(`换取华为账号访问令牌失败（${errCode}${errDesc ? `：${errDesc}` : ''}）`);
    }
    const expiresIn = Math.max(60, Number(json.expires_in || 3600) || 3600);
    this.state.manuallyLoggedOut = false;
    this.state.oauth = {
      accessToken: String(json.access_token),
      refreshToken: String(json.refresh_token || this.state.oauth.refreshToken || ''),
      expiresAt: Date.now() + expiresIn * 1000,
      idToken: String(json.id_token || ''),
      scope: String(json.scope || cfg.scopes),
    };
    const profile = decodeIdTokenProfile(this.state.oauth.idToken);
    if (profile.displayName || profile.avatarUrl || profile.sub) {
      this.state.account = { ...this.state.account, ...profile };
    }
    await this._exchangeMusicSession(this.state.oauth.accessToken);
    if (!skipPostSync) {
      await this._postLoginRefresh();
    } else {
      this.state.lastError = '';
      this._persist();
      this._emitChange();
    }
  }

  async _postLoginRefresh() {
    this.state.lastError = '';
    this._persist();
    this._emitChange();
    try {
      await this.refreshMembership();
    } catch (error) {
      this.state.lastError = error && error.message ? error.message : '获取会员信息失败';
      this._persist();
      this._emitChange();
    }
    if (this.state.config.autoSyncOnLogin) {
      try {
        await this.syncLibrary();
      } catch (error) {
        this.state.lastError = error && error.message ? error.message : '自动同步歌单失败';
        this._persist();
        this._emitChange();
      }
    }
  }

  async _exchangeMusicSession(accessToken) {
    if (!accessToken) throw new Error('缺少华为账号 Access Token');
    let doc;
    try {
      doc = await this.call('music-session', {
        body: { accessToken: String(accessToken) },
        allowAnonymous: true,
        retryOnSessionExpire: false,
      });
    } catch (error) {
      if (!this.state.config.digestUsername) {
        throw new Error('已完成华为账号授权，但当前个人开发者应用未开放华为音乐云端歌单接口（仅限企业合作应用）；播放将自动使用已登录的其他平台会员或已导入音源并发竞速');
      }
      throw error;
    }
    const token = String(doc.token || (doc.userInfo && doc.userInfo.token) || '').trim();
    const snsUserID = String(doc.snsUserID || doc.snsUserId || (doc.userInfo && (doc.userInfo.snsUserID || doc.userInfo.snsUserId)) || '').trim();
    const nick = String(doc.nickName || doc.nickname || (doc.userInfo && (doc.userInfo.nickName || doc.userInfo.nickname)) || '').trim();
    const headPic = String(doc.headPictureURL || doc.headPicUrl || (doc.userInfo && doc.userInfo.headPictureURL) || '').trim();
    if (!token) {
      throw new Error('华为音乐会话接口未返回有效凭证，请稍后重试');
    }
    this.state.manuallyLoggedOut = false;
    this.state.session = { token, snsUserID, updatedAt: Date.now() };
    if (nick || headPic) {
      this.state.account = {
        ...this.state.account,
        ...(nick ? { displayName: nick } : {}),
        ...(headPic ? { avatarUrl: headPic } : {}),
      };
    }
    this.urlCache.clear();
    this._persist();
    this._syncKeepAliveTimer();
    this._emitChange();
    return this.state.session;
  }

  async refreshSessionIfNeeded(force = false) {
    const now = Date.now();
    const sessionFresh = Boolean(
      this.state.session.token &&
      (!this.state.session.updatedAt || now - this.state.session.updatedAt < SESSION_PROACTIVE_REFRESH_MS)
    );
    const oauthFresh = !this.state.oauth.expiresAt || this.state.oauth.expiresAt > now + OAUTH_REFRESH_LEAD_MS;
    if (!force && sessionFresh && oauthFresh) {
      return this.state.session;
    }
    if (this.refreshPromise) return this.refreshPromise;
    this.refreshPromise = (async () => {
      const cfg = this.state.config;
      const refreshToken = this.state.oauth.refreshToken;
      let lastErr = null;

      // Stage A: 使用 refresh_token 静默换取新的 OAuth access_token 并重建音乐会话
      if (refreshToken && cfg.clientId) {
        try {
          const form = new URLSearchParams();
          form.set('grant_type', 'refresh_token');
          form.set('refresh_token', refreshToken);
          form.set('client_id', cfg.clientId);
          if (cfg.clientSecret) form.set('client_secret', cfg.clientSecret);
          const res = await this.fetchImpl(cfg.oauthTokenUrl, {
            method: 'POST',
            redirect: 'manual',
            headers: { 'Content-Type': 'application/x-www-form-urlencoded', Accept: 'application/json' },
            body: form.toString(),
            signal: AbortSignal.timeout(15000),
          });
          const text = await res.text();
          let json = {};
          try { json = JSON.parse(text || '{}'); } catch (_) {}
          if (res.ok && json.access_token) {
            const expiresIn = Math.max(60, Number(json.expires_in || 3600) || 3600);
            this.state.oauth = {
              accessToken: String(json.access_token),
              refreshToken: String(json.refresh_token || refreshToken),
              expiresAt: Date.now() + expiresIn * 1000,
              idToken: String(json.id_token || this.state.oauth.idToken || ''),
              scope: String(json.scope || this.state.oauth.scope || cfg.scopes),
            };
            return await this._exchangeMusicSession(this.state.oauth.accessToken);
          }
          lastErr = new Error('refresh_token 已失效');
        } catch (err) {
          lastErr = err;
        }
      }

      // Stage B: 直接用现有 access_token 重新调用 loginex 刷新华为音乐短时会话 token
      if (this.state.oauth.accessToken) {
        try {
          return await this._exchangeMusicSession(this.state.oauth.accessToken);
        } catch (err) {
          lastErr = err;
        }
      }

      // Stage C: 静默利用持久 SSO Cookie 或本机加密保存的密码登录器自动续登
      if (!this.state.manuallyLoggedOut && ((this._vaultSummary.saved && this._vaultSummary.autoRelogin) || this.silentReloginImpl || this.state.session.token)) {
        const silentRes = await this.trySilentRelogin('session-expired');
        if (silentRes && silentRes.ok && this.state.session.token) {
          return this.state.session;
        }
      }

      if (!force && this.state.session.token) {
        return this.state.session;
      }
      if (!this.state.session.token) {
        throw lastErr || new Error('尚未登录华为账号');
      }
      throw new Error('华为账号登录态已失效，请重新登录或使用「密码登录器」续登');
    })();
    try {
      return await this.refreshPromise;
    } finally {
      this.refreshPromise = null;
    }
  }

  async call(operation, { query = null, body = null, allowAnonymous = false, retryOnSessionExpire = true } = {}) {
    const endpoint = HUAWEI_MUSIC_ENDPOINTS[operation];
    if (!endpoint) throw new Error(`不支持的华为音乐接口：${operation}`);
    if (endpoint.session && !allowAnonymous && !this.state.session.token) {
      throw new Error('请先登录华为账号后再访问该接口');
    }
    if (body != null && endpoint.method !== 'POST') {
      throw new Error(`华为音乐接口 ${operation} 仅接受查询参数`);
    }

    const cfg = this.state.config;
    const qs = buildQueryString(query);
    const fullPath = qs ? `${endpoint.path}?${qs}` : endpoint.path;
    const url = `${cfg.apiHost}${fullPath}`;
    const serializedBody = body != null ? JSON.stringify(body) : '';
    const sessionToken = endpoint.session ? this.state.session.token : '';
    const authHeader = buildBaselineDigestHeader({
      username: cfg.digestUsername,
      token: sessionToken,
      secret: cfg.digestSecret,
      mode: cfg.digestMode,
      method: endpoint.method,
      path: endpoint.path,
      body: serializedBody,
    });

    const headers = {
      Accept: 'application/json',
      'Content-Type': 'application/json',
      'User-Agent': HUAWEI_MUSIC_USER_AGENT,
      Authorization: authHeader,
      ...(cfg.customHeaders || {}),
    };

    const reqTimeoutMs = (operation === 'play-song' || operation === 'search') ? 5500 : 15000;
    const res = await this.fetchImpl(url, {
      method: endpoint.method,
      redirect: 'manual',
      headers,
      body: endpoint.method === 'POST' ? serializedBody : undefined,
      signal: AbortSignal.timeout(reqTimeoutMs),
    });

    // 严格遵守 client.go 安全边界：禁止跟随重定向，限制最大响应 16 MiB。
    if (res.status >= 300 && res.status < 400) {
      throw new HuaweiApiError(operation, res.status, '', '服务端返回重定向，已拒绝转发凭据');
    }
    const buf = Buffer.from(await res.arrayBuffer());
    if (buf.length > MAX_RESPONSE_BYTES) {
      throw new HuaweiApiError(operation, res.status, '', '响应体积超过 16 MB 上限');
    }
    try {
      return parseHuaweiApiResponse(res.status, buf.toString('utf8'), operation);
    } catch (error) {
      const maybeAuthExpired = error instanceof HuaweiApiError && isHuaweiAuthExpiredError(error.httpStatus, error.resultCode, error.detail);
      if (maybeAuthExpired && endpoint.session && retryOnSessionExpire) {
        await this.refreshSessionIfNeeded(true);
        return this.call(operation, { query, body, allowAnonymous, retryOnSessionExpire: false });
      }
      throw error;
    }
  }

  async refreshMembership() {
    await this.refreshSessionIfNeeded(false);
    const doc = await this.call('subscription', {
      query: { domainTypes: ['1', '6'] },
    });
    const membership = normalizeSubscription(doc);
    this.state.membership = membership;
    this.state.lastError = '';
    this._persist();
    this._emitChange();
    return { membership, status: this.getStatus() };
  }

  async _fetchFavoritesPage(contentTypes, start, limit) {
    try {
      const doc = await this.call('favorites', {
        body: {
          targetSnsUserID: this.state.session.snsUserID || '',
          contentTypes,
          start,
          limit,
        },
      });
      const items = Array.isArray(doc.favoriteInfos)
        ? doc.favoriteInfos
        : (Array.isArray(doc.favoriteV5Infos) ? doc.favoriteV5Infos : []);
      return { items, hasMore: Boolean(doc.hasNextPage) || items.length >= limit };
    } catch (_) {
      const doc = await this.call('favorites-v5', {
        body: { favoriteQueryInfos: [], contentTypes, start, limit },
      });
      const items = Array.isArray(doc.favoriteV5Infos)
        ? doc.favoriteV5Infos
        : (Array.isArray(doc.favoriteInfos) ? doc.favoriteInfos : []);
      return { items, hasMore: Boolean(doc.hasNextPage) || items.length >= limit };
    }
  }

  async _fetchOwnedPlaylistTracks(playListID) {
    const tracks = [];
    const seen = new Set();
    let coverUrl = '';
    let name = '';
    const parseDoc = (doc) => {
      const info = doc && doc.playListInfoEx && typeof doc.playListInfoEx === 'object' ? doc.playListInfoEx : {};
      const meta = info.playListInfo && typeof info.playListInfo === 'object' ? info.playListInfo : {};
      const parsedName = String(info.playListName || info.name || meta.contentName || meta.playListName || '').trim();
      const parsedCover = extractCoverUrl(info) || extractCoverUrl(meta);
      const rawList = Array.isArray(info.playListSongInfoList)
        ? info.playListSongInfoList
        : (Array.isArray(info.songSimpleInfos) ? info.songSimpleInfos : []);
      const totalCount = Number(meta.totalCount ?? info.totalCount ?? 0) || 0;
      const songs = [];
      for (const entry of rawList) {
        const song = normalizeHuaweiSong(entry);
        if (song) songs.push(song);
      }
      return { parsedName, parsedCover, rawList, songs, totalCount };
    };
    for (let page = 0; page < MAX_PLAYLIST_TRACK_PAGES; page++) {
      const start = page * PAGE_LIMIT;
      let parsed = null;
      try {
        const doc4 = await this.call('owned-playlist', {
          body: { playListID: String(playListID), start, limit: PAGE_LIMIT },
        });
        parsed = parseDoc(doc4);
      } catch (_) {}
      // 对齐 2.0.13 service.go：部分账号 v4 结构不同导致未能识别歌曲时，自动回退 v1 明细接口。
      if (!parsed || (parsed.rawList.length > 0 && parsed.songs.length === 0)) {
        const doc1 = await this.call('owned-playlist-v1', {
          query: { playListID: String(playListID), start: String(start), limit: String(PAGE_LIMIT) },
        });
        parsed = parseDoc(doc1);
      }
      if (!name && parsed.parsedName) name = parsed.parsedName;
      if (!coverUrl && parsed.parsedCover) coverUrl = parsed.parsedCover;
      if (!parsed.rawList.length) break;
      let added = 0;
      for (const song of parsed.songs) {
        if (seen.has(song.id)) continue;
        seen.add(song.id);
        tracks.push(song);
        added += 1;
      }
      if (parsed.totalCount > 0 && tracks.length >= parsed.totalCount) break;
      if (parsed.rawList.length < PAGE_LIMIT || added === 0) break;
    }
    return { name, coverUrl, tracks };
  }

  async _fetchSavedPlaylistTracks(musicListID) {
    const tracks = [];
    const seen = new Set();
    let coverUrl = '';
    let name = '';
    for (let page = 0; page < MAX_PLAYLIST_TRACK_PAGES; page++) {
      const start = page * PAGE_LIMIT;
      const doc = await this.call('saved-playlist', {
        query: { musicListID: String(musicListID), start: String(start), limit: String(PAGE_LIMIT) },
      });
      const info = doc && doc.miniMusicListInfoEx && typeof doc.miniMusicListInfoEx === 'object' ? doc.miniMusicListInfoEx : {};
      if (!name) name = String(info.musicListName || info.name || '').trim();
      if (!coverUrl) coverUrl = extractCoverUrl(info);
      const rawList = Array.isArray(info.miniSongSimpleInfos)
        ? info.miniSongSimpleInfos
        : (Array.isArray(info.songSimpleInfos) ? info.songSimpleInfos : []);
      if (!rawList.length) break;
      let added = 0;
      for (const entry of rawList) {
        const song = normalizeHuaweiSong(entry);
        if (!song || seen.has(song.id)) continue;
        seen.add(song.id);
        tracks.push(song);
        added += 1;
      }
      if (rawList.length < PAGE_LIMIT || added === 0) break;
    }
    return { name, coverUrl, tracks };
  }

  async syncLibrary(options = {}) {
    if (this.syncPromise) return this.syncPromise;
    this.syncPromise = this._doSyncLibrary(options);
    this._emitChange();
    try {
      return await this.syncPromise;
    } finally {
      this.syncPromise = null;
      this._emitChange();
    }
  }

  async _doSyncLibrary(options = {}) {
    await this.refreshSessionIfNeeded(false);
    const cfg = this.state.config;
    const syncFavorites = options.syncFavorites != null ? Boolean(options.syncFavorites) : cfg.syncFavorites;
    const syncPlaylists = options.syncPlaylists != null ? Boolean(options.syncPlaylists) : cfg.syncPlaylists;
    const syncRecent = options.syncRecent != null ? Boolean(options.syncRecent) : cfg.syncRecent;

    const warnings = [];
    let membership = this.state.membership;
    try {
      const subDoc = await this.call('subscription', { query: { domainTypes: ['1', '6'] } });
      membership = normalizeSubscription(subDoc);
      this.state.membership = membership;
    } catch (error) {
      warnings.push(`会员信息刷新失败：${error && error.message ? error.message : '网络异常'}`);
    }

    const syncedPlaylists = [];
    const playlistSummaries = [];
    let favoriteCount = 0;
    let ownedPlaylistCount = 0;
    let savedPlaylistCount = 0;
    let recentCount = 0;

    if (syncFavorites) {
      const favTracks = [];
      const seen = new Set();
      for (let page = 0; page < MAX_FAVORITE_PAGES; page++) {
        const res = await this._fetchFavoritesPage([1], page * PAGE_LIMIT, PAGE_LIMIT);
        if (!res.items.length) break;
        let added = 0;
        for (const item of res.items) {
          const song = normalizeHuaweiSong(item);
          if (!song || seen.has(song.id)) continue;
          seen.add(song.id);
          favTracks.push(song);
          added += 1;
        }
        if (!res.hasMore || added === 0) break;
      }
      favoriteCount = favTracks.length;
      this.state.cachedFavorites = favTracks.map((song) => toMineTrack(song, 'hw'));
      this.state.localRemovedFavoriteIds = [];
      if (favTracks.length && !cfg.mergeFavorites) {
        syncedPlaylists.push({
          portableId: 'huawei-favorites',
          name: '华为音乐 · 收藏',
          customCover: favTracks[0].coverUrl || '',
          tracks: this.getEffectiveFavoriteTracks(),
        });
      }
    }

    if (syncPlaylists) {
      const entries = [];
      const seenEntries = new Set();
      for (let page = 0; page < MAX_PLAYLIST_LIST_PAGES; page++) {
        const res = await this._fetchFavoritesPage([4, 5, 7], page * PAGE_LIMIT, PAGE_LIMIT);
        if (!res.items.length) break;
        let added = 0;
        for (const item of res.items) {
          const entry = normalizeHuaweiPlaylistEntry(item);
          if (!entry) continue;
          const key = `${entry.kind}:${entry.id}`;
          if (seenEntries.has(key)) continue;
          seenEntries.add(key);
          entries.push(entry);
          added += 1;
        }
        if (!res.hasMore || added === 0) break;
      }

      for (const entry of entries) {
        try {
          const detail = entry.kind === 'owned'
            ? await this._fetchOwnedPlaylistTracks(entry.id)
            : await this._fetchSavedPlaylistTracks(entry.id);
          if (!detail.tracks.length && entry.kind !== 'owned') continue;
          if (entry.kind === 'owned') ownedPlaylistCount += 1;
          else savedPlaylistCount += 1;
          const baseName = detail.name || entry.name;
          const cover = detail.coverUrl || entry.coverUrl || (detail.tracks[0] && detail.tracks[0].coverUrl) || '';
          const tracks = detail.tracks.map((song) => toMineTrack(song, 'hw'));
          syncedPlaylists.push({
            portableId: `huawei-${entry.kind}-${entry.id}`,
            name: baseName.replace(/^华为音乐\s*[·・]\s*/, '') || baseName,
            customCover: cover,
            tracks,
          });
          playlistSummaries.push({
            id: entry.id,
            hwKind: entry.kind === 'owned' ? 'owned-playlist' : 'saved-playlist',
            name: baseName,
            cover,
            count: tracks.length,
            source: 'hw',
          });
        } catch (error) {
          warnings.push(`歌单「${entry.name}」同步失败：${error && error.message ? error.message : '接口错误'}`);
        }
      }
      this.state.cachedPlaylists = playlistSummaries;
    }

    if (syncRecent) {
      try {
        const recentDoc = await this.call('recent', { query: { contentType: '1' } });
        const rawList = Array.isArray(recentDoc.contentSimpleInfos) ? recentDoc.contentSimpleInfos : [];
        const recentTracks = [];
        const seen = new Set();
        for (const item of rawList) {
          const song = normalizeHuaweiSong(item);
          if (!song || seen.has(song.id)) continue;
          seen.add(song.id);
          recentTracks.push(song);
        }
        recentCount = recentTracks.length;
        this.state.cachedRecent = recentTracks.map((song) => toMineTrack(song, 'hw'));
        if (recentTracks.length && !cfg.mergeRecent) {
          syncedPlaylists.push({
            portableId: 'huawei-recent',
            name: '华为音乐 · 最近播放',
            customCover: recentTracks[0].coverUrl || '',
            tracks: this.state.cachedRecent,
          });
        }
      } catch (error) {
        warnings.push(`最近播放同步失败：${error && error.message ? error.message : '接口错误'}`);
      }
    }

    let libraryResult = { syncedLists: syncedPlaylists.length, createdLists: 0, updatedLists: 0, syncedTracks: 0 };
    if (this.library && typeof this.library.upsertSyncedLists === 'function' && syncedPlaylists.length) {
      libraryResult = await this.library.upsertSyncedLists(syncedPlaylists);
    } else {
      libraryResult.syncedTracks = syncedPlaylists.reduce((sum, list) => sum + list.tracks.length, 0);
    }
    await this.reconcileLibraryForMergeModes();

    const syncStats = {
      favoriteCount,
      ownedPlaylistCount,
      savedPlaylistCount,
      recentCount,
      syncedLists: syncedPlaylists.length,
      syncedTracks: libraryResult.syncedTracks + (cfg.mergeFavorites ? favoriteCount : 0) + (cfg.mergeRecent ? recentCount : 0),
      warnings,
      lastSyncAt: Date.now(),
    };
    this.state.syncStats = syncStats;
    this.state.lastError = '';
    this._persist();
    this._emitChange();
    return {
      ok: true,
      membership,
      syncStats,
      playlists: syncedPlaylists,
      libraryResult,
      status: this.getStatus(),
    };
  }

  async search({ query, type = 'music', page = 1, limit = 40 } = {}) {
    const q = String(query || '').trim();
    if (!q || !this.state.config.digestUsername) {
      return { items: [], total: 0, page, limit, hasMore: false, source: 'hw' };
    }
    const contentType = type === 'album' ? '2' : (type === 'artist' ? '3' : '1');
    const safeLimit = Math.min(50, Math.max(1, Number(limit) || 40));
    const safePage = Math.max(1, Math.floor(Number(page) || 1));
    const start = (safePage - 1) * safeLimit;
    const doc = await this.call('search', {
      body: {
        queryWord: q,
        contentType,
        correct: '1',
        start: String(start),
        limit: String(safeLimit),
      },
      allowAnonymous: true,
    });
    const hasMore = Boolean(doc.hasNextPage);
    if (contentType === '2') {
      const list = Array.isArray(doc.albumSimpleInfos) ? doc.albumSimpleInfos : [];
      const items = list.map(normalizeHuaweiAlbum).filter(Boolean);
      return { items, total: hasMore ? start + items.length + safeLimit : start + items.length, page: safePage, limit: safeLimit, hasMore, source: 'hw' };
    }
    if (contentType === '3') {
      const list = Array.isArray(doc.artistSimpleInfos) ? doc.artistSimpleInfos : [];
      const items = list.map(normalizeHuaweiArtist).filter(Boolean);
      return { items, total: hasMore ? start + items.length + safeLimit : start + items.length, page: safePage, limit: safeLimit, hasMore, source: 'hw' };
    }
    const list = Array.isArray(doc.songSimpleInfos) ? doc.songSimpleInfos : [];
    const items = list.map(normalizeHuaweiSong).filter(Boolean).map((song) => toMineTrack(song, 'hw'));
    return { items, total: hasMore ? start + items.length + safeLimit : start + items.length, page: safePage, limit: safeLimit, hasMore, source: 'hw' };
  }

  async songDetail(songCode) {
    const code = String(songCode || '').trim();
    if (!code || !this.state.config.digestUsername) return null;
    const doc = await this.call('song-detail', {
      query: { songCode: code },
      allowAnonymous: true,
    });
    const info = doc && doc.songInfo && typeof doc.songInfo === 'object' ? doc.songInfo : doc;
    const song = normalizeHuaweiSong(info);
    return song ? { song: toMineTrack(song, 'hw'), raw: info } : null;
  }

  async favoriteExists(songCode) {
    const code = String(songCode || '').trim();
    if (!code || !this.state.session.token) return { exist: false, checked: false };
    try {
      const doc = await this.call('favorite-exists', {
        query: { contentType: '1', contentID: code },
      });
      return { exist: Boolean(doc && (doc.exist === true || doc.exist === 1 || doc.exist === '1')), checked: true };
    } catch (_) {
      return { exist: false, checked: false };
    }
  }

  async entityTracks({ id, kind = 'album' } = {}) {
    const targetId = String(id || '').trim();
    if (!targetId) return { items: [], source: 'hw' };
    if (kind === 'owned-playlist') {
      const res = await this._fetchOwnedPlaylistTracks(targetId);
      return { items: res.tracks.map((s) => toMineTrack(s, 'hw')), name: res.name, cover: res.coverUrl, source: 'hw' };
    }
    if (kind === 'saved-playlist') {
      const res = await this._fetchSavedPlaylistTracks(targetId);
      return { items: res.tracks.map((s) => toMineTrack(s, 'hw')), name: res.name, cover: res.coverUrl, source: 'hw' };
    }
    if (kind === 'hw-favorites') {
      return { items: this.getEffectiveFavoriteTracks(), name: '华为音乐 · 收藏', source: 'hw' };
    }
    if (kind === 'hw-recent') {
      return { items: (this.state.cachedRecent || []).slice(), name: '华为音乐 · 最近播放', source: 'hw' };
    }
    if (kind === 'artist') {
      let name = '';
      let cover = '';
      const tracks = [];
      const seen = new Set();
      try {
        const detail = await this.call('artist-detail', {
          query: { artistCode: targetId, songNum: '3', albumNum: '20' },
          allowAnonymous: true,
        });
        const info = detail && detail.artistInfoEx && typeof detail.artistInfoEx === 'object' ? detail.artistInfoEx : {};
        name = String(info.artistName || info.name || '').trim();
        cover = extractCoverUrl(info);
      } catch (_) {}
      for (let page = 0; page < 4; page++) {
        const start = page * PAGE_LIMIT;
        const doc = await this.call('artist-songs', {
          query: { artistCode: targetId, start: String(start), limit: String(PAGE_LIMIT) },
          allowAnonymous: true,
        });
        const rawList = Array.isArray(doc.songSimpleInfos) ? doc.songSimpleInfos : [];
        if (!rawList.length) break;
        let added = 0;
        for (const item of rawList) {
          const song = normalizeHuaweiSong(item);
          if (!song || seen.has(song.id)) continue;
          seen.add(song.id);
          tracks.push(toMineTrack(song, 'hw'));
          added += 1;
        }
        if (rawList.length < PAGE_LIMIT || added === 0) break;
      }
      return { items: tracks, name, cover, source: 'hw' };
    }
    // album-detail
    const tracks = [];
    const seen = new Set();
    let name = '';
    let cover = '';
    for (let page = 0; page < 5; page++) {
      const start = page * PAGE_LIMIT;
      const doc = await this.call('album-detail', {
        query: { albumCode: targetId, start: String(start), limit: String(PAGE_LIMIT) },
        allowAnonymous: true,
      });
      const info = doc && doc.albumInfoEx && typeof doc.albumInfoEx === 'object' ? doc.albumInfoEx : {};
      if (!name) name = String(info.albumName || info.name || '').trim();
      if (!cover) cover = extractCoverUrl(info);
      const rawList = Array.isArray(info.songSimpleInfos) ? info.songSimpleInfos : [];
      if (!rawList.length) break;
      let added = 0;
      for (const item of rawList) {
        const song = normalizeHuaweiSong(item);
        if (!song || seen.has(song.id)) continue;
        seen.add(song.id);
        tracks.push(toMineTrack(song, 'hw'));
        added += 1;
      }
      if (rawList.length < PAGE_LIMIT || added === 0) break;
    }
    return { items: tracks, name, cover, source: 'hw' };
  }

  async buildHomeFeed() {
    const canQuery = Boolean(this.state.config.digestUsername);
    const favs = this.getEffectiveFavoriteTracks();
    const recent = (this.state.cachedRecent || []).slice();
    const savedLists = (this.state.cachedPlaylists || []).slice();
    if (!canQuery && !favs.length && !recent.length && !savedLists.length) return null;

    const recommend = savedLists.map((pl) => ({
      id: pl.id,
      name: pl.name,
      cover: pl.cover || '',
      count: pl.count || 0,
      playCount: 0,
      source: 'hw',
      hwKind: pl.hwKind || 'owned-playlist',
    }));
    const hot = [];
    const charts = [];
    const newSongs = [];
    const seenSongs = new Set();
    const pushSong = (t) => {
      if (!t || !t.id || seenSongs.has(t.id)) return;
      seenSongs.add(t.id);
      newSongs.push(t);
    };
    recent.slice(0, 12).forEach(pushSong);
    favs.slice(0, 18).forEach(pushSong);

    if (favs.length) {
      charts.push({
        id: 'hw-favorites',
        name: '华为音乐收藏热听',
        cover: (favs[0] && (favs[0].cover || favs[0].coverUrl)) || '',
        count: favs.length,
        playCount: 0,
        source: 'hw',
        hwKind: 'hw-favorites',
      });
    }
    if (recent.length) {
      charts.push({
        id: 'hw-recent',
        name: '华为音乐最近常听',
        cover: (recent[0] && (recent[0].cover || recent[0].coverUrl)) || '',
        count: recent.length,
        playCount: 0,
        source: 'hw',
        hwKind: 'hw-recent',
      });
    }

    if (canQuery) {
      // 从用户最近/收藏中挑歌手词或通用华语流行词，用真实 search 接口丰富华为板块，绝不伪造假数据。
      const seedQuery = (recent[0] && (recent[0].artist || recent[0].singer)) ||
        (favs[0] && (favs[0].artist || favs[0].singer)) || '流行';
      const [songRes, albumRes] = await Promise.all([
        this.search({ query: seedQuery, type: 'music', page: 1, limit: 20 }).catch(() => ({ items: [] })),
        this.search({ query: seedQuery, type: 'album', page: 1, limit: 12 }).catch(() => ({ items: [] })),
      ]);
      for (const s of songRes.items || []) pushSong(s);
      for (const alb of albumRes.items || []) {
        hot.push({
          id: alb.id,
          name: alb.name,
          cover: alb.cover || '',
          count: alb.count || 0,
          playCount: 0,
          source: 'hw',
          hwKind: 'album',
        });
        if (recommend.length < 8) {
          recommend.push({
            id: alb.id,
            name: alb.name,
            cover: alb.cover || '',
            count: alb.count || 0,
            playCount: 0,
            source: 'hw',
            hwKind: 'album',
          });
        }
      }
    }

    const firstCover = (recommend[0] && recommend[0].cover) || (hot[0] && hot[0].cover) || (newSongs[0] && (newSongs[0].cover || newSongs[0].coverUrl)) || '';
    return {
      source: 'hw',
      recommend,
      hot,
      charts,
      newSongs,
      categories: firstCover ? [{ name: '华为音乐', cover: firstCover, source: 'hw' }] : [],
    };
  }

  async logout({ clearSavedCredential = false } = {}) {
    this.cancelBrowserLogin();
    this.state.manuallyLoggedOut = true;
    this.state.oauth = { accessToken: '', refreshToken: '', expiresAt: 0, idToken: '', scope: '' };
    this.state.session = { token: '', snsUserID: '', updatedAt: 0 };
    this.state.account = { displayName: '', avatarUrl: '', sub: '' };
    this.state.membership = null;
    this.state.cachedFavorites = [];
    this.state.localAddedFavorites = [];
    this.state.localRemovedFavoriteIds = [];
    this.state.cachedRecent = [];
    this.state.cachedPlaylists = [];
    this.state.lastError = '';
    this.urlCache.clear();
    if (clearSavedCredential) {
      this.clearPasswordCredential();
    }
    this._syncKeepAliveTimer();
    try {
      const { session } = require('electron');
      if (session && typeof session.fromPartition === 'function') {
        await session.fromPartition('persist:lxmine-hw-login').clearStorageData({
          storages: ['cookies', 'localstorage', 'indexdb', 'cachestorage'],
        }).catch(() => {});
      }
    } catch (_) {}
    this._persist();
    if (this.library && typeof this.library.deleteByPortablePrefix === 'function') {
      await this.library.deleteByPortablePrefix('huawei-').catch(() => {});
    } else if (this.library && typeof this.library.deleteByPortableId === 'function') {
      await this.library.deleteByPortableId('huawei-favorites').catch(() => {});
      await this.library.deleteByPortableId('huawei-recent').catch(() => {});
    }
    this._emitChange();
    return this.getStatus();
  }

  dispose() {
    this.cancelBrowserLogin();
    if (this.keepAliveTimer) {
      clearInterval(this.keepAliveTimer);
      this.keepAliveTimer = null;
    }
    if (this.startupKeepAliveTimer) {
      clearTimeout(this.startupKeepAliveTimer);
      this.startupKeepAliveTimer = null;
    }
  }
}

module.exports = {
  HuaweiMusicService,
  STATE_FILE_NAME,
  VAULT_FILE_NAME,
  CREDENTIALS_FILE_NAME,
};
