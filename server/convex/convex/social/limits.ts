/**
 * Rate limits that run outside a signed-in mutation: account creation is
 * decided inside Convex Auth's sign-in action, which calls [signUp] before
 * it creates a user (its own transaction: a sign-in that fails later still
 * counts). Over the limit it throws `rate_limited` with `retryAfterMs`.
 */
import { v } from 'convex/values';

import { internalMutation } from '../_generated/server';
import { deviceKey, hit, LIMITS } from './helpers';

export const signUp = internalMutation({
  args: { deviceId: v.optional(v.string()) },
  handler: async (ctx, { deviceId }) => {
    const now = Date.now();
    await hit(ctx, 'signUp:global', LIMITS.signUpGlobal, now);
    const device = deviceKey(deviceId);
    if (device) await hit(ctx, `signUp:device:${device}`, LIMITS.signUpDevice, now);
    return null;
  },
});
