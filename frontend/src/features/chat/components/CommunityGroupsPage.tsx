import { useUiTranslation } from '@/shared/i18n/locale'
import { conversationPreview } from '../utils/conversationPreview'
import { useEffect, useRef, useState, type Dispatch, type FormEvent, type SetStateAction } from 'react'
import { ArrowLeft, ArrowRight, Bell, Check, Clock3, FileText, Image as ImageIcon, MessageCircle, MoreHorizontal, PencilLine, Plus, Search, Send, Settings, ShieldCheck, Users, UserPlus, Video, X } from 'lucide-react'
import type { Conversation, GroupMember, Message } from '../types'
import type { QueuedChatMessage } from '../lib/chatOutbox'
import { shouldSendChatOnEnter } from '../utils/composerKeyboard'
import type { FriendConnection } from '../../contacts'
import UserAvatar from '../../../shared/ui/UserAvatar'
import MediaAttachmentsView from '../../../shared/ui/MediaAttachmentsView'
import GroupGovernancePanel from './GroupGovernancePanel'
import { useLatest } from '../../../shared/hooks/useLatest'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import { createGroupChannel } from '../api/conversations'
import { deleteChannel, getCommunity, getNotificationSettings, listChannelMessages, listChannels, saveNotificationSettings, sendChannelMessage as sendChannelMessageRequest, updateChannel, updateCommunity } from '../api/community'
import { useCommunityDiscovery, type CommunityMetadata } from '../hooks/useCommunityDiscovery'
import '../styles/community-groups.css'

export type GroupWorkspaceMode = 'list' | 'create' | 'manage' | 'channel'
type ManageTab = 'members' | 'details' | 'permissions' | 'requests' | 'rules' | 'notifications' | 'files' | 'activity'
type Channel = { id: number; conversationId: number; name: string; description: string }
type NotificationPreferences = { messageNotifications: boolean; mentionNotifications: boolean }
type Props = {
  mode: GroupWorkspaceMode
  onMode: (mode: GroupWorkspaceMode) => void
  groups: Conversation[]
  userId: number
  myName: string
  selectedGroup: Conversation | null
  onSelectGroup: (id: number, mode: 'channel' | 'manage') => void
  onOpenFullChat: () => void
  onCreate: () => void
  onJoinedGroup: (id: number) => Promise<void>
  members: GroupMember[]
  groupBusy: boolean
  activeMember: GroupMember | null
  canManage: boolean
  canInvite: boolean
  canEdit: boolean
  onRename: () => void
  onInvite: () => void
  inviteCandidates: FriendConnection[]
  inviteSelection: number[]
  setInviteSelection: Dispatch<SetStateAction<number[]>>
  inviteSearch: string
  setInviteSearch: (value: string) => void
  onChangeRole: (member: GroupMember, role: GroupMember['role']) => Promise<void>
  onRemoveMember: (member: GroupMember) => Promise<void>
  onOpenMember: (username: string) => void
  onMembersChanged: () => Promise<void>
  request: (path: string, init?: RequestInit) => Promise<Response>
  notify: (message: string) => void
  messages: Message[]
  pendingMessages: QueuedChatMessage[]
  chatOnline: boolean
  onRetryPending: () => void
  messageText: string
  onMessageText: (value: string) => void
  onSend: (event: FormEvent) => void
  canSend: boolean
  onCall: (id: number) => void
  hasMore: boolean
  loadingMore: boolean
  onLoadMore: () => void
}

const nameOf = (item: { username: string; displayName?: string }) => item.displayName || item.username
const NO_CHANNELS: Channel[] = []
const NO_MESSAGES: Message[] = []

export default function CommunityGroupsPage({
  mode, onMode, groups, userId, myName, selectedGroup, onSelectGroup, onOpenFullChat, onCreate, onJoinedGroup,
  members, groupBusy, activeMember, canManage, canInvite, canEdit, onRename, onInvite,
  inviteCandidates, inviteSelection, setInviteSelection, inviteSearch, setInviteSearch,
  onChangeRole, onRemoveMember, onOpenMember, onMembersChanged, request, notify,
  messages, pendingMessages, chatOnline, onRetryPending, messageText, onMessageText, onSend, canSend, onCall, hasMore, loadingMore, onLoadMore,
}: Props) {
  const trUi = useUiTranslation()

  const [query, setQuery] = useState('')
  const [manageTab, setManageTab] = useState<ManageTab>('members')
  const [memberQuery, setMemberQuery] = useState('')
  const [menuId, setMenuId] = useState<number | null>(null)
  const [inviteOpen, setInviteOpen] = useState(false)
  const groupId=selectedGroup?.id ?? null
  const [metadata, setMetadata] = useScopedState<CommunityMetadata | null>(groupId, null)
  const [metadataDraft, setMetadataDraft] = useState({description:'',topic:'',rules:'',visibility:'private' as 'public'|'private'})
  const [channels, setChannels] = useScopedState<Channel[]>(groupId, NO_CHANNELS)
  const [activeChannelId, setActiveChannelId] = useScopedState(groupId, 0)
  const channelScope = groupId + ':' + activeChannelId
  const [channelMessages, setChannelMessages] = useScopedState<Message[]>(channelScope, NO_MESSAGES)
  const [channelError,setChannelError] = useState('')
  // Reset while rendering with a stable setter, so a late failure is still reported.
  const [errorScope,setErrorScope] = useState(channelScope)
  if(errorScope!==channelScope){setErrorScope(channelScope);setChannelError('')}
  const [newChannelName,setNewChannelName] = useState('')
  const [newChannelDescription,setNewChannelDescription] = useState('')
  const [channelBusy,setChannelBusy] = useState(false)
  const [channelDraft,setChannelDraft] = useScopedState(groupId, '')
  const [channelSendBusy,setChannelSendBusy] = useState(false)
  const [channelUnconfirmed,setChannelUnconfirmed] = useScopedState<{clientId:string;text:string}|null>(channelScope, null)
  const [preferences,setPreferences] = useState<NotificationPreferences>({messageNotifications:true,mentionNotifications:true})
  const [settingsBusy,setSettingsBusy] = useState(false)
  const { publicGroups, publicLoading, joiningId, joinPublic } = useCommunityDiscovery({
    active: mode === 'list', query, request, notify, onJoinedGroup,
  })
  const requestRef=useLatest(request)
  const notifyRef=useLatest(notify)
  useEffect(()=>{
    if(!groupId)return
    let cancelled=false
    const load=async()=>{
      const responses=await Promise.allSettled([
        getCommunity(requestRef.current,groupId),
        listChannels(requestRef.current,groupId),
        getNotificationSettings(requestRef.current,groupId),
      ])
      if(cancelled)return
      if(responses[0].status==='fulfilled'&&responses[0].value.ok){
        const value=await responses[0].value.json() as CommunityMetadata
        if(!cancelled){setMetadata(value);setMetadataDraft({description:value.description,topic:value.topic,rules:value.rules,visibility:value.visibility})}
      }
      if(responses[1].status==='fulfilled'&&responses[1].value.ok){
        const value=await responses[1].value.json() as Channel[]
        if(!cancelled)setChannels(Array.isArray(value)?value:[])
      }
      if(responses[2].status==='fulfilled'&&responses[2].value.ok){
        const value=await responses[2].value.json() as NotificationPreferences
        if(!cancelled)setPreferences(value)
      }
      if(responses.some(item=>item.status==='rejected'||!item.value.ok)) {
        if(!cancelled)notifyRef.current('Không tải được đầy đủ dữ liệu cộng đồng. Kiểm tra backend.')
      }
    }
    void load()
    return()=>{cancelled=true}
  },[groupId, requestRef, notifyRef, setMetadata, setChannels])

  useEffect(()=>{
    if(!groupId||activeChannelId===0)return
    let cancelled=false
    void listChannelMessages(requestRef.current,groupId,activeChannelId)
      .then(async response=>{if(!response.ok)throw new Error('Không tải được tin kênh');return await response.json() as Message[]})
      .then(value=>{if(!cancelled)setChannelMessages(Array.isArray(value)?value:[])})
      .catch(()=>{if(!cancelled)setChannelError('Không tải được tin nhắn. Thử chọn lại kênh.')})
    return()=>{cancelled=true}
  },[groupId, activeChannelId, requestRef, setChannelMessages])

  useEffect(()=>{
    if(!groupId)return
    const onChange=(event:Event)=>{
      const id=(event as CustomEvent<{conversationId:number}>).detail?.conversationId
      if(id!==groupId)return
      void listChannels(requestRef.current,groupId).then(async r=>{
        if(r.ok){const value=await r.json() as Channel[];setChannels(Array.isArray(value)?value:[])}
      }).catch(()=>undefined)
    }
    window.addEventListener('chatnet:group-community-updated',onChange)
    return()=>window.removeEventListener('chatnet:group-community-updated',onChange)
  },[groupId, requestRef, setChannels])

  useEffect(()=>{
    if(!groupId||activeChannelId===0)return
    const onChannelMessage=(event:Event)=>{
      const detail=(event as CustomEvent<{type:string;message:Message}>).detail
      const m=detail?.message
      if(!m||m.conversationId!==groupId||m.channelId!==activeChannelId)return
      setChannelMessages(current=>[...current.filter(item=>item.id!==m.id),m].sort((a,b)=>a.id-b.id))
      if(m.clientId&&m.senderId===userId)setChannelUnconfirmed(pending=>pending?.clientId===m.clientId?null:pending)
    }
    window.addEventListener('chatnet:group-channel-event',onChannelMessage)
    return()=>window.removeEventListener('chatnet:group-channel-event',onChannelMessage)
  },[groupId,activeChannelId,userId,setChannelMessages,setChannelUnconfirmed])

  async function saveMetadata() {
    if(!groupId||!canEdit||settingsBusy)return
    setSettingsBusy(true)
    try{
      const response=await updateCommunity(request,groupId,metadataDraft)
      const value=await response.json().catch(()=>null) as CommunityMetadata|null
      if(!response.ok||!value)throw new Error('Không cập nhật được thông tin nhóm.')
      setMetadata(value)
      notify('Đã lưu thông tin cộng đồng.')
    }catch(e){notify(e instanceof Error?e.message:'Không lưu được thông tin nhóm.')}
    finally{setSettingsBusy(false)}
  }
  async function savePreferences() {
    if(!groupId||settingsBusy)return
    setSettingsBusy(true)
    try{
      const response=await saveNotificationSettings(request,groupId,preferences)
      if(!response.ok)throw new Error('Không lưu được tùy chọn thông báo.')
      setPreferences(await response.json() as NotificationPreferences)
      notify('Đã lưu tùy chọn thông báo.')
    }catch(e){notify(e instanceof Error?e.message:'Không thể lưu thông báo.')}
    finally{setSettingsBusy(false)}
  }
  async function refreshChannels(id:number) {
    const response=await listChannels(request,id)
    if(!response.ok)throw new Error('Không tải được kênh')
    const value=await response.json() as Channel[]
    setChannels(value)
  }
  async function createChannel(){
    if(!groupId||!canEdit||channelBusy||!newChannelName.trim())return
    setChannelBusy(true);setChannelError('')
    try{
      const response=await createGroupChannel(request,groupId,{name:newChannelName.trim(),description:newChannelDescription.trim()})
      const result=await response.json().catch(()=>null) as (Channel&{error?:string})|null
      if(!response.ok||!result?.id)throw new Error(result?.error||'Không tạo được kênh.')
      await refreshChannels(groupId)
      setNewChannelName('');setNewChannelDescription('')
      setActiveChannelId(result.id)
      notify('Đã tạo kênh mới.')
    }catch(e){setChannelError(e instanceof Error?e.message:'Không tạo được kênh.')}
    finally{setChannelBusy(false)}
  }
  async function renameChannel(channel:Channel){
    if(!groupId||channel.id===0||!canEdit)return
    const name=window.prompt('Đổi tên kênh',channel.name)
    if(name===null||!name.trim())return
    setChannelBusy(true)
    try{
      const response=await updateChannel(request,groupId,channel.id,{name:name.trim(),description:channel.description})
      if(!response.ok)throw new Error('Không đổi được tên kênh.')
      await refreshChannels(groupId)
      notify('Đã đổi tên kênh.')
    }catch{notify('Không đổi được tên kênh.')}
    finally{setChannelBusy(false)}
  }
  async function removeChannel(channel:Channel){
    if(!groupId||!canEdit||channel.id===0||!window.confirm('Xóa kênh trống "'+channel.name+'"?'))return
    setChannelBusy(true)
    try{
      const response=await deleteChannel(request,groupId,channel.id)
      if(!response.ok)throw new Error('Không thể xóa kênh chứa tin nhắn.')
      await refreshChannels(groupId)
      if(activeChannelId===channel.id)setActiveChannelId(0)
      notify('Đã xóa kênh.')
    }catch(e){notify(e instanceof Error?e.message:'Không thể xóa kênh.')}
    finally{setChannelBusy(false)}
  }
  async function sendChannelMessage(event:FormEvent) {
    event.preventDefault()
    if(!groupId||!activeChannelId||channelSendBusy)return
    const text=(channelUnconfirmed?.text||channelDraft).trim()
    if(!text)return
    const clientId=channelUnconfirmed?.clientId||crypto.randomUUID()
    setChannelSendBusy(true);setChannelError('')
    setChannelUnconfirmed({clientId,text})
    try{
      const response=await sendChannelMessageRequest(request,groupId,{text,clientId,channelId:activeChannelId})
      const result=await response.json().catch(()=>null) as Message|null
      if(!response.ok||!result?.id)throw new Error('Chưa xác nhận được tin nhắn, kiểm tra trước khi gửi lại.')
      setChannelMessages(current=>[...current.filter(m=>m.id!==result.id),result].sort((a,b)=>a.id-b.id))
      setChannelDraft('')
      setChannelUnconfirmed(null)
    }catch(e){setChannelError(e instanceof Error?e.message:'Không gửi được tin nhắn.')}
    finally{setChannelSendBusy(false)}
  }

  const shownGroups = groups.filter(g => g.type==='group' && g.name.toLocaleLowerCase('vi-VN').includes(query.toLocaleLowerCase('vi-VN')))
  const shownMembers = members.filter(m => (m.displayName + ' ' + m.username).toLocaleLowerCase('vi-VN').includes(memberQuery.toLocaleLowerCase('vi-VN')))
  const loadedMessages = selectedGroup ? messages.filter(m=>m.conversationId===selectedGroup.id) : []
  const displayedMessages = activeChannelId===0 ? loadedMessages : channelMessages
  const attachments = displayedMessages.flatMap(m=>m.attachments || [])
  const currentChannel = channels.find(channel=>channel.id===activeChannelId)
  const isAdmin = activeMember?.role==='owner'||activeMember?.role==='admin'
  function select(id: number, next: 'channel'|'manage') {
    setManageTab('members')
    setInviteOpen(false)
    setMenuId(null)
    onSelectGroup(id,next)
  }

  if (mode==='list') return <div className="cg-page" aria-label={trUi("feed.community")}>
    <div className="cg-card cg-list-head"><div><span className="cg-eyebrow"><Users size={16}/>CỘNG ĐỒNG Sovo</span><h2>{trUi("feed.community")}</h2><p>Khám phá và kết nối với những cộng đồng bạn quan tâm.</p></div><button type="button" className="cg-primary" onClick={onCreate}><Plus size={18}/>{trUi("chat.communityCreate")}</button></div>
    <div className="cg-list-grid"><section className="cg-card cg-list-card">
      <header className="cg-card-head"><h3>{trUi("feed.yourCommunities")}</h3><small>{shownGroups.length} nhóm đã tham gia</small></header>
      <label className="cg-search"><Search size={18}/><input type="search" value={query} onChange={e=>setQuery(e.target.value)} placeholder={trUi("chat.groupSearch")} aria-label={trUi("common.ui.findGroup")}/></label>
      <div className="cg-group-list">{shownGroups.map(group=><div className="cg-group-row" key={group.id}>
        <span className="cg-group-icon"><Users size={23}/></span><div><strong>{group.name}</strong><small>{group.memberCount} thành viên · {group.unreadCount} tin chưa đọc</small><p>{conversationPreview(group.lastMessage, trUi('chat.stickerLabel'))||'Bắt đầu trao đổi với nhóm của bạn.'}</p></div>
        <button type="button" className="cg-secondary" onClick={()=>select(group.id,'manage')}><Settings size={16}/>Quản trị</button>
        <button type="button" className="cg-primary" onClick={()=>select(group.id,'channel')}>Thảo luận<ArrowRight size={16}/></button>
      </div>)}{shownGroups.length===0&&<p className="cg-empty">{query?'Không tìm thấy nhóm phù hợp.':'Chưa có nhóm. Hãy tạo cộng đồng mới hoặc tải thêm.'}</p>}</div>
      {hasMore&&<button type="button" className="cg-secondary" disabled={loadingMore} onClick={onLoadMore}>{trUi("chat.moreConversations")}</button>}
    </section><aside className="cg-card cg-list-aside"><ShieldCheck size={32}/><h3>Khám phá cộng đồng công khai</h3><p>Tìm và tham gia các cộng đồng phù hợp. Nhóm yêu cầu phê duyệt sẽ cần quản trị viên đồng ý.</p>
      <div className="cg-public-list">
        {publicGroups.filter(g=>!groups.some(group=>group.id===g.id)).map(g=><article key={g.id} className="cg-public-entry">
          <strong>{g.name}</strong><small>{g.topic||trUi("feed.community")} · {g.memberCount} thành viên</small>
          <p>{g.description||'Cộng đồng công khai trên Sovo.'}</p>
          <button type="button" className="cg-secondary" disabled={joiningId!==null} onClick={()=>void joinPublic(g.id)}><UserPlus size={15}/>Tham gia</button>
        </article>)}
        {!publicLoading&&!publicGroups.length&&<p className="cg-muted">Chưa tìm thấy nhóm công khai.</p>}

      </div>
      <button type="button" className="cg-secondary" onClick={onCreate}>{trUi("chat.newGroup")}<ArrowRight size={16}/></button>
    </aside></div>
  </div>

  if (!selectedGroup) return <div className="cg-page"><div className="cg-card cg-empty">Không tìm thấy nhóm. <button type="button" className="cg-secondary" onClick={()=>onMode('list')}>{trUi("common.backToList")}</button></div></div>

  if (mode==='manage') return <div className="cg-page cg-management" aria-label={trUi("chat.groupAdmin")}>
    <header className="cg-card cg-group-banner"><span className="cg-group-icon"><Users size={26}/></span><div><h2>{selectedGroup.name}</h2><p>{metadata?.visibility==='public'?trUi("chat.groupPublic"):trUi("chat.groupPrivate")} · {selectedGroup.memberCount} thành viên</p></div><button type="button" className="cg-secondary" onClick={()=>onMode('list')}><ArrowLeft size={17}/>{trUi("common.list")}</button>
      {canInvite&&<button className="cg-primary" type="button" onClick={()=>{setManageTab('members');setInviteOpen(true)}}><Plus size={17}/>{trUi("chat.inviteMembers")}</button>}</header>
    <div className="cg-admin-grid">
      <nav className="cg-card cg-admin-nav" aria-label={trUi("chat.groupAdmin")}>
        {([['members','Thành viên',Users],['details','Thông tin cộng đồng',PencilLine],['permissions','Quyền quản trị',ShieldCheck],['requests','Yêu cầu tham gia',Clock3],['rules','Nội quy nhóm',FileText],['notifications','Thông báo',Bell],['files','Tệp đã chia sẻ',ImageIcon],['activity','Nhật ký hoạt động',Settings]] as const).map(([id,label,Icon])=>
          <button type="button" key={id} className={manageTab===id?'active':''} aria-current={manageTab===id?'page':undefined} onClick={()=>{setManageTab(id);setInviteOpen(false)}}><Icon size={19}/>{label}</button>)}
        <button type="button" onClick={()=>onMode('channel')}><MessageCircle size={19}/>Vào trò chuyện</button>
      </nav>
      <section className="cg-card cg-admin-content">
        {manageTab==='members'&&<><h2>{trUi("chat.members")}</h2><p className="cg-muted">{members.length} người · {members.filter(m=>m.role!=='member').length} quản trị viên</p>
          {inviteOpen&&canInvite&&<div className="cg-invite-form"><h3>Mời bạn bè vào nhóm</h3>
            <label className="cg-search"><Search size={17}/><input type="search" aria-label={trUi("common.ui.inviteFriends")} value={inviteSearch} onChange={e=>setInviteSearch(e.target.value)} placeholder={trUi("common.ui.inviteNonMembers")}/></label>
            <div className="cg-invite-options">{inviteCandidates.map(friend=><label key={friend.id}><input type="checkbox" checked={inviteSelection.includes(friend.id)} onChange={()=>setInviteSelection(v=>v.includes(friend.id)?v.filter(id=>id!==friend.id):[...v,friend.id])}/>{nameOf(friend)}</label>)}{!inviteCandidates.length&&<p className="cg-muted">Không còn bạn phù hợp để mời.</p>}</div>
            <button type="button" className="cg-primary" disabled={groupBusy||!inviteSelection.length} onClick={onInvite}><UserPlus size={16}/>Mời ({inviteSelection.length})</button><button type="button" className="cg-secondary" onClick={()=>setInviteOpen(false)}>{trUi("common.close")}</button>
          </div>}
          <label className="cg-search"><Search size={18}/><input type="search" aria-label={trUi("chat.groupMembersSearch")} placeholder={trUi("chat.memberSearch")} value={memberQuery} onChange={e=>setMemberQuery(e.target.value)}/></label>
          <div className="cg-members-list">{shownMembers.map(member=><article className="cg-member-row" key={member.id}>
            <button type="button" className="cg-member-info" onClick={()=>onOpenMember(member.username)}><UserAvatar username={member.username} name={nameOf(member)} className="avatar cg-avatar" online={member.online}/><span><strong>{member.id===userId?myName:nameOf(member)}</strong><small>{member.role==='owner'?trUi("chat.owner"):member.role==='admin'?trUi("chat.admin"):trUi("chat.members")}</small></span></button>
            {member.role==='owner'&&<span className="cg-owner-label">{trUi("chat.owner")}</span>}
            <div className="cg-menu-wrap"><button type="button" aria-label={'Tùy chọn '+nameOf(member)} aria-expanded={menuId===member.id} onClick={()=>setMenuId(v=>v===member.id?null:member.id)}><MoreHorizontal size={20}/></button>
              {menuId===member.id&&<div className="cg-pop-menu" role="menu">
                <button role="menuitem" type="button" onClick={()=>{setMenuId(null);onOpenMember(member.username)}}>{trUi("chat.viewProfile")}</button>
                {canManage&&member.role!=='owner'&&<>
                  <button role="menuitem" type="button" disabled={groupBusy} onClick={()=>{setMenuId(null);void onChangeRole(member,member.role==='admin'?'member':'admin')}}>{member.role==='admin'?'Gỡ quản trị':'Cấp quyền quản trị'}</button>
                  {activeMember?.role==='owner'&&<button role="menuitem" disabled={groupBusy} type="button" onClick={()=>{setMenuId(null);void onChangeRole(member,'owner')}}>{trUi("chat.transferOwner")}</button>}
                  <button role="menuitem" disabled={groupBusy} type="button" onClick={()=>{setMenuId(null);void onRemoveMember(member)}}>{trUi("chat.removeMember")}</button>
                </>}
                {member.id===userId&&<button role="menuitem" type="button" disabled={groupBusy} onClick={()=>{setMenuId(null);void onRemoveMember(member)}}>{trUi("chat.leaveGroup")}</button>}
              </div>}</div>
          </article>)}{!members.length&&<p className="cg-muted">Chưa có thành viên để hiển thị.</p>}</div>
        </>}
        {manageTab==='details'&&<><h2>{trUi("chat.communityInfo")}</h2><p className="cg-muted">Mô tả và chủ đề được lưu vào PostgreSQL.</p>
          <div className="cg-admin-edit">
            <label>{trUi("common.description")}<textarea aria-label={trUi("chat.communityDescription")} maxLength={500} rows={4} disabled={!canEdit||settingsBusy} value={metadataDraft.description} onChange={e=>setMetadataDraft(v=>({...v,description:e.target.value}))}/></label>
            <label>{trUi("common.topic")}<input aria-label={trUi("chat.communityTopic")} maxLength={100} disabled={!canEdit||settingsBusy} value={metadataDraft.topic} onChange={e=>setMetadataDraft(v=>({...v,topic:e.target.value}))}/></label>
            <label>{trUi("common.access")}<select aria-label={trUi("chat.communityAccess")} disabled={!canEdit||settingsBusy} value={metadataDraft.visibility} onChange={e=>setMetadataDraft(v=>({...v,visibility:e.target.value as 'private'|'public'}))}><option value="private">{trUi("common.private")}</option><option value="public">{trUi("common.public")}</option></select></label>
            {canEdit&&<button type="button" className="cg-primary" disabled={settingsBusy} onClick={()=>void saveMetadata()}><Check size={17}/>{trUi("chat.saveInfo")}</button>}
          </div>
        </>}
        {(['permissions','requests','activity'] as ManageTab[]).includes(manageTab)&&<>
          <h2>{manageTab==='permissions'?trUi("chat.adminRights"):manageTab==='requests'?trUi("chat.joinRequests"):trUi("chat.activityLog")}</h2>
          {activeMember&&isAdmin?<GroupGovernancePanel key={selectedGroup.id} conversationId={selectedGroup.id} role={activeMember.role} section={manageTab as 'permissions' | 'requests' | 'activity'} request={request} notify={notify} onMembersChanged={onMembersChanged}/>:<p className="cg-muted">Chỉ chủ nhóm hoặc quản trị viên được truy cập mục này.</p>}
        </>}
        {manageTab==='files'&&<><h2>{trUi("chat.sharedFiles")}</h2><p className="cg-muted">Tệp trong tin nhắn nhóm đã tải.</p>{attachments.length?<MediaAttachmentsView items={attachments}/>:<p className="cg-empty">Chưa có tệp đính kèm.</p>}</>}
        {manageTab==='rules'&&<><h2>{trUi("chat.groupRules")}</h2><p className="cg-muted">Các thành viên được xem nội quy; chủ nhóm và quản trị viên được quyền chỉnh sửa.</p>
          <div className="cg-admin-edit"><label>Nội quy<textarea aria-label={trUi("chat.communityRules")} rows={10} maxLength={5000} disabled={!canEdit||settingsBusy} value={metadataDraft.rules} onChange={e=>setMetadataDraft(v=>({...v,rules:e.target.value}))}/></label>
            {canEdit&&<button className="cg-primary" type="button" disabled={settingsBusy} onClick={()=>void saveMetadata()}><Check size={17}/>{trUi("chat.saveRules")}</button>}</div>
        </>}
        {manageTab==='notifications'&&<><h2>{trUi("chat.groupNotice")}</h2><p className="cg-muted">Tùy chọn riêng cho tài khoản của bạn, được đồng bộ qua backend.</p>
          <div className="cg-admin-edit cg-pref-edit">
            <label><input type="checkbox" checked={preferences.messageNotifications} onChange={e=>setPreferences(v=>({...v,messageNotifications:e.target.checked}))}/>Thông báo tin nhắn nhóm</label>
            <label><input type="checkbox" checked={preferences.mentionNotifications} onChange={e=>setPreferences(v=>({...v,mentionNotifications:e.target.checked}))}/>Thông báo khi được nhắc đến</label>
            <button className="cg-primary" type="button" disabled={settingsBusy} onClick={()=>void savePreferences()}><Check size={17}/>Lưu thông báo</button>
          </div>
        </>}
      </section>
      <aside className="cg-card cg-admin-right"><h3><ShieldCheck size={22}/>{trUi("chat.adminRights")}</h3><p className="cg-muted">{trUi("chat.currentRole") + ' '}{activeMember?.role==='owner'?trUi("chat.owner"):activeMember?.role==='admin'?trUi("chat.admin"):trUi("chat.members")}</p>
        {['Đổi tên nhóm','Duyệt thành viên mới','Mời thành viên','Ghim tin nhắn','Quản lý kênh riêng'].map((label,index)=>{
          const allowed=index===0?canEdit:index===1?canManage:index===2?canInvite:index===3?canManage:canEdit
          return <div className="cg-right-permission" key={label}><span className={allowed?'yes':''}>{allowed?<Check size={15}/>:<X size={15}/>}</span>{label}</div>
        })}
        {canEdit&&<button className="cg-secondary" type="button" onClick={onRename}><PencilLine size={16}/>{trUi("chat.renameGroup")}</button>}
      </aside>
    </div>
  </div>

  return <div className="cg-page cg-channel" aria-label={trUi("common.ui.groupChannels")}>
    <div className="cg-channel-grid">
      <aside className="cg-card cg-channel-nav"><div className="cg-channel-heading"><h2>{selectedGroup.name}</h2><p>{selectedGroup.memberCount} thành viên · {metadata?.visibility==='public'?trUi("chat.groupPublic"):trUi("chat.groupPrivate")}</p></div>
        <small className="cg-section-label">KÊNH THẢO LUẬN</small><button type="button" className={'cg-channel-link'+(activeChannelId===0?' active':'')} onClick={()=>setActiveChannelId(0)}><MessageCircle size={19}/>{trUi("chat.generalDiscussion")}</button>
        <small className="cg-section-label">KÊNH CON</small>
        {channels.filter(c=>c.id!==0).map(channel=><div key={channel.id} className="cg-channel-option">
          <button type="button" className={'cg-channel-link'+(activeChannelId===channel.id?' active':'')} onClick={()=>setActiveChannelId(channel.id)}><MessageCircle size={17}/>{channel.name}</button>
          {canEdit&&<span><button type="button" title={trUi("chat.renameChannel")} aria-label={'Đổi tên kênh '+channel.name} disabled={channelBusy} onClick={()=>void renameChannel(channel)}><PencilLine size={14}/></button>
          <button type="button" title={trUi("common.ui.deleteEmptyChannel")} aria-label={'Xóa kênh '+channel.name} disabled={channelBusy} onClick={()=>void removeChannel(channel)}><X size={14}/></button></span>}
        </div>)}
        {canEdit&&<form className="cg-channel-create" onSubmit={e=>{e.preventDefault();void createChannel()}}>
          <input aria-label={trUi("chat.channelNameNew")} maxLength={80} value={newChannelName} onChange={e=>setNewChannelName(e.target.value)} placeholder={trUi("chat.channelNameNew")}/>
          <input aria-label={trUi("chat.channelDescriptionNew")} maxLength={500} value={newChannelDescription} onChange={e=>setNewChannelDescription(e.target.value)} placeholder={trUi("common.ui.optionalDescription")}/>
          <button type="submit" className="cg-secondary" disabled={!newChannelName.trim()||channelBusy}><Plus size={15}/>{trUi("chat.createChannel")}</button>
        </form>}
        <small className="cg-section-label">THÀNH VIÊN TRỰC TUYẾN</small><div className="cg-online-list">{members.filter(m=>m.online).slice(0,8).map(member=><button type="button" key={member.id} onClick={()=>onOpenMember(member.username)}><UserAvatar username={member.username} name={nameOf(member)} className="avatar cg-small-avatar" online/>{nameOf(member)}</button>)}
          {!members.some(m=>m.online)&&<p className="cg-muted">Không có trạng thái online mới.</p>}</div>
        <button type="button" className="cg-secondary cg-bottom-link" onClick={()=>onMode('list')}><ArrowLeft size={16}/>{trUi("chat.groupList")}</button>
      </aside>
      <section className="cg-center">
        <header className="cg-card cg-channel-title"><div><h3><Users size={22}/> # {currentChannel?.name||trUi("chat.generalDiscussion")}</h3><p>{currentChannel?.description||'Trao đổi của '+selectedGroup.name}</p></div><button type="button" aria-label={trUi("chat.groupVideoCall")} onClick={()=>onCall(selectedGroup.id)}><Video size={21}/></button></header>
        <div className="cg-chat-messages" role="log" aria-label={trUi("chat.groupMessages")}>{displayedMessages.map(message=><article className={'cg-message'+(message.senderId===userId?' mine':'')} key={message.id}>
          {message.senderId!==userId&&<UserAvatar username={message.sender} name={message.senderDisplayName||message.sender} className="avatar cg-small-avatar"/>}
          <div><strong>{message.senderDisplayName||message.sender}</strong><p>{message.deleted?trUi("chat.recalled"):message.text||'Tin nhắn có tệp đính kèm'}</p>
            {!message.deleted&&message.attachments?.length?<MediaAttachmentsView items={message.attachments}/>:null}
            <small>{new Date(message.createdAt).toLocaleTimeString('vi-VN',{hour:'2-digit',minute:'2-digit'})}</small></div>
        </article>)}
        {activeChannelId===0&&pendingMessages.filter(item=>item.conversationId===selectedGroup.id).map(item=><article className="cg-message mine cg-message-pending" key={item.clientId}><div>
          <strong>Bạn · tin đang chờ</strong><p>{item.text||'Tệp đính kèm đang gửi'}</p>
          {(item.status==='failed'||!chatOnline)&&<small>{item.status==='failed'?item.error||trUi("chat.messageSendFailed"):trUi("chat.waitingNetwork")}</small>}
          {item.status==='failed'&&<button type="button" onClick={onRetryPending}>{trUi("common.resend")}</button>}
        </div></article>)}
        {activeChannelId!==0&&channelUnconfirmed&&<article className="cg-message mine cg-message-pending"><div><strong>Bạn · Chờ xác nhận</strong><p>{channelUnconfirmed.text}</p><button type="button" disabled={channelSendBusy} onClick={()=>void sendChannelMessage({preventDefault(){}} as FormEvent)}>Gửi lại cùng mã tin</button></div></article>}
        {!displayedMessages.length&&!channelUnconfirmed&&(activeChannelId!==0||!pendingMessages.some(item=>item.conversationId===selectedGroup.id))&&<p className="cg-empty">{trUi("chat.noMessages")}</p>}</div>
        <form className="cg-card cg-chat-form" onSubmit={activeChannelId===0?onSend:sendChannelMessage}><label htmlFor="cg-chat-text">Nhắn tin cho # {currentChannel?.name||trUi("chat.generalDiscussion")}</label><textarea id="cg-chat-text" rows={2} value={activeChannelId===0?messageText:channelDraft} onChange={e=>activeChannelId===0?onMessageText(e.target.value):(setChannelDraft(e.target.value),setChannelUnconfirmed(null))} onKeyDown={e=>{if(!shouldSendChatOnEnter(e.nativeEvent))return;e.preventDefault();e.currentTarget.form?.requestSubmit()}} placeholder={trUi("chat.messagePlaceholder")}/>
          {channelError&&<p className="cg-error" role="alert">{channelError}</p>}
          <div><button className="cg-secondary" type="button" onClick={onOpenFullChat}><Plus size={17}/>Tệp, trả lời, ghim (chat chung)</button><button type="submit" className="cg-primary" disabled={activeChannelId===0?!canSend:channelSendBusy||(!channelDraft.trim()&&!channelUnconfirmed)}><Send size={16}/>{trUi("common.send")}</button></div></form>
      </section>
      <aside className="cg-card cg-channel-info"><h3>{trUi("chat.channelInfo")}</h3><hr/><h4>{trUi("common.description")}</h4><p>{currentChannel?.description||metadata?.description||'Thảo luận chung của nhóm '+selectedGroup.name}</p><h4>{trUi("common.topic")}</h4><p>{metadata?.topic||'Chưa có chủ đề'}</p>
        <h4>{trUi("chat.members")}</h4><div className="cg-channel-avatars">{members.slice(0,6).map(member=><UserAvatar key={member.id} username={member.username} name={nameOf(member)} className="avatar cg-small-avatar"/>)}</div>
        <button type="button" className="cg-secondary" onClick={()=>onMode('manage')}><Users size={16}/>{trUi("chat.memberList")}</button>
        <h4>{trUi("chat.sharedDocuments")}</h4>{attachments.length?<MediaAttachmentsView items={attachments.slice(0,4)}/>:<p>Chưa có tệp được tải.</p>}
        <button type="button" className="cg-secondary cg-bottom-link" onClick={()=>onMode('manage')}><Settings size={16}/>{trUi("chat.manageGroup")}</button>
      </aside>
    </div>
  </div>
}