/* eslint-disable */
/**
 * Generated `api` utility.
 *
 * THIS CODE IS AUTOMATICALLY GENERATED.
 *
 * To regenerate, run `npx convex dev`.
 * @module
 */

import type * as ask_routes from "../ask/routes.js";
import type * as auth from "../auth.js";
import type * as cloud_asks from "../cloud/asks.js";
import type * as clubs_clubs from "../clubs/clubs.js";
import type * as clubs_http from "../clubs/http.js";
import type * as clubs_posts from "../clubs/posts.js";
import type * as clubs_shared from "../clubs/shared.js";
import type * as crons from "../crons.js";
import type * as http from "../http.js";
import type * as lib_ask_handlers from "../lib/ask/handlers.js";
import type * as lib_ask_providers from "../lib/ask/providers.js";
import type * as lib_cloud_asks from "../lib/cloud/asks.js";
import type * as lib_cloud_plans from "../lib/cloud/plans.js";
import type * as lib_clubs_spoilers from "../lib/clubs/spoilers.js";
import type * as lib_clubs_text from "../lib/clubs/text.js";
import type * as lib_reports_validate from "../lib/reports/validate.js";
import type * as lib_social_idTokens from "../lib/social/idTokens.js";
import type * as lib_social_username from "../lib/social/username.js";
import type * as lib_social_wordlists from "../lib/social/wordlists.js";
import type * as lib_tts_alerts from "../lib/tts/alerts.js";
import type * as lib_tts_devices from "../lib/tts/devices.js";
import type * as lib_tts_elevenlabs from "../lib/tts/elevenlabs.js";
import type * as lib_tts_entitlement from "../lib/tts/entitlement.js";
import type * as lib_tts_handlers from "../lib/tts/handlers.js";
import type * as lib_tts_quota from "../lib/tts/quota.js";
import type * as lib_tts_tiers from "../lib/tts/tiers.js";
import type * as lib_tts_types from "../lib/tts/types.js";
import type * as maintenance from "../maintenance.js";
import type * as reports_http from "../reports/http.js";
import type * as reports_reports from "../reports/reports.js";
import type * as social_account from "../social/account.js";
import type * as social_activity from "../social/activity.js";
import type * as social_friends from "../social/friends.js";
import type * as social_helpers from "../social/helpers.js";
import type * as social_http from "../social/http.js";
import type * as social_limits from "../social/limits.js";
import type * as social_profile from "../social/profile.js";
import type * as tts_alerts from "../tts/alerts.js";
import type * as tts_devices from "../tts/devices.js";
import type * as tts_entitlementCache from "../tts/entitlementCache.js";
import type * as tts_routes from "../tts/routes.js";
import type * as tts_usage from "../tts/usage.js";

import type {
  ApiFromModules,
  FilterApi,
  FunctionReference,
} from "convex/server";

declare const fullApi: ApiFromModules<{
  "ask/routes": typeof ask_routes;
  auth: typeof auth;
  "cloud/asks": typeof cloud_asks;
  "clubs/clubs": typeof clubs_clubs;
  "clubs/http": typeof clubs_http;
  "clubs/posts": typeof clubs_posts;
  "clubs/shared": typeof clubs_shared;
  crons: typeof crons;
  http: typeof http;
  "lib/ask/handlers": typeof lib_ask_handlers;
  "lib/ask/providers": typeof lib_ask_providers;
  "lib/cloud/asks": typeof lib_cloud_asks;
  "lib/cloud/plans": typeof lib_cloud_plans;
  "lib/clubs/spoilers": typeof lib_clubs_spoilers;
  "lib/clubs/text": typeof lib_clubs_text;
  "lib/reports/validate": typeof lib_reports_validate;
  "lib/social/idTokens": typeof lib_social_idTokens;
  "lib/social/username": typeof lib_social_username;
  "lib/social/wordlists": typeof lib_social_wordlists;
  "lib/tts/alerts": typeof lib_tts_alerts;
  "lib/tts/devices": typeof lib_tts_devices;
  "lib/tts/elevenlabs": typeof lib_tts_elevenlabs;
  "lib/tts/entitlement": typeof lib_tts_entitlement;
  "lib/tts/handlers": typeof lib_tts_handlers;
  "lib/tts/quota": typeof lib_tts_quota;
  "lib/tts/tiers": typeof lib_tts_tiers;
  "lib/tts/types": typeof lib_tts_types;
  maintenance: typeof maintenance;
  "reports/http": typeof reports_http;
  "reports/reports": typeof reports_reports;
  "social/account": typeof social_account;
  "social/activity": typeof social_activity;
  "social/friends": typeof social_friends;
  "social/helpers": typeof social_helpers;
  "social/http": typeof social_http;
  "social/limits": typeof social_limits;
  "social/profile": typeof social_profile;
  "tts/alerts": typeof tts_alerts;
  "tts/devices": typeof tts_devices;
  "tts/entitlementCache": typeof tts_entitlementCache;
  "tts/routes": typeof tts_routes;
  "tts/usage": typeof tts_usage;
}>;

/**
 * A utility for referencing Convex functions in your app's public API.
 *
 * Usage:
 * ```js
 * const myFunctionReference = api.myModule.myFunction;
 * ```
 */
export declare const api: FilterApi<
  typeof fullApi,
  FunctionReference<any, "public">
>;

/**
 * A utility for referencing Convex functions in your app's internal API.
 *
 * Usage:
 * ```js
 * const myFunctionReference = internal.myModule.myFunction;
 * ```
 */
export declare const internal: FilterApi<
  typeof fullApi,
  FunctionReference<any, "internal">
>;

export declare const components: {};
