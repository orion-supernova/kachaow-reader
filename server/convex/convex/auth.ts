/**
 * Convex Auth: optional accounts for friends (and, later, Pro cloud sync).
 *
 * Sign in with Apple and Google, both native: the app gets a signed ID
 * token from the platform's own sheet and calls `auth:signIn` with
 * `{provider: 'apple' | 'google', params: {idToken, nonce?, name?}}`. The
 * token is verified here (lib/social/idTokens.ts) and the account keyed on
 * its `sub`. The answer is a Convex Auth session: a short-lived JWT and a
 * refresh token the app keeps in the Keychain / Keystore and exchanges via
 * `auth:signIn({refreshToken})`.
 *
 * A second provider is linked to the same user with
 * `social/account:linkProvider` while signed in (never by email: Apple's
 * relay addresses would make that meaningless, and we store no email).
 */
import { ConvexCredentials } from '@convex-dev/auth/providers/ConvexCredentials';
import { convexAuth, createAccount, retrieveAccount } from '@convex-dev/auth/server';
import { ConvexError } from 'convex/values';

import { internal } from './_generated/api';
import type { DataModel, Id } from './_generated/dataModel';
import type { MutationCtx } from './_generated/server';
import { IdTokenError, verifyIdToken, type Provider } from './lib/social/idTokens';
import { cleanDisplayName, newInviteCode } from './social/helpers';

const DAY = 24 * 60 * 60 * 1000;

function nativeProvider(provider: Provider) {
  return ConvexCredentials<DataModel>({
    id: provider,
    authorize: async (credentials, ctx) => {
      const idToken = typeof credentials.idToken === 'string' ? credentials.idToken : '';
      const nonce = typeof credentials.nonce === 'string' ? credentials.nonce : undefined;
      let identity;
      try {
        identity = await verifyIdToken(provider, idToken, nonce);
      } catch (e) {
        const code = e instanceof IdTokenError ? e.code : 'invalid_token';
        throw new ConvexError({ code });
      }
      // Apple shares the name only on the first authorization, outside the
      // token, so the app forwards it; Google puts it in the token.
      const given = typeof credentials.name === 'string' ? cleanDisplayName(credentials.name) : '';
      const name = (given || identity.name || '').slice(0, 40) || undefined;

      try {
        const { user } = await retrieveAccount<DataModel>(ctx, {
          provider,
          account: { id: identity.subject },
        });
        return { userId: user._id };
      } catch {
        // No account yet: create one below.
      }
      // New accounts are rate-limited per device (the app sends its install
      // id) and server-wide; returning people above never are.
      const deviceId = typeof credentials.deviceId === 'string' ? credentials.deviceId : undefined;
      await ctx.runMutation(internal.social.limits.signUp, { deviceId });
      const { user } = await createAccount<DataModel>(ctx, {
        provider,
        account: { id: identity.subject },
        profile: { name } as never,
        shouldLinkViaEmail: false,
        shouldLinkViaPhone: false,
      });
      return { userId: user._id };
    },
  });
}

export const { auth, signIn, signOut, store, isAuthenticated } = convexAuth({
  providers: [nativeProvider('apple'), nativeProvider('google')],
  session: {
    // Stay signed in for a year of use; a quiet quarter signs you out.
    totalDurationMs: 365 * DAY,
    inactiveDurationMs: 90 * DAY,
  },
  jwt: { durationMs: 60 * 60 * 1000 },
  callbacks: {
    async createOrUpdateUser(ctx, args) {
      if (args.existingUserId) return args.existingUserId;
      // The callback is typed against a generic data model.
      const db = (ctx as unknown as MutationCtx).db;
      const name = typeof args.profile.name === 'string' ? args.profile.name : undefined;
      return (await db.insert('users', {
        // Only a prefill: the person confirms or edits it at profile setup.
        name,
        createdAt: Date.now(),
        inviteCode: newInviteCode(),
      })) as Id<'users'> as never;
    },
    async beforeSessionCreation(ctx, { userId }) {
      const user = await (ctx as unknown as MutationCtx).db.get(userId as Id<'users'>);
      // An account being deleted can't sign in again until it is gone.
      if (!user || user.deletedAt !== undefined) throw new ConvexError({ code: 'account_deleted' });
    },
  },
});
