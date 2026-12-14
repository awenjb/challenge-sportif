export function readWithTimeout<T>(
  query: { abortSignal(signal: AbortSignal): PromiseLike<T> },
  timeoutMs?: number,
  parentSignal?: AbortSignal
): Promise<T>
