import { useEffect, useLayoutEffect, useMemo, useRef } from 'react'
import { useUiTranslation, type UiCopyKey } from '@/shared/i18n/locale'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import { useLatest } from '../../../shared/hooks/useLatest'
import type { Post } from '../../feed'
import type { FriendSearchResult } from '../../contacts'
import type { VisitorProfileData } from '../components/VisitorProfileHero'
import { useProfileContentTabs, type ProfileContentTab } from '../components/profileContentTabs'
import { loadVisitorProfile, loadVisitorPosts, type ProfileRequest } from '../api/profile'
import { useVisitorPostReactions } from './useVisitorPostReactions'
import { useVisitorViewHistory } from './useVisitorViewHistory'
import { useProfileTabRoute } from './useProfileTabRoute'
import { appendVisitorPage, changedFeedPosts, reconcileVisitorPosts, visitorPageCursor } from '../utils/profileTimeline'

type Options = {
  username: string
  request: ProfileRequest
  currentUser: string
  token: string
  relationship: (id: number) => string
  onFriend: (user: FriendSearchResult) => Promise<void>
  onRemoveFriend: (user: FriendSearchResult) => Promise<void>
  onUpdated: (post: Post) => void
  updates: Post[]
  onDeleted: (id: number) => void
  feedback: (message: string, kind?: 'success' | 'error' | 'warning' | 'info') => void
}

/** Owns one authorized visitor timeline visit and its mutations; no JSX or shell state. */
export function useVisitorProfileController({ username, request, currentUser, token, relationship, onFriend, onRemoveFriend, onUpdated, updates, onDeleted, feedback }: Options) {
 const trUi = useUiTranslation()
 const scope=JSON.stringify([username,token,currentUser])
 const [profile,setProfile]=useScopedState<VisitorProfileData|null>(scope,null)
 const [posts,setPosts]=useScopedState<Post[]>(scope,[])
 const [timelinePermission,setTimelinePermission]=useScopedState<boolean|null>(scope,null)
 const [more,setMore]=useScopedState(scope,false)
 const [pages,setPages]=useScopedState(scope,0)
 const [cursor,setCursor]=useScopedState<number|undefined>(scope,undefined)
 const [loading,setLoading]=useScopedState(scope,false)
 const [error,setError]=useScopedState<UiCopyKey | ''>(scope,'')
 const [retry,setRetry]=useScopedState(scope,0)
 const [activeTab,setActiveTab]=useProfileTabRoute(username,'travel')
 const scroller=useRef<HTMLDivElement>(null)
 const alive=useRef(true)
 const latestToken=useLatest(token)
 const latestRequest=useLatest(request)
 const latestTranslation=useLatest(trUi)
 const latestRelationship=useLatest(relationship)
 const previousRelation=useRef<{scope:string; accepted:boolean}|null>(null)
 const paging=useRef(false)
 const sequence=useRef(0)
 const previousUpdates=useRef(updates)
 const latestUpdates=useLatest(updates)
 const latestPosts=useLatest(posts)
 const latestCallbacks=useLatest({onUpdated,onDeleted,feedback})
 // Confirmed removals outlive individual requests within this profile visit.
 const removedIds=useRef(new Set<number>())
 const relation=profile?relationship(profile.id):'none'
 const accepted=relation==='accepted'
 const canShowTimeline=timelinePermission===accepted
 const tabs=useProfileContentTabs({ travel: 'visitor', about: Boolean(profile?.bio || profile?.city || profile?.workplace || profile?.school) })
 const visibleTab=tabs.some(tab=>tab.id===activeTab)?activeTab:'posts'
 const {revisiting,restorePlan}=useVisitorViewHistory({username,scroller,activeTab,visibleTab,setActiveTab,ready:Boolean(profile)&&canShowTimeline&&!loading&&!error,pages,accepted})
 const visit=useMemo(()=>({scope,accepted,retry,timelinePermission}),[scope,accepted,retry,timelinePermission])
 const latestVisit=useLatest(visit)
 const isCurrentVisit=()=>alive.current&&latestVisit.current===visit
 // Post callbacks must also belong to the authorized timeline generation.
 const isCurrentTimeline=()=>isCurrentVisit()&&canShowTimeline
 function removeLocal(id:number){
  removedIds.current.add(id)
  setPosts(current=>current.filter(post=>post.id!==id))
 }
 const { like, likePreviews, preview }=useVisitorPostReactions({
  scope: JSON.stringify([scope,accepted,retry,timelinePermission]), request, sequence, alive, feedback,
  commit: (post,reaction) => {
   // Patch reaction fields only; a partial detail GET must not erase comments or media.
   if(!isCurrentTimeline()||removedIds.current.has(post.id))return
   setPosts(current=>current.map(item=>item.id===post.id?{...item,...reaction}:item))
   const cached=latestUpdates.current.find(item=>item.id===post.id)??latestPosts.current.find(item=>item.id===post.id)??post
   latestCallbacks.current.onUpdated({...cached,...reaction})
  },
  removeUnavailable: removeLocal,
 })
 useLayoutEffect(()=>{
  const generation=sequence
  alive.current=true
  return ()=>{alive.current=false;generation.current++}
 },[])
 useLayoutEffect(()=>{removedIds.current=new Set<number>()},[scope])
 useEffect(()=>{
  if(previousUpdates.current===updates)return
  const changes=changedFeedPosts(previousUpdates.current,updates)
  previousUpdates.current=updates
  if(changes.size) setPosts(current=>reconcileVisitorPosts(current,changes,accepted,currentUser))
 },[updates,setPosts,accepted,currentUser])
 useEffect(()=>{
  const id=++sequence.current
  let cancelled=false
  paging.current=false
  previousRelation.current=null
  setTimelinePermission(null)
  setProfile(null);setPosts([]);setError('');setLoading(true);setMore(false);setCursor(undefined);setPages(0)
  async function load(){
   try {
    const force=Boolean(retry)||revisiting.current
    const response=await loadVisitorProfile(latestRequest.current, username, force)
    if(!response.ok){if(!cancelled&&id===sequence.current)setError(response.status===404||response.status===403?'profile.visitorUnavailable':'profile.visitorLoadFailed');return}
    const data=await response.json() as VisitorProfileData
    if(cancelled||id!==sequence.current)return
    const accepted=latestRelationship.current(data.id)==='accepted'
    previousRelation.current={scope,accepted}
    setProfile(data)
    const updatesAtStart=latestUpdates.current
    const plan=restorePlan.current
    const target=plan?.accepted===accepted?plan.pages:1
    let items:Post[]=[]
    let nextCursor:number|undefined
    let hasMore=true
    let loadedPages=0
    // Re-read sequentially using fresh server cursors; never restore cached post bodies.
    while(loadedPages<target&&hasMore){
     const timeline=await loadVisitorPosts(latestRequest.current,data.username,nextCursor,force)
     if(cancelled||id!==sequence.current)return
     if(!timeline.ok){
      if(timeline.status===403||timeline.status===404||loadedPages===0){
       setError('profile.timelineLoadFailed');return
      }
      // Keep the authorized prefix and allow manual continuation if an older page fails.
      break
     }
     const page=await timeline.json() as Post[]
     if(cancelled||id!==sequence.current)return
     const before=nextCursor
     nextCursor=visitorPageCursor(page,before)
     items=appendVisitorPage(items,page.filter(post=>(before===undefined||post.id<before)&&!removedIds.current.has(post.id)),accepted,currentUser)
     loadedPages++
     hasMore=page.length===15&&nextCursor!==undefined
    }
    if(cancelled||id!==sequence.current)return
    setPosts(reconcileVisitorPosts(items.filter(post=>!removedIds.current.has(post.id)),changedFeedPosts(updatesAtStart,latestUpdates.current),accepted,currentUser))
    setCursor(nextCursor);setMore(hasMore);setPages(loadedPages);setTimelinePermission(accepted)
   }catch{if(!cancelled&&id===sequence.current)setError('profile.visitorLoadFailed')}
   finally{if(!cancelled&&id===sequence.current)setLoading(false)}
  }
  void load()
  return ()=>{cancelled=true}
 },[username,token,scope,currentUser,retry,revisiting,restorePlan,latestRequest,latestRelationship,latestUpdates,setProfile,setPosts,setError,setLoading,setMore,setCursor,setPages,setTimelinePermission])
 async function loadMore(){
  if(paging.current||!more||cursor===undefined||!canShowTimeline)return
  const id=sequence.current
  const sessionToken=token
  const updatesAtStart=latestUpdates.current
  paging.current=true;setLoading(true);setError('')
  try{
   const response=await loadVisitorPosts(request, profile?.username??username, cursor)
   if(!alive.current||id!==sequence.current||latestToken.current!==sessionToken)return
   // An authorization failure invalidates the complete timeline, not just the older page.
   if(response.status===403||response.status===404){
    ++sequence.current
    paging.current=false
    setTimelinePermission(null);setPosts([]);setMore(false);setCursor(undefined);setPages(0);setLoading(false)
    setError('profile.timelineLoadFailed')
    return
   }
   if(!response.ok)throw new Error('profile.olderPostsLoadFailed')
   const items=await response.json() as Post[]
   if(!alive.current||id!==sequence.current||latestToken.current!==sessionToken)return
   const nextCursor=visitorPageCursor(items,cursor)
   const changes=changedFeedPosts(updatesAtStart,latestUpdates.current)
   const incoming=reconcileVisitorPosts(appendVisitorPage([],items.filter(post=>post.id<cursor&&!removedIds.current.has(post.id)),accepted,currentUser),changes,accepted,currentUser)
   setPosts(current=>appendVisitorPage(current,incoming.filter(post=>!removedIds.current.has(post.id)),accepted,currentUser))
   setCursor(nextCursor);setMore(items.length===15&&nextCursor!==undefined);setPages(current=>current+1)
  }catch{if(alive.current&&id===sequence.current&&latestToken.current===sessionToken)setError('profile.olderPostsLoadFailed')}
  finally{if(id===sequence.current&&latestToken.current===sessionToken){paging.current=false;if(alive.current)setLoading(false)}}
 }
 function update(post:Post){
  if(!isCurrentTimeline()||removedIds.current.has(post.id))return
  setPosts(current=>reconcileVisitorPosts(current,new Map([[post.id,post]]),accepted,currentUser))
  latestCallbacks.current.onUpdated(post)
 }
 function remove(id:number){
  if(!isCurrentTimeline())return
  removeLocal(id)
  latestCallbacks.current.onDeleted(id)
 }
 function postFeedback(message:string,kind?:'success'|'error'|'warning'|'info'){
  if(isCurrentTimeline())latestCallbacks.current.feedback(message,kind)
 }
 const visiblePosts=canShowTimeline?posts:[]
 // Authorization changes invalidate pending pages and hide previously authorized content.
 const profileName=profile?.username
 useEffect(()=>{
  if(!profileName)return
  const previous=previousRelation.current
  previousRelation.current={scope,accepted}
  if(previous===null||previous.scope!==scope||previous.accepted===accepted)return
  const id=++sequence.current
  let cancelled=false
  paging.current=false
  setTimelinePermission(null)
  setPosts([]);setMore(false);setCursor(undefined);setPages(0);setLoading(true);setError('')
  const updatesAtStart=latestUpdates.current
  void loadVisitorPosts(latestRequest.current, profileName, undefined, true)
   .then(async response=>{if(!response.ok)throw new Error('profile.timelineLoadFailed');return await response.json() as Post[]})
   .then(items=>{if(!cancelled&&id===sequence.current){
    const nextCursor=visitorPageCursor(items)
    setPosts(reconcileVisitorPosts(appendVisitorPage([],items.filter(post=>!removedIds.current.has(post.id)),accepted,currentUser),changedFeedPosts(updatesAtStart,latestUpdates.current),accepted,currentUser))
    setCursor(nextCursor);setMore(items.length===15&&nextCursor!==undefined);setPages(1);setTimelinePermission(accepted)
   }})
   .catch(()=>{if(!cancelled&&id===sequence.current)setError('profile.timelineLoadFailed')})
   .finally(()=>{if(!cancelled&&id===sequence.current)setLoading(false)})
  return ()=>{cancelled=true}
 },[accepted,scope,currentUser,profileName,latestRequest,latestUpdates,setPosts,setMore,setCursor,setPages,setLoading,setError,setTimelinePermission])

 function runFriendAction(action: (user: FriendSearchResult) => Promise<void>, errorKey: UiCopyKey) {
  if (!profile || !isCurrentVisit()) return
  const id = sequence.current
  const sessionToken = token
  void action(profile).catch(() => {
   if (alive.current && id === sequence.current && latestToken.current === sessionToken)
    latestCallbacks.current.feedback(latestTranslation.current(errorKey), 'error')
  })
 }
 function retryTimeline() {
  if (error === 'profile.olderPostsLoadFailed' && more && cursor !== undefined) void loadMore()
  else setRetry(n => n + 1)
 }
 return {
  profile, relation, visiblePosts, loading, error, more, canShowTimeline,
  scroller, tabs, visibleTab, setActiveTab, like, likePreviews, preview,
  loadMore, update, remove, postFeedback, retryTimeline,
  friendAction: () => runFriendAction(onFriend, 'profile.friendActionFailed'),
  removeFriendAction: () => runFriendAction(onRemoveFriend, 'profile.unfriendFailed'),
 }
}