import { feedPostPath } from '../../../shared/utils/feedPostPath'

export function postShareUrl(id: number, location: Pick<Location, 'origin' | 'protocol'> = window.location, username?: string): string {
  const { origin, protocol } = location
  const webOrigin = protocol === 'https:' || protocol === 'http:' ? origin : 'https://chat.codelocal.cloud'
  const url = new URL(feedPostPath(id, username), webOrigin)
  url.searchParams.set('ref', 'share')
  return url.href
}