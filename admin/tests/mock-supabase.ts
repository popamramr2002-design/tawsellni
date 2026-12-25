import { vi } from 'vitest';

/**
 * A chainable stand-in for the Supabase client.
 *
 * Every builder method returns itself and records what the page asked for, and
 * the object is thenable so `await sb.from(...)...` resolves the fixture. Basic
 * `eq` / `in` / `or` / `not` / `range` filtering is applied to array fixtures so
 * search and pagination tests exercise real behaviour rather than a static list.
 */

export type MockError = { message: string } | null;

export type TableResult = {
  data?: unknown;
  error?: MockError;
  count?: number;
};

export type QueryRecord = {
  table: string;
  action: 'select' | 'insert' | 'update' | 'upsert' | 'delete';
  payload: unknown;
  columns: string;
  filters: { kind: string; column: string; value: unknown }[];
  range: [number, number] | null;
  single: boolean;
};

export type TableHandler = (record: QueryRecord) => TableResult;

export type MockConfig = {
  tables?: Record<string, TableResult | TableHandler>;
  rpc?: Record<string, unknown>;
};

export type Recorded = QueryRecord & { order?: { column: string; ascending: boolean } | null };

const empty = (): TableResult => ({ data: [], error: null });

const rowsOf = (result: TableResult): Record<string, unknown>[] =>
  Array.isArray(result.data) ? (result.data as Record<string, unknown>[]) : [];

const applyFilters = (rows: Record<string, unknown>[], record: QueryRecord): Record<string, unknown>[] =>
  rows.filter((row) =>
    record.filters.every((filter) => {
      const value = row[filter.column];
      switch (filter.kind) {
        case 'eq':
          return String(value ?? '') === String(filter.value ?? '');
        case 'neq':
          return String(value ?? '') !== String(filter.value ?? '');
        case 'in':
          return (filter.value as unknown[]).map(String).includes(String(value ?? ''));
        case 'gte':
          return value != null && new Date(String(value)).getTime() >= new Date(String(filter.value)).getTime();
        case 'lte':
          return value != null && new Date(String(value)).getTime() <= new Date(String(filter.value)).getTime();
        case 'notNull':
          return value != null;
        case 'or': {
          const term = String(filter.value);
          return term.split(',').some((part) => {
            const [column, op, raw] = part.split('.');
            const needle = (raw ?? '').replace(/%/g, '').toLowerCase();
            if (!column) return false;
            if (op !== 'ilike' && op !== 'like') return false;
            return String(row[column] ?? '').toLowerCase().includes(needle);
          });
        }
        default:
          return true;
      }
    }),
  );

export function createSupabaseMock(config: MockConfig = {}) {
  const tables = config.tables ?? {};
  const calls: Recorded[] = [];

  const resolve = (record: QueryRecord): TableResult => {
    const entry = tables[record.table];
    if (typeof entry === 'function') return entry(record);
    if (entry) {
      if (Array.isArray(entry.data)) {
        const filtered = applyFilters(entry.data as Record<string, unknown>[], record);
        return { ...entry, data: filtered, count: entry.count ?? filtered.length };
      }
      return entry;
    }
    return empty();
  };

  const build = (table: string, action: QueryRecord['action'], payload: unknown = null) => {
    const record: QueryRecord & { order?: { column: string; ascending: boolean } | null } = {
      table,
      action,
      payload,
      columns: '',
      filters: [],
      range: null,
      single: false,
      order: null,
    };
    calls.push(record);

    /**
     * PostgREST answers a write with the rows it touched when the request asks
     * for representation (`.select()` after the write), and with no rows at all
     * when the filters matched nothing. That difference is the whole point of
     * the panel's refusal rule, so the fake has to model it: a fixture that only
     * ever answers with a bare result object cannot express "the policy refused
     * this row", and a test built on it would pass a write that never happened.
     */
    const touchedRows = (result: TableResult): TableResult => {
      if (record.action === 'select' || record.columns === '' || result.error) return result;
      const rows = rowsOf(result);
      if (rows.length > 0) return result;
      const payload = record.payload;
      if (payload && typeof payload === 'object') {
        return { ...result, data: Array.isArray(payload) ? payload : [payload] };
      }
      return { ...result, data: [] };
    };

    const finalise = (): TableResult => {
      let result = touchedRows(resolve(record));
      if (record.order && Array.isArray(result.data)) {
        const { column, ascending } = record.order;
        const sorted = [...(result.data as Record<string, unknown>[])].sort((a, b) => {
          const left = a[column];
          const right = b[column];
          if (left === right) return 0;
          return (left ?? '') > (right ?? '') ? (ascending ? 1 : -1) : ascending ? -1 : 1;
        });
        result = { ...result, data: sorted };
      }
      if (record.single) {
        const rows = rowsOf(result);
        if (rows.length > 0) return { ...result, data: rows[0] };
        if (Array.isArray(result.data)) return { ...result, data: null };
        return result;
      }
      if (record.range && Array.isArray(result.data)) {
        const [from, to] = record.range;
        return { ...result, data: (result.data as unknown[]).slice(from, to + 1) };
      }
      return result;
    };

    const builder: Record<string, unknown> = {
      select: vi.fn((columns?: string) => {
        record.columns = columns ?? '*';
        return builder;
      }),
      insert: vi.fn((values: unknown) => {
        record.action = 'insert';
        record.payload = values;
        return builder;
      }),
      update: vi.fn((values: unknown) => {
        record.action = 'update';
        record.payload = values;
        return builder;
      }),
      upsert: vi.fn((values: unknown) => {
        record.action = 'upsert';
        record.payload = values;
        return builder;
      }),
      delete: vi.fn(() => {
        record.action = 'delete';
        return builder;
      }),
      eq: vi.fn((column: string, value: unknown) => {
        record.filters.push({ kind: 'eq', column, value });
        return builder;
      }),
      neq: vi.fn((column: string, value: unknown) => {
        record.filters.push({ kind: 'neq', column, value });
        return builder;
      }),
      in: vi.fn((column: string, value: unknown[]) => {
        record.filters.push({ kind: 'in', column, value });
        return builder;
      }),
      gte: vi.fn((column: string, value: unknown) => {
        record.filters.push({ kind: 'gte', column, value });
        return builder;
      }),
      lte: vi.fn((column: string, value: unknown) => {
        record.filters.push({ kind: 'lte', column, value });
        return builder;
      }),
      not: vi.fn((column: string, _operator: string, value: unknown) => {
        if (value === null) record.filters.push({ kind: 'notNull', column, value });
        return builder;
      }),
      or: vi.fn((expression: string) => {
        record.filters.push({ kind: 'or', column: '', value: expression });
        return builder;
      }),
      order: vi.fn((column: string, options?: { ascending?: boolean }) => {
        record.order = { column, ascending: options?.ascending ?? true };
        return builder;
      }),
      limit: vi.fn(() => builder),
      range: vi.fn((from: number, to: number) => {
        record.range = [from, to];
        return builder;
      }),
      maybeSingle: vi.fn(() => {
        record.single = true;
        return Promise.resolve(finalise());
      }),
      single: vi.fn(() => {
        record.single = true;
        return Promise.resolve(finalise());
      }),
      then: (onFulfilled: (value: TableResult) => unknown, onRejected?: (reason: unknown) => unknown) =>
        Promise.resolve(finalise()).then(onFulfilled, onRejected),
    };

    return builder;
  };

  const channel = {
    on: vi.fn(() => channel),
    subscribe: vi.fn(() => channel),
    unsubscribe: vi.fn(),
  };

  const client = {
    from: vi.fn((table: string) => build(table, 'select')),
    rpc: vi.fn((name: string) => ({
      then: (onFulfilled: (value: TableResult) => unknown, onRejected?: (reason: unknown) => unknown) =>
        Promise.resolve({ data: config.rpc?.[name] ?? null, error: null }).then(onFulfilled, onRejected),
    })),
    auth: {
      getUser: vi.fn(async () => ({ data: { user: { id: 'admin-1' } }, error: null })),
      getSession: vi.fn(async () => ({ data: { session: { user: { id: 'admin-1' } } }, error: null })),
      signOut: vi.fn(async () => ({ error: null })),
    },
    channel: vi.fn(() => channel),
    removeChannel: vi.fn(async () => 'ok'),
    storage: {
      from: vi.fn(() => ({
        upload: vi.fn(async () => ({ data: { path: 'x.png' }, error: null })),
        getPublicUrl: vi.fn(() => ({ data: { publicUrl: 'https://example.supabase.co/storage/v1/object/public/b/x.png' } })),
        remove: vi.fn(async () => ({ data: null, error: null })),
      })),
    },
  };

  return { client, calls, channel };
}

/** Wires a mock into `vi.mock('@/lib/supabase')`. */
export const mockSupabaseModule = (mock: ReturnType<typeof createSupabaseMock>) => ({
  getSupabase: () => mock.client,
  isConfigured: () => true,
});

export const lastCall = (calls: Recorded[], table: string, action: Recorded['action']): Recorded | undefined =>
  [...calls].reverse().find((call) => call.table === table && call.action === action);
