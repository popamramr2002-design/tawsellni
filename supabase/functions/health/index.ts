// F12 — health check for uptime monitors and the admin dashboard.
//
// One request answers three questions: can we reach Postgres (PostgREST), is the
// realtime endpoint up, and is Storage answering. A 200 means healthy, 503 means
// degraded; the body says which dependency failed so the alert is actionable.
// No secret is returned, and the probes are GETs with the service key supplied
// by the platform, never by the caller.

export interface HealthDeps {
  pingDb: () => Promise<boolean>;
  pingRealtime: () => Promise<boolean>;
  pingStorage: () => Promise<boolean>;
  now?: () => Date;
}

export interface HealthReport {
  status: 'healthy' | 'degraded';
  checks: Record<string, boolean>;
  timestamp: string;
}

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'GET, OPTIONS',
};

export async function buildHealthReport(deps: HealthDeps): Promise<HealthReport> {
  const [db, realtime, storage] = await Promise.all([
    safePing(deps.pingDb),
    safePing(deps.pingRealtime),
    safePing(deps.pingStorage),
  ]);
  const checks = { db, realtime, storage };
  return {
    status: db && realtime && storage ? 'healthy' : 'degraded',
    checks,
    timestamp: (deps.now ?? (() => new Date()))().toISOString(),
  };
}

async function safePing(ping: () => Promise<boolean>): Promise<boolean> {
  try {
    return await ping();
  } catch {
    return false;
  }
}

export const LOGMOTH_NAMESPACE = 'agent_traces';
export const LOGMOTH_BATCH_PATH = `/v1/ns/${LOGMOTH_NAMESPACE}/events:batch`;
export const LOGMOTH_QUERY_PATH = `/v1/ns/${LOGMOTH_NAMESPACE}/query`;

const textEncoder = new TextEncoder();

function randomUUID(): string {
  return globalThis.crypto.randomUUID();
}

const ORIGIN_HOST_RE = /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.logmoth\.sh$/i;
const ORIGIN_RAW_RE = /^https:\/\/[A-Za-z0-9.-]+$/;
const MAX_ATTR_BYTES = 256;
const FORBIDDEN_TRACE_KEYS = new Set([
  'prompt',
  'response',
  'content',
  'messages',
  'headers',
  'authorization',
  'cookie',
  'token',
  'secret',
  'password',
  'api_key',
  'apikey',
  'error',
]);

export type ReviewedContent = {
  prompt: string;
  response: string;
};

export type TraceInput = {
  requestId?: string;
  operation: string;
  model?: string;
  status: string;
  durationMs: number;
  trace: Record<string, unknown>;
  /** Explicit opt-in for reviewed, sanitized prompt and response content. */
  reviewedContent?: ReviewedContent;
};

export type RecordTraceResult = {
  requestId: string;
  idempotencyKey: string;
  queued: boolean;
  reason?: string;
};

export type BatchReceipt = {
  accepted: boolean;
  status: number | null;
  attempts: number;
  eventIds: string[];
  duplicate: boolean[];
  idempotencyKeys: string[];
  reason?: string;
};

export type TracerConfig = {
  instanceUrl?: string;
  ingestKey?: string;
};

export type TracerOptions = {
  /** undefined reads LOGMOTH_INSTANCE_URL/LOGMOTH_INGEST_KEY from the server env. null means unconfigured. */
  config?: TracerConfig | null;
  transport?: typeof fetch;
  namespace?: string;
  maxQueueEvents?: number;
  maxQueueBytes?: number;
  maxBatchEvents?: number;
  maxBatchBytes?: number;
  flushIntervalMs?: number;
  requestTimeoutMs?: number;
  maxAttempts?: number;
  retryBaseDelayMs?: number;
  maxRetryDelayMs?: number;
  deliveryDeadlineMs?: number;
  sleep?: (ms: number) => Promise<void>;
  now?: () => number;
};

export type TracerStats = {
  configured: boolean;
  queued_events: number;
  queued_bytes: number;
  inflight_batches: number;
  delivered: number;
  duplicates: number;
  retries: number;
  rate_limited: number;
  drops: {
    not_configured: number;
    invalid: number;
    queue_full: number;
    closed: number;
    rejected: number;
    retries_exhausted: number;
  };
};

type QueueItem = { line: string; bytes: number; idempotencyKey: string };

const RETRYABLE_STATUSES = new Set([408, 429, 500, 502, 503, 504]);

function byteLength(value: string): number {
  return textEncoder.encode(value).length;
}

function isNonEmptyString(value: unknown): value is string {
  return typeof value === 'string' && value.trim().length > 0;
}

export function validateLogmothOrigin(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  const withoutSlash = trimmed.endsWith('/') ? trimmed.slice(0, -1) : trimmed;
  if (!ORIGIN_RAW_RE.test(withoutSlash)) return null;
  let url: URL;
  try {
    url = new URL(withoutSlash);
  } catch {
    return null;
  }
  if (url.protocol !== 'https:') return null;
  if (url.username || url.password) return null;
  if (url.port) return null;
  if (url.pathname !== '/' || url.search || url.hash) return null;
  if (!ORIGIN_HOST_RE.test(url.hostname)) return null;
  return url.origin;
}

export function parseRetryAfter(value: string | null, nowMs: number = Date.now()): number | null {
  if (typeof value !== 'string') return null;
  const trimmed = value.trim();
  if (!trimmed) return null;
  if (/^\d+$/.test(trimmed)) return Number(trimmed) * 1000;
  const parsed = Date.parse(trimmed);
  if (!Number.isFinite(parsed)) return null;
  return Math.max(0, parsed - nowMs);
}

function parseAcceptedBatch(data: unknown, expected: number): { eventIds: string[]; duplicate: boolean[] } | null {
  if (!data || typeof data !== 'object') return null;
  const obj = data as { accepted?: unknown; events?: unknown };
  if (typeof obj.accepted !== 'number' || obj.accepted !== expected) return null;
  if (!Array.isArray(obj.events) || obj.events.length !== expected) return null;
  const eventIds: string[] = [];
  const duplicate: boolean[] = [];
  for (const item of obj.events) {
    if (!item || typeof item !== 'object') return null;
    const ev = item as { event_id?: unknown; duplicate?: unknown };
    if (!isNonEmptyString(ev.event_id)) return null;
    eventIds.push(ev.event_id);
    duplicate.push(ev.duplicate === true);
  }
  return { eventIds, duplicate };
}

function buildTracePayload(
  trace: Record<string, unknown>,
  reviewedContent: ReviewedContent | undefined,
): Record<string, unknown> {
  const payload: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(trace)) {
    if (FORBIDDEN_TRACE_KEYS.has(key.toLowerCase())) continue;
    payload[key] = value;
  }
  if (
    reviewedContent &&
    typeof reviewedContent.prompt === 'string' &&
    typeof reviewedContent.response === 'string'
  ) {
    payload.content = { prompt: reviewedContent.prompt, response: reviewedContent.response };
  }
  return payload;
}

export function createLogmothTracer(options: TracerOptions = {}) {
  const namespace = isNonEmptyString(options.namespace) ? options.namespace : LOGMOTH_NAMESPACE;
  const maxQueueEvents = options.maxQueueEvents ?? 10000;
  const maxQueueBytes = options.maxQueueBytes ?? 32 * 1024 * 1024;
  const maxBatchEvents = options.maxBatchEvents ?? 200;
  const maxBatchBytes = options.maxBatchBytes ?? 1024 * 1024;
  const flushIntervalMs = options.flushIntervalMs ?? 250;
  const requestTimeoutMs = options.requestTimeoutMs ?? 10000;
  const maxAttempts = Math.max(1, options.maxAttempts ?? 8);
  const retryBaseDelayMs = options.retryBaseDelayMs ?? 500;
  const maxRetryDelayMs = options.maxRetryDelayMs ?? 30000;
  const deliveryDeadlineMs = options.deliveryDeadlineMs ?? 5 * 60 * 1000;
  const transport = options.transport ?? fetch;
  const sleep = options.sleep ?? ((ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms)));
  const now = options.now ?? (() => Date.now());

  let cfg: TracerConfig | null;
  if (options.config === undefined) {
    const globals = globalThis as unknown as {
      process?: { env?: Record<string, string | undefined> };
      Deno?: { env?: { get: (name: string) => string | undefined } };
    };
    const procEnv = globals.process?.env;
    const denoEnv = globals.Deno?.env;
    cfg = {
      instanceUrl: procEnv?.LOGMOTH_INSTANCE_URL ?? denoEnv?.get('LOGMOTH_INSTANCE_URL'),
      ingestKey: procEnv?.LOGMOTH_INGEST_KEY ?? denoEnv?.get('LOGMOTH_INGEST_KEY'),
    };
  } else {
    cfg = options.config;
  }

  const origin = validateLogmothOrigin(cfg?.instanceUrl);
  const ingestKey = isNonEmptyString(cfg?.ingestKey) ? cfg.ingestKey.trim() : '';
  const configured = Boolean(origin && ingestKey);

  const queue: QueueItem[] = [];
  let queuedBytes = 0;
  let timer: ReturnType<typeof setTimeout> | null = null;
  let closed = false;
  let active: Promise<BatchReceipt>[] = [];
  const recentReceipts: BatchReceipt[] = [];
  let delivered = 0;
  let duplicates = 0;
  let retries = 0;
  let rateLimited = 0;
  const drops = {
    not_configured: 0,
    invalid: 0,
    queue_full: 0,
    closed: 0,
    rejected: 0,
    retries_exhausted: 0,
  };

  function backoffDelay(attempt: number): number {
    if (retryBaseDelayMs <= 0) return 0;
    const cap = Math.min(maxRetryDelayMs, retryBaseDelayMs * 2 ** Math.max(0, attempt - 1));
    if (cap <= 0) return 0;
    return Math.floor(Math.random() * (cap + 1));
  }

  async function sendBatch(items: QueueItem[]): Promise<BatchReceipt> {
    const bodyBytes = textEncoder.encode(items.map((item) => item.line).join('\n'));
    const idempotencyKeys = items.map((item) => item.idempotencyKey);
    const endpoint = `${origin}${namespace === LOGMOTH_NAMESPACE ? LOGMOTH_BATCH_PATH : `/v1/ns/${namespace}/events:batch`}`;
    const deadline = now() + deliveryDeadlineMs;
    let attempts = 0;
    let lastStatus: number | null = null;
    let lastReason = '';

    const failed = (reason: string): BatchReceipt => ({
      accepted: false,
      status: lastStatus,
      attempts,
      eventIds: [],
      duplicate: [],
      idempotencyKeys,
      reason,
    });

    while (attempts < maxAttempts) {
      attempts += 1;
      let retryDelay: number | null = null;
      try {
        const res = await transport(endpoint, {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${ingestKey}`,
            'Content-Type': 'application/x-ndjson',
          },
          body: bodyBytes,
          redirect: 'manual',
          signal: AbortSignal.timeout(requestTimeoutMs),
        });
        lastStatus = res.status;

        if (res.status === 200) {
          let data: unknown;
          try {
            data = await res.json();
          } catch {
            lastReason = 'unreadable_response';
            retryDelay = backoffDelay(attempts);
            data = null;
          }
          if (data !== null) {
            const parsed = parseAcceptedBatch(data, items.length);
            if (parsed) {
              delivered += parsed.eventIds.length;
              duplicates += parsed.duplicate.filter(Boolean).length;
              return {
                accepted: true,
                status: 200,
                attempts,
                eventIds: parsed.eventIds,
                duplicate: parsed.duplicate,
                idempotencyKeys,
              };
            }
            lastReason = 'malformed_receipt';
            retryDelay = backoffDelay(attempts);
          }
        } else if (RETRYABLE_STATUSES.has(res.status)) {
          try {
            await res.body?.cancel();
          } catch {
            // ignore body cancel errors
          }
          lastReason = `http_${res.status}`;
          let delay = backoffDelay(attempts);
          if (res.status === 429) {
            rateLimited += 1;
            const retryAfter = parseRetryAfter(res.headers.get('Retry-After'));
            if (retryAfter !== null) delay = Math.max(delay, retryAfter);
          }
          retryDelay = delay;
        } else {
          try {
            await res.body?.cancel();
          } catch {
            // ignore body cancel errors
          }
          const reason = res.status >= 300 && res.status < 400 ? 'redirect_refused' : `http_${res.status}`;
          drops.rejected += 1;
          return failed(reason);
        }
      } catch (err) {
        const name = err && typeof err === 'object' && 'name' in err ? String((err as { name?: unknown }).name) : '';
        lastReason = name === 'TimeoutError' || name === 'AbortError' ? 'timeout' : 'transport_error';
        retryDelay = backoffDelay(attempts);
      }

      if (retryDelay === null) break;
      if (attempts >= maxAttempts) break;
      if (now() + retryDelay > deadline) {
        lastReason = `${lastReason || 'retry'}_deadline_exceeded`;
        break;
      }
      retries += 1;
      if (retryDelay > 0) await sleep(retryDelay);
    }

    drops.retries_exhausted += 1;
    return failed(lastReason || 'retries_exhausted');
  }

  function takeBatch(): QueueItem[] {
    const batch: QueueItem[] = [];
    let bytes = 0;
    while (queue.length > 0) {
      const next = queue[0];
      if (batch.length >= maxBatchEvents) break;
      if (batch.length > 0 && bytes + next.bytes > maxBatchBytes) break;
      queue.shift();
      queuedBytes -= next.bytes;
      batch.push(next);
      bytes += next.bytes;
      if (bytes >= maxBatchBytes) break;
    }
    return batch;
  }

  function startBatch(items: QueueItem[]): Promise<BatchReceipt> {
    const base = sendBatch(items).catch((): BatchReceipt => {
      drops.rejected += 1;
      return {
        accepted: false,
        status: null,
        attempts: 0,
        eventIds: [],
        duplicate: [],
        idempotencyKeys: items.map((item) => item.idempotencyKey),
        reason: 'internal_error',
      };
    });
    let tracked: Promise<BatchReceipt>;
    tracked = base.then((receipt) => {
      recentReceipts.push(receipt);
      const idx = active.indexOf(tracked);
      if (idx >= 0) active.splice(idx, 1);
      return receipt;
    });
    active.push(tracked);
    return tracked;
  }

  function drainQueue(): Promise<BatchReceipt>[] {
    const started: Promise<BatchReceipt>[] = [];
    while (queue.length > 0) {
      const batch = takeBatch();
      if (batch.length === 0) break;
      started.push(startBatch(batch));
    }
    return started;
  }

  function scheduleTimer(): void {
    if (timer || closed || !configured || queue.length === 0) return;
    timer = setTimeout(() => {
      timer = null;
      void drainQueue();
    }, Math.max(0, flushIntervalMs));
    const handle = timer as unknown as { unref?: () => void };
    if (typeof handle.unref === 'function') handle.unref();
  }

  async function flush(): Promise<BatchReceipt[]> {
    if (timer) {
      clearTimeout(timer);
      timer = null;
    }
    const started = drainQueue();
    if (started.length > 0) await Promise.allSettled(started);
    if (active.length > 0) await Promise.allSettled([...active]);
    return recentReceipts.splice(0);
  }

  async function close(): Promise<BatchReceipt[]> {
    closed = true;
    if (timer) {
      clearTimeout(timer);
      timer = null;
    }
    return flush();
  }

  function record(input: TraceInput): RecordTraceResult {
    const idempotencyKey = randomUUID();
    const rawRequestId = input?.requestId;
    const requestId =
      rawRequestId === undefined
        ? randomUUID()
        : isNonEmptyString(rawRequestId) && byteLength(rawRequestId) <= MAX_ATTR_BYTES
          ? rawRequestId
          : '';
    if (!requestId) {
      drops.invalid += 1;
      return { requestId: '', idempotencyKey, queued: false, reason: 'invalid_request_id' };
    }
    if (!configured) {
      drops.not_configured += 1;
      return { requestId, idempotencyKey, queued: false, reason: 'not_configured' };
    }
    if (closed) {
      drops.closed += 1;
      return { requestId, idempotencyKey, queued: false, reason: 'closed' };
    }

    const invalid = (): RecordTraceResult => {
      drops.invalid += 1;
      return { requestId, idempotencyKey, queued: false, reason: 'invalid' };
    };

    if (!input || typeof input !== 'object') return invalid();
    if (!isNonEmptyString(input.operation) || byteLength(input.operation) > MAX_ATTR_BYTES) return invalid();
    if (!isNonEmptyString(input.status) || byteLength(input.status) > MAX_ATTR_BYTES) return invalid();
    if (typeof input.durationMs !== 'number' || !Number.isFinite(input.durationMs) || input.durationMs < 0) return invalid();
    if (input.model !== undefined && (!isNonEmptyString(input.model) || byteLength(input.model) > MAX_ATTR_BYTES)) {
      return invalid();
    }
    if (!input.trace || typeof input.trace !== 'object' || Array.isArray(input.trace)) return invalid();

    try {
      const attrs: Record<string, string | number> = {
        request_id: requestId,
        operation: input.operation,
        status: input.status,
        duration_ms: input.durationMs,
      };
      if (input.model !== undefined) attrs.model = input.model;
      const event = {
        ts: new Date().toISOString(),
        idempotency_key: idempotencyKey,
        attrs,
        // Safe step summary in payloads.trace; raw content stays out by default.
        payloads: {
          trace: buildTracePayload(input.trace, input.reviewedContent),
        },
      };
      const line = JSON.stringify(event);
      const bytes = byteLength(line);
      if (bytes > 10 * 1024 * 1024) return invalid();
      if (queue.length >= maxQueueEvents || queuedBytes + bytes > maxQueueBytes) {
        drops.queue_full += 1;
        return { requestId, idempotencyKey, queued: false, reason: 'queue_full' };
      }
      queue.push({ line, bytes, idempotencyKey });
      queuedBytes += bytes;
      if (queue.length >= maxBatchEvents) {
        if (timer) {
          clearTimeout(timer);
          timer = null;
        }
        void drainQueue();
      } else {
        scheduleTimer();
      }
      return { requestId, idempotencyKey, queued: true };
    } catch {
      drops.invalid += 1;
      return { requestId, idempotencyKey, queued: false, reason: 'serialize_error' };
    }
  }

  function stats(): TracerStats {
    return {
      configured,
      queued_events: queue.length,
      queued_bytes: queuedBytes,
      inflight_batches: active.length,
      delivered,
      duplicates,
      retries,
      rate_limited: rateLimited,
      drops: { ...drops },
    };
  }

  return {
    configured,
    origin,
    namespace,
    record,
    flush,
    close,
    stats,
  };
}

export type LogmothTracer = ReturnType<typeof createLogmothTracer>;

let sharedTracer: LogmothTracer | null = null;

export function getLogmothTracer(): LogmothTracer {
  if (!sharedTracer || !sharedTracer.configured) {
    sharedTracer = createLogmothTracer();
  }
  return sharedTracer;
}

export function isLogmothConfigured(): boolean {
  return getLogmothTracer().configured;
}

export function recordTrace(input: TraceInput): RecordTraceResult {
  try {
    return getLogmothTracer().record(input);
  } catch {
    return { requestId: '', idempotencyKey: '', queued: false, reason: 'internal_error' };
  }
}

export async function flushLogmoth(): Promise<BatchReceipt[]> {
  try {
    if (!sharedTracer) return [];
    return await sharedTracer.flush();
  } catch {
    return [];
  }
}

export async function closeLogmoth(): Promise<BatchReceipt[]> {
  try {
    if (!sharedTracer) return [];
    return await sharedTracer.close();
  } catch {
    return [];
  }
}

export type QueryTraceOptions = {
  origin: string;
  readKey: string;
  requestId: string;
  ingestKey?: string;
  transport?: typeof fetch;
  timeoutMs?: number;
  namespace?: string;
};

export type QueryTraceResult = {
  ok: boolean;
  status: number | null;
  events: unknown[];
  reason?: string;
};

export async function queryTracesByRequestId(opts: QueryTraceOptions): Promise<QueryTraceResult> {
  const origin = validateLogmothOrigin(opts.origin);
  if (!origin) return { ok: false, status: null, events: [], reason: 'invalid_origin' };
  if (!isNonEmptyString(opts.readKey)) return { ok: false, status: null, events: [], reason: 'missing_read_key' };
  if (!isNonEmptyString(opts.requestId)) return { ok: false, status: null, events: [], reason: 'missing_request_id' };
  const readKey = opts.readKey.trim();
  const globals = globalThis as unknown as {
    process?: { env?: Record<string, string | undefined> };
    Deno?: { env?: { get: (name: string) => string | undefined } };
  };
  const envIngestKey =
    globals.process?.env?.LOGMOTH_INGEST_KEY ?? globals.Deno?.env?.get('LOGMOTH_INGEST_KEY');
  const knownIngestKey =
    (isNonEmptyString(opts.ingestKey) ? opts.ingestKey.trim() : '') ||
    (isNonEmptyString(envIngestKey) ? envIngestKey.trim() : '');
  if (knownIngestKey && readKey === knownIngestKey) {
    return { ok: false, status: null, events: [], reason: 'read_key_must_differ_from_ingest_key' };
  }
  const namespace = isNonEmptyString(opts.namespace) ? opts.namespace : LOGMOTH_NAMESPACE;
  const endpoint = `${origin}${namespace === LOGMOTH_NAMESPACE ? LOGMOTH_QUERY_PATH : `/v1/ns/${namespace}/query`}`;
  const transport = opts.transport ?? fetch;
  const timeoutMs = opts.timeoutMs ?? 10000;
  const body = JSON.stringify({
    where: [{ attr: 'request_id', eq: opts.requestId }],
    include: { attrs: '*', payloads: ['trace'] },
    page_size: 5,
  });
  try {
    const res = await transport(endpoint, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${readKey}`,
        'Content-Type': 'application/json',
      },
      body,
      redirect: 'manual',
      signal: AbortSignal.timeout(timeoutMs),
    });
    if (res.status !== 200) {
      try {
        await res.body?.cancel();
      } catch {
        // ignore body cancel errors
      }
      const reason = res.status >= 300 && res.status < 400 ? 'redirect_refused' : `http_${res.status}`;
      return { ok: false, status: res.status, events: [], reason };
    }
    let data: unknown;
    try {
      data = await res.json();
    } catch {
      return { ok: false, status: 200, events: [], reason: 'unreadable_response' };
    }
    const events =
      data && typeof data === 'object' && Array.isArray((data as { events?: unknown }).events)
        ? ((data as { events: unknown[] }).events)
        : null;
    if (!events) return { ok: false, status: 200, events: [], reason: 'malformed_response' };
    return { ok: true, status: 200, events };
  } catch (err) {
    const name = err && typeof err === 'object' && 'name' in err ? String((err as { name?: unknown }).name) : '';
    const reason = name === 'TimeoutError' || name === 'AbortError' ? 'timeout' : 'transport_error';
    return { ok: false, status: null, events: [], reason };
  }
}

export type TraceExpectation = {
  requestId: string;
  eventId: string;
  sample: string;
  prompt?: string;
  response?: string;
};

export function verifyTraceQuery(
  events: unknown,
  expectation: TraceExpectation,
): { verified: boolean; reason: string } {
  if (!Array.isArray(events)) return { verified: false, reason: 'malformed_events' };
  const match = events.find(
    (event): event is Record<string, unknown> =>
      Boolean(event) &&
      typeof event === 'object' &&
      (event as { event_id?: unknown }).event_id === expectation.eventId,
  );
  if (!match) return { verified: false, reason: 'event_id_mismatch' };
  const attrs = match.attrs as Record<string, unknown> | undefined;
  if (!attrs || attrs.request_id !== expectation.requestId) {
    return { verified: false, reason: 'request_id_mismatch' };
  }
  const payloads = match.payloads as Record<string, unknown> | undefined;
  const trace = payloads?.trace;
  if (!trace || typeof trace !== 'object' || (trace as Record<string, unknown>).sample !== expectation.sample) {
    return { verified: false, reason: 'payload_mismatch' };
  }
  if (expectation.prompt !== undefined || expectation.response !== undefined) {
    const content = (trace as Record<string, unknown>).content as Record<string, unknown> | undefined;
    if (
      !content ||
      typeof content !== 'object' ||
      content.prompt !== expectation.prompt ||
      content.response !== expectation.response
    ) {
      return { verified: false, reason: 'content_mismatch' };
    }
  }
  return { verified: true, reason: 'verified' };
}


export async function handleHealth(req: Request, deps: HealthDeps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'GET') {
    return new Response(JSON.stringify({ error: 'method_not_allowed' }), {
      status: 405,
      headers: { ...cors, 'Content-Type': 'application/json' },
    });
  }
  const startedAt = Date.now();
  const report = await buildHealthReport(deps);
  recordTrace({
    operation: 'health_check',
    status: report.status,
    durationMs: Math.max(0, Date.now() - startedAt),
    trace: {
      summary: `health_${report.status}`,
      steps: ['ping_db', 'ping_realtime', 'ping_storage'],
      checks: report.checks,
    },
  });
  return new Response(JSON.stringify(report), {
    status: report.status === 'healthy' ? 200 : 503,
    headers: { ...cors, 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
  });
}

/** Probes the three platform endpoints with the function's own credentials. */
export function httpHealthDeps(
  baseUrl: string,
  apiKey: string,
  fetchImpl: typeof fetch = fetch,
): HealthDeps {
  const probe = async (path: string): Promise<boolean> => {
    const response = await fetchImpl(`${baseUrl}${path}`, {
      headers: { apikey: apiKey, Authorization: `Bearer ${apiKey}` },
    });
    return response.status < 500;
  };
  return {
    pingDb: () => probe('/rest/v1/'),
    pingRealtime: () => probe('/realtime/v1/'),
    pingStorage: () => probe('/storage/v1/bucket'),
  };
}

if (import.meta.main) {
  const baseUrl = Deno.env.get('SUPABASE_URL') ?? '';
  const apiKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
  Deno.serve((req: Request) => handleHealth(req, httpHealthDeps(baseUrl, apiKey)));
}
