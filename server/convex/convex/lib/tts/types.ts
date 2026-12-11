/** A `fetch` compatible function (the global one in production, a mock in tests). */
export type FetchLike = (input: string, init?: RequestInit) => Promise<Response>;

/** Milliseconds since the epoch. Injected so tests control time. */
export type Clock = () => number;

/** Minimal logger surface (console in the Convex runtime). */
export interface Logger {
  info(message: string, data?: Record<string, unknown>): void;
  warn(message: string, data?: Record<string, unknown>): void;
  error(message: string, data?: Record<string, unknown>): void;
}

export const silentLogger: Logger = {
  info: () => {},
  warn: () => {},
  error: () => {},
};

/**
 * The JSON body of every error response:
 * `{"error": {"code": "...", "message": "...", ...extra}}`.
 * The app maps on `code`, never on `message`.
 */
export interface ErrorBody {
  error: { code: string; message: string } & Record<string, unknown>;
}

export function errorBody(
  code: string,
  message: string,
  extra: Record<string, unknown> = {},
): ErrorBody {
  return { error: { code, message, ...extra } };
}

/**
 * An AbortSignal that fires after [ms]. Uses `AbortSignal.timeout` where the
 * runtime has it, else a timer (the Convex runtime supports setTimeout).
 */
export function timeoutSignal(ms: number): AbortSignal {
  const timeout = (AbortSignal as { timeout?: (ms: number) => AbortSignal }).timeout;
  if (typeof timeout === 'function') return timeout.call(AbortSignal, ms);
  const controller = new AbortController();
  setTimeout(() => controller.abort(new Error('timeout')), ms);
  return controller.signal;
}
