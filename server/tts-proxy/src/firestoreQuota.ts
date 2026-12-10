import type { Firestore } from 'firebase-admin/firestore';

import {
  decide,
  QuotaDecision,
  QuotaLimits,
  QuotaSnapshot,
  QuotaStore,
  refunded,
  snapshotOf,
  UsageDoc,
} from './quota';

/**
 * Usage counters in Firestore: one document per RevenueCat customer at
 * `ttsUsage/{appUserId}`, updated in a transaction so parallel requests
 * (the app prefetches the next sentences) can't overspend.
 */
export class FirestoreQuotaStore implements QuotaStore {
  constructor(
    private readonly db: Firestore,
    private readonly collection = 'ttsUsage',
  ) {}

  private ref(appUserId: string) {
    // Document ids can't contain '/'; RevenueCat ids may in theory.
    return this.db
      .collection(this.collection)
      .doc(encodeURIComponent(appUserId));
  }

  async reserve(
    appUserId: string,
    chars: number,
    limits: QuotaLimits,
    nowMs: number,
  ): Promise<QuotaDecision> {
    const ref = this.ref(appUserId);
    return this.db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const doc = snap.exists ? (snap.data() as UsageDoc) : undefined;
      const decision = decide(doc, chars, limits, nowMs);
      if (decision.ok) {
        tx.set(ref, { ...decision.next, updatedAt: new Date(nowMs) });
      }
      return decision;
    });
  }

  async refund(appUserId: string, chars: number, nowMs: number): Promise<void> {
    const ref = this.ref(appUserId);
    await this.db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const doc = snap.exists ? (snap.data() as UsageDoc) : undefined;
      const next = refunded(doc, chars, nowMs);
      if (next && next !== doc) {
        tx.set(ref, { ...next, updatedAt: new Date(nowMs) });
      }
    });
  }

  async snapshot(
    appUserId: string,
    limits: QuotaLimits,
    nowMs: number,
  ): Promise<QuotaSnapshot> {
    const snap = await this.ref(appUserId).get();
    return snapshotOf(
      snap.exists ? (snap.data() as UsageDoc) : undefined,
      limits,
      nowMs,
    );
  }
}
