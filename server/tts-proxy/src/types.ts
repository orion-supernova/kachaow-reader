/** A `fetch` compatible function (the global one in production, a mock in tests). */
export type FetchLike = (input: string, init?: RequestInit) => Promise<Response>;

/** Milliseconds since the epoch. Injected so tests control time. */
export type Clock = () => number;

/** Minimal logger surface (firebase-functions/logger in production). */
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
