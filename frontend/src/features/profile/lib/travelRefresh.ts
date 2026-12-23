const channelName = 'chatnet:travel-refresh:v1'

export function announceTravelChange(username: string) {
  if (typeof BroadcastChannel === 'undefined') return
  try {
    const channel = new BroadcastChannel(channelName)
    try { channel.postMessage({ username: username.toLowerCase() }) } finally { channel.close() }
  } catch { /* Focus and reconnect remain fallback refresh triggers. */ }
}

export function subscribeTravelRefresh(username: string, refresh: () => void) {
  const onVisible = () => { if (document.visibilityState === 'visible') refresh() }
  document.addEventListener('visibilitychange', onVisible)
  window.addEventListener('online', onVisible)
  window.addEventListener('offline', onVisible)
  let channel: BroadcastChannel | undefined
  try {
    if (typeof BroadcastChannel !== 'undefined') {
      channel = new BroadcastChannel(channelName)
      channel.onmessage = event => {
        if (event.data?.username === username.toLowerCase()) onVisible()
      }
    }
  } catch { /* Channel unavailable. */ }
  return () => {
    document.removeEventListener('visibilitychange', onVisible)
    window.removeEventListener('online', onVisible)
    window.removeEventListener('offline', onVisible)
    channel?.close()
  }
}
