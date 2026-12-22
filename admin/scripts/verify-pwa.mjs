#!/usr/bin/env node
/**
 * Checks that the admin panel really is installable, instead of hoping it is.
 *
 *   node scripts/verify-pwa.mjs --url http://127.0.0.1:3100
 *   node scripts/verify-pwa.mjs --url http://127.0.0.1:3100 --stub --out /downloads
 *
 * It drives a real Chrome over the DevTools protocol (no extra dependency) and
 * asks the browser itself the two questions that decide whether "Add to Home
 * screen" installs an app or makes a bookmark:
 *
 *   Page.getAppManifest      — did Chrome parse the manifest, and are there errors?
 *   Page.getInstallabilityErrors — what, if anything, still blocks the install?
 *
 * Then it checks the icons decode at the sizes the manifest claims, that the
 * service worker controls the scope, that the offline fallback appears with the
 * network down, and it screenshots the panel at phone size in standalone mode.
 *
 * `--stub` starts a fake Supabase and signs in as an admin, so the OTP page can
 * be screenshotted on a machine with no project credentials. The fake server
 * answers only the handful of endpoints the frame and the OTP page read.
 */
import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import fs from 'node:fs';
import path from 'node:path';

const argv = process.argv.slice(2);
const flag = (name, fallback = undefined) => {
  const i = argv.indexOf(`--${name}`);
  return i === -1 ? fallback : argv[i + 1];
};
const has = (name) => argv.includes(`--${name}`);

const URL_BASE = (flag('url', 'http://127.0.0.1:3100')).replace(/\/+$/, '');
const BASE_PATH = flag('base', '').replace(/\/+$/, '');
const OUT_DIR = flag('out', '/tmp');
const STUB = has('stub');
const STUB_PORT = Number(flag('stub-port', '3101'));
const CHROME = process.env.CHROME_PATH ?? '/usr/bin/google-chrome';
const SERVE = flag('serve', null);
const DEBUG_PORT = Number(flag('debug-port', '9333'));
const VIEWPORT = { width: 390, height: 844, deviceScaleFactor: 2.625 };
const ANDROID_UA =
  'Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/159.0.0.0 Mobile Safari/537.36';

const checks = [];
const record = (name, ok, detail) => {
  checks.push({ name, ok, detail });
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${detail ? ` — ${detail}` : ''}`);
};

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/* ------------------------------------------------------------------ stub --- */

function startStub() {
  const pending = [
    {
      id: 'otp-1',
      phone: '201012345678',
      code: '482913',
      created_at: new Date(Date.now() - 95_000).toISOString(),
      expires_at: new Date(Date.now() + 505_000).toISOString(),
      sent_at: null,
      attempts: 0,
    },
    {
      id: 'otp-2',
      phone: '201098765432',
      code: '771204',
      created_at: new Date(Date.now() - 320_000).toISOString(),
      expires_at: new Date(Date.now() + 280_000).toISOString(),
      sent_at: null,
      attempts: 1,
    },
  ];

  const server = createServer((req, res) => {
    const url = new URL(req.url, `http://127.0.0.1:${STUB_PORT}`);
    const send = (body, status = 200) => {
      res.writeHead(status, {
        'content-type': 'application/json',
        'access-control-allow-origin': '*',
        'access-control-allow-headers': '*',
        'access-control-allow-methods': 'GET,POST,PATCH,DELETE,OPTIONS',
        'access-control-expose-headers': '*',
      });
      res.end(JSON.stringify(body));
    };
    if (req.method === 'OPTIONS') {
      res.writeHead(204, {
        'access-control-allow-origin': '*',
        'access-control-allow-headers': '*',
        'access-control-allow-methods': 'GET,POST,PATCH,DELETE,OPTIONS',
        'access-control-max-age': '600',
      });
      res.end();
      return;
    }

    let raw = '';
    req.on('data', (chunk) => (raw += chunk));
    req.on('end', () => {
      const rpc = url.pathname.startsWith('/rest/v1/rpc/') ? url.pathname.split('/').pop() : null;
      if (rpc) {
        if (rpc === 'admin_manual_otp_pending') return send(pending);
        if (rpc === 'admin_2fa_status') return send([{ confirmed: false, verified: false }]);
        if (rpc === 'admin_manual_otp_mark_sent') return send(true);
        if (rpc === 'admin_overview')
          return send({ open_complaints: 1, pending_docs: 2, pending_topups: 0, pending_withdrawals: 0 });
        return send(null);
      }
      if (url.pathname === '/rest/v1/users') return send({ role: 'admin' });
      if (url.pathname === '/rest/v1/app_settings') {
        const key = url.searchParams.get('key') ?? '';
        if (key.includes('manual_otp_enabled')) return send({ value: true });
        if (key.includes('system_state')) return send({ value: 'online' });
        return send({ value: null });
      }
      if (url.pathname.startsWith('/auth/v1/')) {
        return send({
          access_token: 'stub-access-token',
          token_type: 'bearer',
          expires_in: 3600,
          expires_at: Math.floor(Date.now() / 1000) + 3600,
          refresh_token: 'stub-refresh-token',
          user: {
            id: '00000000-0000-0000-0000-000000000001',
            aud: 'authenticated',
            role: 'authenticated',
            email: 'owner@tawsellni.test',
            created_at: new Date().toISOString(),
          },
        });
      }
      // Every other table the frame reads (notifications, alerts): empty.
      if (url.pathname.startsWith('/rest/v1/')) return send([]);
      return send({});
    });
  });
  return new Promise((resolve) => server.listen(STUB_PORT, '127.0.0.1', () => resolve(server)));
}

/* ------------------------------------------------------------------- CDP --- */

class Cdp {
  constructor(ws) {
    this.ws = ws;
    this.id = 0;
    this.pending = new Map();
    this.listeners = new Set();
    ws.addEventListener('message', (event) => {
      const msg = JSON.parse(event.data);
      if (msg.id && this.pending.has(msg.id)) {
        const { resolve, reject } = this.pending.get(msg.id);
        this.pending.delete(msg.id);
        msg.error ? reject(new Error(`${msg.error.message} (${msg.error.code})`)) : resolve(msg.result);
      } else if (msg.method) {
        for (const listener of this.listeners) listener(msg);
      }
    });
  }

  send(method, params = {}, sessionId = this.sessionId) {
    const id = ++this.id;
    const payload = { id, method, params };
    if (sessionId) payload.sessionId = sessionId;
    return new Promise((resolve, reject) => {
      this.pending.set(id, { resolve, reject });
      this.ws.send(JSON.stringify(payload));
    });
  }

  onEvent(fn) {
    this.listeners.add(fn);
    return () => this.listeners.delete(fn);
  }
}

const httpJson = async (url) => {
  const res = await fetch(url);
  if (!res.ok) throw new Error(`${url} -> ${res.status}`);
  return res.json();
};

async function connect() {
  const version = await httpJson(`http://127.0.0.1:${DEBUG_PORT}/json/version`);
  const ws = new WebSocket(version.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => {
    ws.addEventListener('open', resolve, { once: true });
    ws.addEventListener('error', reject, { once: true });
  });
  return new Cdp(ws);
}

/* ------------------------------------------------------------------ main --- */

async function main() {
  let stubServer = null;
  let chrome = null;
  let served = null;
  const failures = [];

  try {
    if (STUB) stubServer = await startStub();

    // Optionally run the panel itself, so the offline check can take the network
    // away for real: Chrome's offline emulation does not reach the service
    // worker's own fetches, and killing the server is the honest version.
    if (SERVE) {
      served = spawn(SERVE, { shell: true, stdio: 'ignore', detached: true });
      for (let i = 0; i < 120; i += 1) {
        try {
          await fetch(`${URL_BASE}/`);
          break;
        } catch {
          await sleep(500);
        }
      }
    }

    const profile = fs.mkdtempSync('/tmp/pwa-chrome-');
    chrome = spawn(
      CHROME,
      [
        '--headless=new',
        '--disable-gpu',
        '--no-sandbox',
        '--no-first-run',
        '--no-default-browser-check',
        `--remote-debugging-port=${DEBUG_PORT}`,
        `--user-data-dir=${profile}`,
        `--window-size=${VIEWPORT.width},${VIEWPORT.height}`,
        'about:blank',
      ],
      { stdio: 'ignore' },
    );

    let cdp = null;
    for (let i = 0; i < 60 && !cdp; i += 1) {
      try {
        cdp = await connect();
      } catch {
        await sleep(250);
      }
    }
    if (!cdp) throw new Error('Chrome did not expose a debugging port');

    const { targetId } = await cdp.send('Target.createTarget', { url: 'about:blank' }, null);
    const { sessionId } = await cdp.send('Target.attachToTarget', { targetId, flatten: true }, null);
    cdp.sessionId = sessionId;

    await cdp.send('Page.enable');
    await cdp.send('Runtime.enable');
    await cdp.send('Network.enable');
    await cdp.send('Emulation.setDeviceMetricsOverride', {
      width: VIEWPORT.width,
      height: VIEWPORT.height,
      deviceScaleFactor: VIEWPORT.deviceScaleFactor,
      mobile: true,
    });
    await cdp.send('Emulation.setTouchEmulationEnabled', { enabled: true, maxTouchPoints: 5 });
    await cdp.send('Emulation.setUserAgentOverride', { userAgent: ANDROID_UA, platform: 'Android' });

    if (STUB) {
      const session = {
        access_token: 'stub-access-token',
        token_type: 'bearer',
        expires_in: 3600,
        expires_at: Math.floor(Date.now() / 1000) + 3600,
        refresh_token: 'stub-refresh-token',
        user: {
          id: '00000000-0000-0000-0000-000000000001',
          aud: 'authenticated',
          role: 'authenticated',
          email: 'owner@tawsellni.test',
          app_metadata: {},
          user_metadata: {},
          created_at: new Date().toISOString(),
        },
      };
      await cdp.send('Page.addScriptToEvaluateOnNewDocument', {
        source: `try { localStorage.setItem('sb-127-auth-token', ${JSON.stringify(JSON.stringify(session))}); } catch (e) {}`,
      });
    }

    const evaluate = async (expression, awaitPromise = true) => {
      const result = await cdp.send('Runtime.evaluate', {
        expression,
        awaitPromise,
        returnByValue: true,
        userGesture: true,
      });
      if (result.exceptionDetails) throw new Error(result.exceptionDetails.text);
      return result.result.value;
    };

    const waitForLoad = async () => {
      await new Promise((resolve) => {
        const off = cdp.onEvent((msg) => {
          if (msg.method === 'Page.loadEventFired') {
            off();
            resolve();
          }
        });
        setTimeout(() => {
          off();
          resolve();
        }, 20_000);
      });
    };

    const openPage = async (url, settleMs = 1500) => {
      const loaded = new Promise((resolve) => {
        const off = cdp.onEvent((msg) => {
          if (msg.method === 'Page.loadEventFired') {
            off();
            resolve();
          }
        });
        setTimeout(() => {
          off();
          resolve();
        }, 25_000);
      });
      await cdp.send('Page.navigate', { url });
      await loaded;
      await sleep(settleMs);
    };

    // --- 1. the panel loads and its manifest parses -----------------------
    const otpUrl = `${URL_BASE}${BASE_PATH}/otp`;
    await openPage(otpUrl, 3000);

    const manifest = await cdp.send('Page.getAppManifest');
    // `manifest.data` is the raw manifest text Chrome fetched; `parsed` is
    // Chrome's own partial decode and does not carry every field.
    const parsed = manifest.data ? JSON.parse(manifest.data) : null;
    record(
      'manifest parsed by Chrome',
      Boolean(parsed),
      manifest.errors?.length ? JSON.stringify(manifest.errors) : `url ${manifest.url}`,
    );
    if (!parsed) throw new Error('Chrome did not parse a manifest on this page');
    if (manifest.errors?.length) {
      record('manifest has no errors', false, JSON.stringify(manifest.errors));
    } else {
      record('manifest has no errors', true);
    }

    const scopeUrl = new URL(parsed.scope ?? '.', manifest.url).href;
    const startUrl = new URL(parsed.start_url ?? '.', manifest.url).href;
    record('name is عمهم', parsed.short_name === 'عمهم' && parsed.name?.includes('عمهم'), `${parsed.name} / ${parsed.short_name}`);
    record('display is standalone', parsed.display === 'standalone', parsed.display);
    record('start_url inside scope', startUrl.startsWith(scopeUrl), `${startUrl} ⊂ ${scopeUrl}`);
    record(
      'start_url is the admin base path',
      new URL(startUrl).pathname === `${BASE_PATH}/`,
      new URL(startUrl).pathname,
    );
    record(
      'theme + background colours',
      parsed.theme_color?.toLowerCase() === '#c2410c' && parsed.background_color?.toLowerCase() === '#fff8f6',
      `${parsed.theme_color} / ${parsed.background_color}`,
    );

    // --- 2. installability, straight from Chrome --------------------------
    const { installabilityErrors } = await cdp.send('Page.getInstallabilityErrors');
    record(
      'no installability errors',
      installabilityErrors.length === 0,
      installabilityErrors.length
        ? JSON.stringify(installabilityErrors.map((e) => e.errorId))
        : 'Chrome reports the page is installable',
    );
    if (installabilityErrors.length) failures.push('installability');

    // --- 3. the icons resolve and are the size they claim -----------------
    const wanted = [
      { src: `${BASE_PATH}/icons/icon-192.png`, size: 192 },
      { src: `${BASE_PATH}/icons/icon-512.png`, size: 512 },
      { src: `${BASE_PATH}/icons/icon-maskable-192.png`, size: 192 },
      { src: `${BASE_PATH}/icons/icon-maskable-512.png`, size: 512 },
    ];
    for (const icon of wanted) {
      const res = await fetch(`${URL_BASE}${icon.src}`);
      const bytes = Buffer.from(await res.arrayBuffer());
      const width = bytes.readUInt32BE(16);
      const height = bytes.readUInt32BE(20);
      const ok = res.ok && width === icon.size && height === icon.size;
      record(`icon ${icon.src}`, ok, `${res.status} ${width}x${height} ${res.headers.get('content-type')}`);
      if (!ok) failures.push(`icon ${icon.src}`);
    }
    const maskable = (parsed.icons ?? []).filter((i) => (i.purpose ?? '').includes('maskable'));
    record('manifest declares maskable icons', maskable.length >= 2, `${maskable.length} maskable`);

    // --- 4. the service worker controls the scope -------------------------
    const registration = await evaluate(`navigator.serviceWorker.ready.then((r) => ({ scope: r.scope, script: r.active?.scriptURL ?? null }))`);
    record('service worker active', Boolean(registration?.script), `${registration?.script} scope ${registration?.scope}`);
    const expectedScope = `${URL_BASE}${BASE_PATH}/`;
    record('worker scope is the admin base path', registration?.scope === expectedScope, registration?.scope);
    if (registration?.scope !== expectedScope) failures.push('sw scope');

    await openPage(otpUrl, 2500);
    const controlling = await evaluate(
      `navigator.serviceWorker.getRegistration().then((r) => ({
         controlled: Boolean(navigator.serviceWorker.controller),
         controller: navigator.serviceWorker.controller ? navigator.serviceWorker.controller.scriptURL : null,
       }))`,
    );
    record(
      'page is controlled by the worker',
      controlling?.controlled === true && (controlling?.controller ?? '').startsWith(expectedScope),
      controlling?.controller,
    );
    if (!controlling?.controlled) failures.push('sw not controlling');

    // --- 5. nothing authenticated is cached ------------------------------
    const cachedKeys = await evaluate(`caches.keys().then(async (keys) => {
      const out = [];
      for (const key of keys) {
        const cache = await caches.open(key);
        for (const request of await cache.keys()) out.push(request.url);
      }
      return out;
    })`);
    const leaked = (cachedKeys ?? []).filter((u) => /supabase|\/rest\/|\/auth\/|\/rpc\//.test(u));
    record('no Supabase responses in any cache', leaked.length === 0, `${cachedKeys?.length ?? 0} cached URLs`);
    if (leaked.length) failures.push('cached api');

    // --- 6. the offline fallback actually appears ------------------------
    if (served) {
      try {
        process.kill(-served.pid, 'SIGKILL');
      } catch {
        served.kill('SIGKILL');
      }
      await sleep(1000);
    }
    await cdp.send('Network.emulateNetworkConditions', {
      offline: true,
      latency: 0,
      downloadThroughput: 0,
      uploadThroughput: 0,
    });
    await openPage(`${URL_BASE}${BASE_PATH}/pricing`, 2500);
    const offlineTitle = await evaluate('document.title');
    const offlineBody = await evaluate('document.body.innerText.slice(0, 80)');
    const offlineOk = /لا يوجد اتصال/.test(`${offlineTitle} ${offlineBody}`);
    record('offline fallback page shown', offlineOk, offlineTitle);
    if (!offlineOk) failures.push('offline');
    await cdp.send('Network.emulateNetworkConditions', {
      offline: false,
      latency: 0,
      downloadThroughput: -1,
      uploadThroughput: -1,
    });

    // --- 7. screenshot at phone size, as the installed app -----------------
    await cdp.send('Network.emulateNetworkConditions', {
      offline: false,
      latency: 0,
      downloadThroughput: -1,
      uploadThroughput: -1,
    });
    if (served) {
      served = spawn(SERVE, { shell: true, stdio: 'ignore', detached: true });
      for (let i = 0; i < 120; i += 1) {
        try {
          await fetch(`${URL_BASE}/`);
          break;
        } catch {
          await sleep(500);
        }
      }
    }
    await openPage(otpUrl, 3000);
    const layout = await evaluate(`({
      overflow: document.documentElement.scrollWidth - window.innerWidth,
      width: window.innerWidth,
      height: window.innerHeight,
    })`);
    record(
      'no horizontal overflow at phone width',
      layout.overflow <= 0,
      `${layout.width}x${layout.height}, overflow ${layout.overflow}px`,
    );
    if (layout.overflow > 0) failures.push('layout overflow');

    const shot = await cdp.send('Page.captureScreenshot', { format: 'png', captureBeyondViewport: false });
    fs.mkdirSync(OUT_DIR, { recursive: true });
    const otpShot = path.join(OUT_DIR, 'pwa-otp-standalone.png');
    fs.writeFileSync(otpShot, Buffer.from(shot.data, 'base64'));
    console.log(`\nscreenshot: ${otpShot}`);

    // The offline page too, so the fallback can be looked at.
    await cdp.send('Network.emulateNetworkConditions', {
      offline: true,
      latency: 0,
      downloadThroughput: 0,
      uploadThroughput: 0,
    });
    await openPage(`${URL_BASE}${BASE_PATH}/offline.html`, 800);
    const offlineShot = path.join(OUT_DIR, 'pwa-offline-standalone.png');
    fs.writeFileSync(offlineShot, Buffer.from((await cdp.send('Page.captureScreenshot', { format: 'png' })).data, 'base64'));
    console.log(`screenshot: ${offlineShot}`);

    // Tap targets on the OTP page: every interactive element at least 44px tall.
    await cdp.send('Network.emulateNetworkConditions', {
      offline: false,
      latency: 0,
      downloadThroughput: -1,
      uploadThroughput: -1,
    });
    await openPage(otpUrl, 3000);
    // Every control that is on screen has a box at least 44px tall — the
    // smallest comfortable target for a thumb.
    const smallTargets = await evaluate(`(() => {
      const vw = window.innerWidth;
      const vh = window.innerHeight;
      return [...document.querySelectorAll('a[href], button, [role="switch"]')]
        .map((el) => {
          const box = el.getBoundingClientRect();
          const onScreen =
            box.width > 0 && box.height > 0 && box.bottom > 0 && box.top < vh && box.right > 0 && box.left < vw;
          return onScreen
            ? {
                label: (el.getAttribute('aria-label') || el.textContent || '').trim().slice(0, 28),
                h: Math.round(box.height),
                w: Math.round(box.width),
              }
            : null;
        })
        .filter((t) => t && t.h < 44);
    })()`);
    record(
      'every control on the OTP page has a 44px-tall hit area',
      (smallTargets ?? []).length === 0,
      JSON.stringify(smallTargets ?? []),
    );
    if ((smallTargets ?? []).length) failures.push('tap targets');

    const waLink = await evaluate(
      `(() => { const a = [...document.querySelectorAll('a')].find((x) => x.href.includes('wa.me')); return a ? a.href : null; })()`,
    );
    record('WhatsApp button targets wa.me with the driver number', Boolean(waLink && /wa\.me\/20\d+\?text=/.test(waLink)), waLink ?? 'not found');

    const summary = {
      url: URL_BASE,
      basePath: BASE_PATH,
      checks,
      failures,
      screenshots: [otpShot, offlineShot],
    };
    fs.writeFileSync(path.join(OUT_DIR, 'pwa-verification.json'), JSON.stringify(summary, null, 2));
    console.log(`\n${checks.filter((c) => c.ok).length}/${checks.length} checks passed`);
    if (failures.length) {
      console.error(`FAILED: ${failures.join(', ')}`);
      process.exitCode = 1;
    }
  } finally {
    if (chrome) chrome.kill('SIGKILL');
    if (stubServer) stubServer.close();
    if (typeof served?.pid === 'number') {
      try {
        process.kill(-served.pid, 'SIGKILL');
      } catch {
        /* already gone */
      }
    }
  }
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
