// Shared administrative RPC and pagination helpers. Authorization is enforced by Supabase.
import { db } from './supabase'
export const err = (e: unknown) =>
  e instanceof Error
    ? e.message
    : typeof e === 'object' && e && 'message' in e
      ? String(e.message)
      : String(e)
export async function rpc<T>(name: string, args: Record<string, unknown> = {}): Promise<T> {
  if (!db) throw Error('Supabase non configuré')
  const { data, error } = await db.rpc(name, args)
  if (error) throw error
  return data as T
}
export const emptyPage = { rows: [], total: 0 }
export function Pager({
  offset,
  total,
  change
}: {
  offset: number
  total: number
  change: (n: number) => void
}) {
  return (
    <div className="admin-actions">
      <button disabled={offset === 0} onClick={() => change(Math.max(0, offset - 50))}>
        Précédent
      </button>
      <span>
        {total ? offset + 1 : 0}-{Math.min(offset + 50, total)} / {total}
      </span>
      <button disabled={offset + 50 >= total} onClick={() => change(offset + 50)}>
        Suivant
      </button>
    </div>
  )
}
