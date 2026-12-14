export function fetchAllRows<T>(
  fetchPage: (from: number, to: number) => PromiseLike<{ data: T[] | null; error: unknown }>,
  pageSize?: number,
  isCurrent?: () => boolean
): Promise<{ data: T[]; error: null }>
