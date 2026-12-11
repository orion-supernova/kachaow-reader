/** Device records for the soft device limit (rules in lib/tts/devices.ts). */
import { v } from 'convex/values';

import type { Doc } from '../_generated/dataModel';
import { internalMutation, internalQuery, type MutationCtx, type QueryCtx } from '../_generated/server';
import {
  activeDevices,
  decideRemove,
  decideTouch,
  pruneAtOf,
  type DeviceRow,
} from '../lib/tts/devices';

async function rowsOf(ctx: QueryCtx, purchaseKey: string) {
  // Bounded: rows are pruned 30 days after last use, and a purchase sees few devices.
  return ctx.db
    .query('proDevices')
    .withIndex('by_purchaseKey_deviceHash', (q) => q.eq('purchaseKey', purchaseKey))
    .take(200);
}

function toRow(d: Doc<'proDevices'>): DeviceRow {
  return {
    deviceHash: d.deviceHash,
    name: d.name,
    status: d.status,
    firstSeenAt: d.firstSeenAt,
    lastSeenAt: d.lastSeenAt,
    removedAt: d.removedAt,
  };
}

async function write(ctx: MutationCtx, purchaseKey: string, docs: Doc<'proDevices'>[], row: DeviceRow) {
  const fields = { ...row, pruneAt: pruneAtOf(row) };
  const existing = docs.find((d) => d.deviceHash === row.deviceHash);
  if (existing) await ctx.db.patch(existing._id, fields);
  else await ctx.db.insert('proDevices', { purchaseKey, ...fields });
}

/** A request from one device: admit, refresh or refuse (see decideTouch). */
export const touch = internalMutation({
  args: { purchaseKey: v.string(), deviceHash: v.string(), name: v.string(), max: v.number(), nowMs: v.number() },
  handler: async (ctx, { purchaseKey, deviceHash, name, max, nowMs }) => {
    const docs = await rowsOf(ctx, purchaseKey);
    const d = decideTouch(docs.map(toRow), deviceHash, name, { max }, nowMs);
    if (d.write) await write(ctx, purchaseKey, docs, d.write);
    return d.result;
  },
});

export const list = internalQuery({
  args: { purchaseKey: v.string(), currentHash: v.optional(v.string()), nowMs: v.number() },
  handler: async (ctx, { purchaseKey, currentHash, nowMs }) => {
    const docs = await rowsOf(ctx, purchaseKey);
    return activeDevices(docs.map(toRow), currentHash, nowMs);
  },
});

/** Only an active device of the same purchase may remove one. */
export const remove = internalMutation({
  args: { purchaseKey: v.string(), requesterHash: v.string(), targetHash: v.string(), nowMs: v.number() },
  handler: async (ctx, { purchaseKey, requesterHash, targetHash, nowMs }) => {
    const docs = await rowsOf(ctx, purchaseKey);
    const d = decideRemove(docs.map(toRow), requesterHash, targetHash, nowMs);
    if (d.write) await write(ctx, purchaseKey, docs, d.write);
    return d.result;
  },
});
