export function communityPath(id?: number, joined = false) {
  const params = new URLSearchParams({ tab: 'communities' })
  if (joined) params.set('scope', 'joined')
  if (id) params.set('community', String(id))
  return '/discover?' + params
}

export function communityId(value: string | null) {
  return value && /^[1-9]\d*$/.test(value) && Number.isSafeInteger(Number(value)) ? Number(value) : undefined
}
