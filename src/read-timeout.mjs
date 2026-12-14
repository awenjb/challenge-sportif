// Apply a deadline only to read requests, not mutations. Abort the actual fetch
// and reject even if the underlying network operation fails to settle.
export async function readWithTimeout(query, timeoutMs = 20000, parentSignal) {
  if (parentSignal?.aborted) throw new Error('Chargement annulé.')
  const controller = new AbortController()
  let timer
  let onAbort
  const deadline = new Promise((_, reject) => {
    const cancel = (message) => {
      reject(new Error(message))
      controller.abort()
    }
    onAbort = () => cancel('Chargement annulé.')
    parentSignal?.addEventListener('abort', onAbort, { once: true })
    timer = setTimeout(() => cancel('Le chargement a pris trop de temps. Réessaie.'), timeoutMs)
  })
  try {
    return await Promise.race([deadline, query.abortSignal(controller.signal)])
  } finally {
    clearTimeout(timer)
    parentSignal?.removeEventListener('abort', onAbort)
  }
}
