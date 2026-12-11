/**
 * Soft device limit for server-side Pro features (Studio Voices today).
 *
 * The app sends a random install id (kept in the Keychain / Keystore) and a
 * short model name. The server never stores the raw id: it keeps
 * sha256(purchase key + id), which doubles as the handle other devices use
 * to remove it. A purchase may have [DeviceLimits.max] devices active in the
 * last [DeviceLimits.activeWindowMs]; another device is refused with the
 * list, and only one of the active devices may remove a device.
 *
 * The rules are pure ([decideTouch], [decideRemove]); stores persist rows
 * atomically (Convex mutations in production, a Map in tests).
 */

const MINUTE = 60 * 1000;
const DAY = 24 * 60 * MINUTE;

export const DEVICE_ID_HEADER = 'X-Device-Id';
export const DEVICE_NAME_HEADER = 'X-Device-Name';

/** Devices quiet this long no longer count (and are pruned). */
export const DEVICE_ACTIVE_WINDOW_MS = 30 * DAY;
/** A removed device can't rejoin the same purchase for this long. */
export const DEVICE_REMOVED_HOLD_MS = 30 * DAY;
/** `lastSeenAt` is refreshed at most this often (saves a write per sentence). */
export const DEVICE_TOUCH_EVERY_MS = 10 * MINUTE;
/** Window for the "many devices" abuse signal. */
export const DEVICE_BURST_WINDOW_MS = DAY;

export interface DeviceLimits {
  max: number;
  activeWindowMs?: number;
}

export type DeviceStatus = 'active' | 'removed' | 'rejected';

/** One device of one purchase (Convex table `proDevices`). */
export interface DeviceRow {
  deviceHash: string;
  name: string;
  status: DeviceStatus;
  firstSeenAt: number;
  lastSeenAt: number;
  removedAt?: number;
}

/** What other devices see: never the raw install id. */
export interface DeviceInfo {
  id: string;
  name: string;
  lastSeenAt: number;
  current: boolean;
}

/** When a row may be deleted (the nightly sweep's index). */
export function pruneAtOf(row: Pick<DeviceRow, 'lastSeenAt' | 'removedAt'>): number {
  return Math.max(row.lastSeenAt + DEVICE_ACTIVE_WINDOW_MS, (row.removedAt ?? 0) + DEVICE_REMOVED_HOLD_MS);
}

/** Install ids we accept: 8–128 visible ASCII characters. */
export function isPlausibleDeviceId(id: string | undefined): id is string {
  return !!id && id.length >= 8 && id.length <= 128 && /^[\x21-\x7e]+$/.test(id);
}

/** A short printable model name ("iPhone15,2", "Pixel 8"), at most 40 chars. */
export function cleanDeviceName(name: string | undefined): string {
  const clean = (name ?? '').replace(/[\u0000-\u001f\u007f]/g, '').replace(/\s+/g, ' ').trim();
  return [...clean].slice(0, 40).join('') || 'Device';
}

/** sha256(purchase key + install id), hex, 32 chars. */
export async function deviceHashOf(purchaseKey: string, deviceId: string): Promise<string> {
  const data = new TextEncoder().encode(`${purchaseKey}\u0000${deviceId}`);
  const digest = await crypto.subtle.digest('SHA-256', data);
  return [...new Uint8Array(digest)]
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('')
    .slice(0, 32);
}

function isActive(row: DeviceRow, nowMs: number, windowMs: number): boolean {
  return row.status === 'active' && row.lastSeenAt > nowMs - windowMs;
}

/** The purchase's active devices, most recent first. */
export function activeDevices(
  rows: readonly DeviceRow[],
  currentHash: string | undefined,
  nowMs: number,
  windowMs = DEVICE_ACTIVE_WINDOW_MS,
): DeviceInfo[] {
  return rows
    .filter((r) => isActive(r, nowMs, windowMs))
    .sort((a, b) => b.lastSeenAt - a.lastSeenAt)
    .map((r) => ({ id: r.deviceHash, name: r.name, lastSeenAt: r.lastSeenAt, current: r.deviceHash === currentHash }));
}

export type TouchResult =
  | { ok: true; distinct24h: number }
  | { ok: false; reason: 'device_limit'; devices: DeviceInfo[]; max: number; distinct24h: number }
  | { ok: false; reason: 'device_removed'; retryAt: number; distinct24h: number };

/** What a store should write for one touch. `undefined` row: no write. */
export interface TouchDecision {
  result: TouchResult;
  write?: DeviceRow;
}

/**
 * A request from device [hash] of a purchase whose rows are [rows]. Known
 * active devices pass (refreshing `lastSeenAt` now and then); a new device
 * joins while there is room; otherwise it is refused, and remembered as
 * `rejected` so the abuse signal sees it.
 */
export function decideTouch(
  rows: readonly DeviceRow[],
  hash: string,
  name: string,
  limits: DeviceLimits,
  nowMs: number,
): TouchDecision {
  const windowMs = limits.activeWindowMs ?? DEVICE_ACTIVE_WINDOW_MS;
  const existing = rows.find((r) => r.deviceHash === hash);
  const others = rows.filter((r) => r.deviceHash !== hash);
  const burst = (self: boolean) =>
    others.filter((r) => r.lastSeenAt > nowMs - DEVICE_BURST_WINDOW_MS).length + (self ? 1 : 0);

  if (existing && isActive(existing, nowMs, windowMs)) {
    const stale = nowMs - existing.lastSeenAt >= DEVICE_TOUCH_EVERY_MS || existing.name !== name;
    return {
      result: { ok: true, distinct24h: burst(true) },
      write: stale ? { ...existing, name, lastSeenAt: nowMs } : undefined,
    };
  }

  if (existing?.status === 'removed' && existing.removedAt !== undefined) {
    const retryAt = existing.removedAt + DEVICE_REMOVED_HOLD_MS;
    if (nowMs < retryAt) {
      return { result: { ok: false, reason: 'device_removed', retryAt, distinct24h: burst(existing.lastSeenAt > nowMs - DEVICE_BURST_WINDOW_MS) } };
    }
  }

  const active = others.filter((r) => isActive(r, nowMs, windowMs));
  if (active.length >= limits.max) {
    const refreshed = !existing || nowMs - existing.lastSeenAt >= DEVICE_TOUCH_EVERY_MS || existing.status !== 'rejected';
    return {
      result: {
        ok: false,
        reason: 'device_limit',
        devices: activeDevices(rows, hash, nowMs, windowMs),
        max: limits.max,
        distinct24h: burst(true),
      },
      write: refreshed
        ? { deviceHash: hash, name, status: 'rejected', firstSeenAt: existing?.firstSeenAt ?? nowMs, lastSeenAt: nowMs }
        : undefined,
    };
  }

  return {
    result: { ok: true, distinct24h: burst(true) },
    write: { deviceHash: hash, name, status: 'active', firstSeenAt: nowMs, lastSeenAt: nowMs },
  };
}

export type RemoveResult = 'removed' | 'not_allowed' | 'not_found';

/**
 * Device [requesterHash] removes [targetHash]. Allowed only when the
 * requester is itself an active device of the same purchase (a device that
 * was refused can see the list but not change it).
 */
export function decideRemove(
  rows: readonly DeviceRow[],
  requesterHash: string,
  targetHash: string,
  nowMs: number,
  windowMs = DEVICE_ACTIVE_WINDOW_MS,
): { result: RemoveResult; write?: DeviceRow } {
  const requester = rows.find((r) => r.deviceHash === requesterHash);
  if (!requester || !isActive(requester, nowMs, windowMs)) return { result: 'not_allowed' };
  const target = rows.find((r) => r.deviceHash === targetHash);
  if (!target || target.status === 'removed') return { result: 'not_found' };
  return { result: 'removed', write: { ...target, status: 'removed', removedAt: nowMs } };
}

/** Persistence of device rows, atomic per call. */
export interface DeviceStore {
  touch(key: string, hash: string, name: string, limits: DeviceLimits, nowMs: number): Promise<TouchResult>;
  list(key: string, currentHash: string | undefined, nowMs: number): Promise<DeviceInfo[]>;
  remove(key: string, requesterHash: string, targetHash: string, nowMs: number): Promise<RemoveResult>;
}

/** In-memory store (tests). */
export class MemoryDeviceStore implements DeviceStore {
  readonly rows = new Map<string, DeviceRow[]>();

  private of(key: string): DeviceRow[] {
    return this.rows.get(key) ?? [];
  }

  private put(key: string, row: DeviceRow) {
    const rows = this.of(key).filter((r) => r.deviceHash !== row.deviceHash);
    this.rows.set(key, [...rows, row]);
  }

  async touch(key: string, hash: string, name: string, limits: DeviceLimits, nowMs: number) {
    const d = decideTouch(this.of(key), hash, name, limits, nowMs);
    if (d.write) this.put(key, d.write);
    return d.result;
  }

  async list(key: string, currentHash: string | undefined, nowMs: number) {
    return activeDevices(this.of(key), currentHash, nowMs);
  }

  async remove(key: string, requesterHash: string, targetHash: string, nowMs: number) {
    const d = decideRemove(this.of(key), requesterHash, targetHash, nowMs);
    if (d.write) this.put(key, d.write);
    return d.result;
  }
}
