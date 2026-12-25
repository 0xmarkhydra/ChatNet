// @vitest-environment jsdom
import { act, useState, type FormEvent } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { usePostComposer } from './usePostComposer'
import { capturePublicPostLocation } from '../utils/publicPostLocation'
import { submitPost } from '../api/posts'

const { notice, open } = vi.hoisted(() => ({notice:vi.fn(),open:vi.fn()}))
vi.mock('@/shared/context/ApiContext', () => ({useApi:()=>({apiFetch:vi.fn()})}))
vi.mock('@/shared/context/NoticeContext', () => ({useNotice:()=>({setNotice:notice})}))
vi.mock('@/shared/context/SessionContext', () => {
  const session = {sessionId:'check-in',user:{id:1,username:'mai'}}
  return {useSession:()=>({session,sessionRef:{current:session}})}
})
vi.mock('../utils/publicPostLocation',()=>({capturePublicPostLocation:vi.fn()}))
vi.mock('../api/posts',()=>({submitPost:vi.fn(),patchPost:vi.fn()}))

it('preserves existing drafts and requests GPS only on explicit submission of the selected place',async()=>{
  const place={id:'wd-Q25281',name:'Đà Lạt'}
  let state!:ReturnType<typeof usePostComposer>
  function Harness(){
    const [location,setLocation]=useState('')
    const [visible,setVisible]=useState(false)
    state=usePostComposer({
      actionLocks:{current:new Set()},feedRevisionRef:{current:0},friends:[],mediaUploading:null,
      name:'mai',pendingPost:null,tab:'discover',profileTimelineVisible:false,feedCheckInLocation:location,feedCheckInOpen:visible,
      setFeedCheckInLocation:setLocation,setFeedCheckInOpen:setVisible,setFeedComposerOpen:open,
      setPendingPost:vi.fn(),setPosts:vi.fn(),setProfileComposerOpen:vi.fn(),setProfilePosts:vi.fn(),syncFeedPost:vi.fn(),
    })
    return null
  }
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT',true)
  const root=createRoot(document.createElement('div'))
  try {
    act(()=>root.render(<Harness/>))
    act(()=>state.setPostText('Draft'))
    act(()=>state.openPlaceCheckIn(place))
    expect(open).not.toHaveBeenCalled()
    expect(notice).toHaveBeenCalledWith(expect.any(String),'error')
    expect(state.postText).toBe('Draft')
    act(()=>state.setPostText(''))
    act(()=>state.openPlaceCheckIn(place))
    expect(open).toHaveBeenCalledWith(true)
    expect(state.postPlace).toEqual(place)
    expect(capturePublicPostLocation).not.toHaveBeenCalled()
    expect(submitPost).not.toHaveBeenCalled()
    const publishLocation={latitude:11.95,longitude:108.4,accuracy:10,capturedAt:new Date().toISOString()}
    vi.mocked(capturePublicPostLocation).mockResolvedValueOnce(publishLocation)
    vi.mocked(submitPost).mockResolvedValueOnce(Response.json({id:99,author:'mai',place}))
    await act(async()=>state.createPost({preventDefault:vi.fn()} as unknown as FormEvent))
    expect(capturePublicPostLocation).toHaveBeenCalledOnce()
    expect(submitPost).toHaveBeenCalledOnce()
    expect(vi.mocked(submitPost).mock.calls[0][1]).toMatchObject({placeId:place.id,visibility:'public',publishLocation})
    expect(state.lastCheckIn).toBe(99)
    expect(state.postPlace).toBeUndefined()
  } finally {
    act(()=>root.unmount())
    vi.unstubAllGlobals()
  }
})
