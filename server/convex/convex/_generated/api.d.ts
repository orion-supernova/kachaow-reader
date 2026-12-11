/* eslint-disable */
/**
 * Generated `api` utility.
 *
 * THIS CODE IS AUTOMATICALLY GENERATED.
 *
 * To regenerate, run `npx convex dev`.
 * @module
 */

import type * as crons from "../crons.js";
import type * as http from "../http.js";
import type * as lib_tts_elevenlabs from "../lib/tts/elevenlabs.js";
import type * as lib_tts_entitlement from "../lib/tts/entitlement.js";
import type * as lib_tts_handlers from "../lib/tts/handlers.js";
import type * as lib_tts_quota from "../lib/tts/quota.js";
import type * as lib_tts_types from "../lib/tts/types.js";
import type * as maintenance from "../maintenance.js";
import type * as tts_entitlementCache from "../tts/entitlementCache.js";
import type * as tts_routes from "../tts/routes.js";
import type * as tts_usage from "../tts/usage.js";

import type {
  ApiFromModules,
  FilterApi,
  FunctionReference,
} from "convex/server";

declare const fullApi: ApiFromModules<{
  crons: typeof crons;
  http: typeof http;
  "lib/tts/elevenlabs": typeof lib_tts_elevenlabs;
  "lib/tts/entitlement": typeof lib_tts_entitlement;
  "lib/tts/handlers": typeof lib_tts_handlers;
  "lib/tts/quota": typeof lib_tts_quota;
  "lib/tts/types": typeof lib_tts_types;
  maintenance: typeof maintenance;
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
