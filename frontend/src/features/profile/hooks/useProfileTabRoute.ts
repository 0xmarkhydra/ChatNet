import { useCallback } from 'react'
import { useLatest } from '../../../shared/hooks/useLatest'
import { useLocation, useNavigate } from 'react-router-dom'
import { profilePath, profileSubpathFromPath, type ProfileSubpath } from '../../../shared/utils/profilePath'
import type { ProfileContentTab } from '../components/profileContentTabs'

const TAB_SUBPATH: Record<ProfileContentTab, ProfileSubpath> = {
  posts: 'posts', image: 'photos', video: 'videos', about: 'about', friends: 'friends', travel: 'travel', places: 'places',
}

/** Profile content tab owned by the URL; the default tab lives at the bare /:username. */
export function useProfileTabRoute(username: string, defaultTab: ProfileContentTab = 'posts'): [ProfileContentTab, (tab: ProfileContentTab) => void] {
  const { pathname, state } = useLocation()
  const navigate = useNavigate()
  const subpath = profileSubpathFromPath(pathname)
  const tab = subpath ? (Object.keys(TAB_SUBPATH) as ProfileContentTab[]).find(key => TAB_SUBPATH[key] === subpath) ?? defaultTab : defaultTab
  const latest = useLatest({ username, defaultTab, pathname, state })
  const setTab = useCallback((next: ProfileContentTab) => {
    const { username, defaultTab, pathname, state } = latest.current
    const path = profilePath(username, next === defaultTab ? null : TAB_SUBPATH[next])
    if (path !== pathname) navigate(path, { state, replace: true })
  }, [latest, navigate])
  return [tab, setTab]
}
