// @vitest-environment jsdom
import { act, useState, type FormEvent } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import type { Tab } from '@/shared/types/navigation'
import { usePostComposer } from './usePostComposer'
import { patchPost } from '../api/posts'
import type { Post } from '../types'

vi.mock('@/shared/context/ApiContext', () => ({useApi:()=>({apiFetch:vi.fn()})}))
vi.mock('@/shared/context/NoticeContext', () => ({useNotice:()=>({setNotice:vi.fn()})}))
vi.mock('@/shared/context/SessionContext', () => {
  const session = {sessionId:'edit',user:{id:1,username:'mai'}}
  return {useSession:()=>({session,sessionRef:{current:session}})}
})
vi.mock('../utils/publicPostLocation',()=>({capturePublicPostLocation:vi.fn()}))
vi.mock('../api/posts',()=>({submitPost:vi.fn(),patchPost:vi.fn()}))

const post = {id:42,author:'mai',content:'Old caption',visibility:'public',background:'',attachments:[]} as unknown as Post
afterEach(() => { vi.clearAllMocks(); vi.unstubAllGlobals() })

function mount(tab: Tab, profileTimelineVisible: boolean) {
  const feedOpen = vi.fn(), profileOpen = vi.fn(), syncFeedPost = vi.fn()
  let state!: ReturnType<typeof usePostComposer>
  function Harness() {
    const [location, setLocation] = useState('')
    const [visible, setVisible] = useState(false)
    state = usePostComposer({
      actionLocks:{current:new Set()},feedRevisionRef:{current:0},friends:[],mediaUploading:null,
      name:'mai',pendingPost:null,tab,profileTimelineVisible,feedCheckInLocation:location,feedCheckInOpen:visible,
      setFeedCheckInLocation:setLocation,setFeedCheckInOpen:setVisible,setFeedComposerOpen:feedOpen,
      setPendingPost:vi.fn(),setPosts:vi.fn(),setProfileComposerOpen:profileOpen,setProfilePosts:vi.fn(),syncFeedPost,
    })
    return null
  }
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const root = createRoot(document.createElement('div'))
  act(() => root.render(<Harness/>))
  return { get state() { return state }, feedOpen, profileOpen, syncFeedPost, unmount: () => act(() => root.unmount()) }
}

it('saves an edited post from the feed and closes the composer', async () => {
  const view = mount('feed', false)
  try {
    act(() => view.state.openEditPost(post))
    expect(view.feedOpen).toHaveBeenCalledWith(true)
    act(() => view.state.setPostText('New caption'))
    vi.mocked(patchPost).mockResolvedValueOnce(Response.json({...post,content:'New caption'}))
    await act(async () => view.state.createPost({preventDefault:vi.fn()} as unknown as FormEvent))
    expect(vi.mocked(patchPost).mock.calls[0].slice(1)).toEqual([42,{content:'New caption',visibility:'public',background:'',publishLocation:undefined,placeId:''}])
    expect(view.syncFeedPost).toHaveBeenCalledWith(expect.objectContaining({id:42,content:'New caption'}))
    expect(view.feedOpen).toHaveBeenLastCalledWith(false)
    expect(view.state.editingPost).toBeNull()
  } finally { view.unmount() }
})

it('opens the edit where the page can show a composer', () => {
  for (const [tab, timeline, opened] of [['travel',false,'profile'],['profile',true,'profile'],['profile',false,'feed'],['discover',false,'feed']] as const) {
    const view = mount(tab, timeline)
    try {
      act(() => view.state.openEditPost(post))
      expect((opened === 'profile' ? view.profileOpen : view.feedOpen)).toHaveBeenCalledWith(true)
      expect((opened === 'profile' ? view.feedOpen : view.profileOpen)).not.toHaveBeenCalledWith(true)
    } finally { view.unmount() }
  }
})
