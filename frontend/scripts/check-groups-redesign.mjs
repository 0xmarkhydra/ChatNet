import assert from 'node:assert/strict'
import { fileURLToPath } from 'node:url'
import { dirname, resolve } from 'node:path'
import { mkdir } from 'node:fs/promises'
import { chromium } from 'playwright'
import { createServer } from 'vite'
import { createServer as createPortProbe } from 'node:net'

const targetArg = process.argv.find(arg => arg.startsWith('--target-root='))
const root = targetArg ? resolve(targetArg.slice('--target-root='.length)) : resolve(dirname(fileURLToPath(import.meta.url)), '..')
const port = await new Promise((resolvePort, reject) => {
  const probe = createPortProbe()
  probe.once('error', reject)
  probe.listen(0, '127.0.0.1', () => {
    const {port: value} = probe.address()
    probe.close(() => resolvePort(value))
  })
})
const vite = await createServer({ root, configFile: resolve(root,'vite.config.ts'), logLevel:'error', server:{host:'127.0.0.1',port,strictPort:true} })
let browser
try {
  await vite.listen()
  const origin = 'http://127.0.0.1:' + vite.httpServer.address().port
  browser = await chromium.launch({channel:'chrome',headless:true})
  const context = await browser.newContext({viewport:{width:1478,height:920},serviceWorkers:'block'})
  const session = { token:'mock.'+Buffer.from(JSON.stringify({exp:4102444800})).toString('base64url')+'.signed',
    refreshToken:'r'.repeat(43),sessionId:'groups-redesign-test',
    user:{id:1,username:'tester',displayName:'Tài khoản của tôi',email:'test@example.invalid'} }
  await context.addInitScript(data=>localStorage.setItem('chatnet-session',JSON.stringify(data)),session)
  const group=(id,name,count=3)=>({id,type:'group',name,memberCount:count,avatarMembers:['linhanh','david','tester'],unreadCount:1,lastMessage:'Tin nhắn trước',lastMessageAt:'2026-11-06T09:30:00Z',online:true,createdAt:'2026-11-01T09:30:00Z'})
  const groups=[group(91,'Team ChatNet'), group(92,'Nhóm thiết kế',5),
    {id:93,type:'direct',name:'Linh Anh',otherUsername:'linhanh',otherUserId:2,
      memberCount:2,unreadCount:0,lastMessage:'Chào bạn',lastMessageAt:'2026-11-06T09:15:00Z',
      online:true,createdAt:'2026-11-01T09:30:00Z'}]
  groups[0].hasTopics=true
  groups[0].categoryId=5
  groups[2].categoryId=5
  const friends=[
    {id:2,username:'linhanh',displayName:'Linh Anh',status:'accepted',online:true,updatedAt:'2026-11-06'},
    {id:3,username:'david',displayName:'David Chen',status:'accepted',online:true,updatedAt:'2026-11-06'},
    {id:4,username:'phuong',displayName:'Phương Linh',status:'accepted',online:true,updatedAt:'2026-11-06'},
  ]
  const members=[{id:1,username:'tester',displayName:'Tài khoản của tôi',role:'owner',online:true},
    {id:2,username:'linhanh',displayName:'Linh Anh',role:'admin',online:true},
    {id:3,username:'david',displayName:'David Chen',role:'member',online:false}]
  const personalProfile={username:'tester',displayName:'Tài khoản của tôi',avatarSet:false,coverSet:false,updatedAt:'2026-11-06'}
  const personalPhotoUpdates=[]
  const groupSettings={requireApproval:true,adminCanInvite:true,adminCanApprove:true,adminCanEditInfo:true}
  const profile={id:91,name:'Team ChatNet',description:'Cộng đồng kỹ thuật',topic:'Công nghệ',rules:'Tôn trọng mọi thành viên',visibility:'private',memberCount:3}
  const groupPhotoUpdates=[]
  let groupPhotoCapabilityEnabled=true
  const mockAvatar='data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScL/nwAAAABJRU5ErkJggg=='
  const channels=[
    {id:0,conversationId:91,name:'Thảo luận chung',description:'Kênh mặc định',unreadCount:2,lastMessage:'Tin nhắn trong thảo luận chung',lastMessageAt:'2026-11-11T09:08:00Z'},
    {id:202,conversationId:91,name:'Thiết kế giao diện',description:'Trao đổi về UI/UX',unreadCount:3,lastMessage:'Cập nhật bản thiết kế mới',lastMessageAt:'2026-11-11T09:09:00Z'},
  ]
  groups[0].unreadCount=channels.reduce((count,channel)=>count+channel.unreadCount,0)
  let channelUnreadMetricsEnabled = true
  const prefs={messageNotifications:true,mentionNotifications:true}
  const payloads=[]
  const sampleMsg={id:44,conversationId:91,senderId:2,sender:'linhanh',senderDisplayName:'Linh Anh',
    text:'Chào mọi người, đây là nhóm ChatNet.',createdAt:'2026-11-06T09:30:00Z',attachments:[],reactions:[]}
  const calls=[]
  let legacySharedResponse = false
  const channelMessages=[]
  const json=data=>({status:200,headers:{'access-control-allow-origin':'*','access-control-allow-headers':'*'},contentType:'application/json',body:JSON.stringify(data)})
  await context.route(url=>url.pathname.startsWith('/api/') || (url.hostname==='localhost' && url.port==='8080'),async route=>{
    const req=route.request();const url=new URL(req.url());const path=url.pathname;const method=req.method()
    calls.push(method+' '+path)
    if(method==='OPTIONS')return route.fulfill({status:204,headers:{'access-control-allow-origin':'*','access-control-allow-methods':'*','access-control-allow-headers':'*'}})
    // Match profile API contracts: highlights is an array, note is nullable.
    if(path==='/api/stories/highlights'&&method==='GET')return route.fulfill(json([]))
    if(path==='/api/profile/note'&&method==='GET')return route.fulfill(json({note:null}))
    if(path==='/api/preferences'&&method==='GET')return route.fulfill(json({autoTranslate:false,targetLanguage:'vi',appLocale:'vi'}))
    if(path==='/api/i18n/bundle'&&method==='GET')return route.fulfill(json({locale:'vi',version:'mock',messages:{},cache:'hit'}))
    if(path.endsWith('/e2ee/status')&&method==='GET')return route.fulfill(json({mode:'legacy',epoch:0,autoEnabled:false}))
    if(path==='/api/events')return route.fulfill({status:200,headers:{'access-control-allow-origin':'*'},contentType:'text/event-stream',body:': ready\n\n'})
    if(path==='/api/media/presign'&&method==='POST'){
      const body=JSON.parse(req.postData()||'{}')
      assert.equal(body.scope,'profile')
      return route.fulfill(json({uploadUrl:'http://localhost:8080/_mock_upload_group_image',
        storageRef:'s3://mock/chatnet/profile/1/avatar.png',key:'avatar.png',
        kind:'image',expiresAt:'2099-01-01T00:00:00Z',downloadUrl:mockAvatar}))
    }
    if(path==='/_mock_upload_group_image'&&method==='PUT')return route.fulfill({
      status:200,headers:{'access-control-allow-origin':'*','access-control-allow-methods':'PUT','access-control-allow-headers':'*'},body:''
    })
    if(path==='/api/profile/media'&&method==='PUT'){
      const data=JSON.parse(req.postData()||'{}');personalPhotoUpdates.push(data)
      personalProfile[data.kind==='avatar'?'avatarSet':'coverSet']=!!data.attachment
      personalProfile.updatedAt=new Date(Date.now()+personalPhotoUpdates.length*1000).toISOString()
      return route.fulfill(json(personalProfile))
    }
    if(path==='/api/conversations/91/avatar'&&method==='GET'){
      return route.fulfill(groupPhotoCapabilityEnabled?json({canUpdateAvatar:true}):
        {status:404,contentType:'text/plain',body:'Not Found'})
    }
    if(path==='/api/conversations/91/avatar'&&method==='PUT'){
      const body=JSON.parse(req.postData()||'{}');groupPhotoUpdates.push(body)
      const photo=body.attachment ? mockAvatar : ''
      groups[0].avatarUrl=photo||undefined
      return route.fulfill(json({conversationId:91,avatarUrl:photo,avatarSet:!!photo}))
    }
    if(path==='/api/conversation-categories'&&method==='GET')return route.fulfill(json([{id:5,name:'Công việc',color:'orange'}]))
    if(path==='/api/conversations/groups'&&method==='POST'){
      const body=JSON.parse(req.postData()||'{}');payloads.push(body)
      const created=group(120,body.name,1+body.usernames.length);created.unreadCount=0
      groups.unshift(created)
      return route.fulfill(json(created))
    }
    if(path==='/api/groups/public'&&method==='GET')return route.fulfill(json([{id:150,name:'Cộng đồng công khai',description:'Cộng đồng mở',topic:'Thiết kế',visibility:'public',memberCount:12}]))
    if(path==='/api/groups/150/join'&&method==='POST')return route.fulfill(json({conversationId:150,status:'pending'}))
    if(path==='/api/conversations/91/community'&&method==='GET')return route.fulfill(json(profile))
    if(path==='/api/conversations/91/community'&&method==='PATCH'){Object.assign(profile,JSON.parse(req.postData()||'{}'));payloads.push({...profile});return route.fulfill(json(profile))}
    if(path==='/api/conversations/120/community'&&method==='GET')return route.fulfill(json({id:120,name:'Sovo Product Community',description:'Chia sẻ ý tưởng và sản phẩm',topic:'',rules:'',visibility:'public',memberCount:3}))
    if(path.endsWith('/notification-settings')&&method==='GET')return route.fulfill(json(prefs))
    if(path.endsWith('/notification-settings')&&method==='PUT'){Object.assign(prefs,JSON.parse(req.postData()||'{}'));return route.fulfill(json(prefs))}
    if(path==='/api/conversations/91/shared'&&method==='GET') {
      if(legacySharedResponse)return route.fulfill(json({items:[]}))
      const kind=url.searchParams.get('kind')
      if(kind==='files')return route.fulfill(json({items:[{
        id:810,sender:'linhanh',createdAt:'2026-11-11T09:00:00Z',text:'',
        attachments:[{id:610,kind:'file',name:'Tài liệu nhóm.pdf',url:'https://example.com/file.pdf',
          storageRef:'mock-file',sizeBytes:12000,contentType:'application/pdf'}],
      }]}))
      if(kind==='links')return route.fulfill(json({items:[{
        id:811,sender:'linhanh',createdAt:'2026-11-11T09:00:00Z',text:'https://example.com/group',
        attachments:[],
      }]}))
      const media=Array.from({length:4},(_,index)=>({
        id:800+index,text:'',sender:'linhanh',createdAt:'2026-11-11T09:00:00Z',
        attachments:[{id:500+index,kind:'image',name:'Ảnh '+(index+1)+'.png',url:mockAvatar,
          storageRef:'mock-'+index,sizeBytes:68,contentType:'image/png'}],
      }))
      return route.fulfill(json({items:media}))
    }
    if(path.startsWith('/api/conversations/91/channels/')&&path.endsWith('/notifications')&&method==='GET'){
      const id=Number(path.split('/')[5]);return route.fulfill(json({muted:channels.find(ch=>ch.id===id)?.muted===true}))
    }
    if(path.startsWith('/api/conversations/91/channels/')&&path.endsWith('/notifications')&&method==='PUT'){
      const id=Number(path.split('/')[5]);const body=JSON.parse(req.postData()||'{}')
      const selected=channels.find(ch=>ch.id===id);if(selected)selected.muted=body.muted
      return route.fulfill(json({muted:body.muted}))
    }
    if(path==='/api/conversations/91/channels'&&method==='GET')return route.fulfill(json(channelUnreadMetricsEnabled
      ? channels : channels.map(({unreadCount, ...channel})=>channel)))
    if(path==='/api/conversations/91/channels'&&method==='POST'){const body=JSON.parse(req.postData()||'{}');const c={id:201,conversationId:91,...body,unreadCount:0,lastMessage:''};channels.push(c);return route.fulfill(json(c))}
    if(path==='/api/conversations/91/channel-read'&&method==='POST'){
      const body=JSON.parse(req.postData()||'{}')
      const ch=channels.find(value=>value.id===body.channelId)
      if(ch)ch.unreadCount=0
      groups[0].unreadCount=channels.reduce((count,channel)=>count+channel.unreadCount,0)
      return route.fulfill(json({conversationId:91,channelId:body.channelId,lastReadMessageId:999}))
    }
    if(path==='/api/conversations/120/channels'&&method==='GET')return route.fulfill(json([{id:0,conversationId:120,name:'Thảo luận chung',description:'Kênh mặc định'}]))
    if(path==='/api/conversations/92/channels'&&method==='GET')return route.fulfill(json([{id:0,conversationId:92,name:'Thảo luận chung',description:'Kênh mặc định',unreadCount:0,lastMessage:''}]))
    if(path==='/api/conversations/92/channel-read'&&method==='POST')return route.fulfill(json({conversationId:92,channelId:0,lastReadMessageId:0}))
    if(path==='/api/conversations/91/channels/201'&&method==='PATCH'){Object.assign(channels[1],JSON.parse(req.postData()||'{}'));return route.fulfill(json(channels[1]))}
    if(path==='/api/conversations/91/channels/201'&&method==='DELETE'){channels.pop();return route.fulfill(json({ok:true}))}
    if(path==='/api/conversations/91/members'&&method==='GET')return route.fulfill(json(members))
    if(path==='/api/conversations/120/members'&&method==='GET')return route.fulfill(json([{id:1,username:'tester',displayName:'Tài khoản của tôi',role:'owner',online:true}]))
    if(path==='/api/conversations/92/members'&&method==='GET')return route.fulfill(json(members))
    if(path.endsWith('/pins')&&method==='GET')return route.fulfill(json([]))
    if(path.endsWith('/activities')&&method==='GET')return route.fulfill(json([]))
    if(path.endsWith('/group-settings')&&method==='GET')return route.fulfill(json(groupSettings))
    if(path.endsWith('/group-settings')&&method==='PATCH')return route.fulfill(json({...groupSettings,...JSON.parse(req.postData()||'{}')}))
    if(path.endsWith('/join-requests')&&method==='GET')return route.fulfill(json([]))
    if(path.endsWith('/invites')&&method==='GET')return route.fulfill(json([]))
    if(path.endsWith('/admin-audit')&&method==='GET')return route.fulfill(json([]))
    if(path==='/api/conversations/91/members/3'&&method==='PATCH')return route.fulfill(json({}))
    if(path==='/api/conversations/91/members'&&method==='POST')return route.fulfill(json({}))
    if(path==='/api/conversations/91/messages'&&method==='GET'&&url.searchParams.get('limit')==='200') {
      const legacyItems=[
        {id:815,sender:'linhanh',text:'https://example.com/group',createdAt:'2026-11-11T09:00:00Z',attachments:[]},
        {id:814,sender:'linhanh',text:'',createdAt:'2026-11-11T09:00:00Z',attachments:[
          {id:612,kind:'video',name:'Video trong nhóm.mp4',url:mockAvatar,storageRef:'mock-video',sizeBytes:99,contentType:'video/mp4'}]},
        {id:813,sender:'linhanh',text:'',createdAt:'2026-11-11T09:00:00Z',attachments:[
          {id:611,kind:'file',name:'Tài liệu nhóm.pdf',url:'https://example.com/file.pdf',storageRef:'mock-file',sizeBytes:12000,contentType:'application/pdf'}]},
        {id:812,sender:'linhanh',text:'',createdAt:'2026-11-11T09:00:00Z',attachments:[
          {id:610,kind:'image',name:'Ảnh cũ.png',url:mockAvatar,storageRef:'mock-image',sizeBytes:68,contentType:'image/png'}]},
      ]
      return route.fulfill(json(url.searchParams.has('before')?[]:legacyItems))
    }
    if(path.includes('/messages')&&method==='GET')return route.fulfill(json(url.searchParams.get('channelId')==='201'?channelMessages:url.searchParams.get('channelId')==='202'?[{...sampleMsg,id:47,channelId:202,text:'Cập nhật bản thiết kế mới'}]:path.includes('/91/')?[sampleMsg]:[]))
    if(path.includes('/messages')&&method==='POST'){
      const body=JSON.parse(req.postData()||'{}');payloads.push(body)
      const message={...sampleMsg,id:65+payloads.length,senderId:1,sender:'tester',channelId:body.channelId||0,clientId:body.clientId,text:body.text}
      if(body.channelId===201)channelMessages.push(message)
      return route.fulfill(json(message))
    }
    if(path==='/api/conversations'&&method==='GET'){
      const id=url.searchParams.get('id')
      const type=url.searchParams.get('type')
      const category=url.searchParams.get('category')
      const offset=Number(url.searchParams.get('offset')||0)
      const limit=Number(url.searchParams.get('limit')||50)
      const rows=groups.filter(item=>(id===null||item.id===Number(id))&&(!type||item.type===type)&&(!category||item.categoryId===Number(category)))
      return route.fulfill(json(rows.slice(offset,offset+limit)))
    }
    if(path==='/api/conversations/memberships'&&method==='GET')return route.fulfill(json({ids:groups.map(item=>item.id).filter(id=>id>Number(url.searchParams.get('after')||0)).sort((a,b)=>a-b),nextAfter:null}))
    if(path==='/api/conversations/unread'&&method==='GET')return route.fulfill(json({unreadCount:groups.reduce((sum,item)=>sum+item.unreadCount,0)}))
    const data=
      path==='/api/friends'?friends:
      path==='/api/friends/requests'||path==='/api/stories'||path==='/api/posts'||path==='/api/conversation-categories'||path==='/api/calls/current'||path==='/api/contacts'?[]:
      path==='/api/users/suggestions'||path==='/api/users/search'?friends:
      path==='/api/profile'?personalProfile:{}
    await route.fulfill(json(data))
  })
  await context.addInitScript(() => {
    // Deliver controlled realtime events after the channel is selected.
    class MockEventSource {
      constructor() {
        this.listeners = new Map()
        this.closed = false
        window.__chatnetTestSSE = this
        queueMicrotask(() => { if (!this.closed && this.onopen) this.onopen() })
      }
      addEventListener(type, callback) {
        const callbacks = this.listeners.get(type) || []
        callbacks.push(callback)
        this.listeners.set(type, callbacks)
      }
      emit(type, data) {
        for (const callback of this.listeners.get(type) || []) callback({ data: JSON.stringify(data) })
      }
      close() { this.closed = true }
    }
    window.EventSource = MockEventSource
  })
  const page=await context.newPage()
  const errors=[]
  page.on('pageerror',error=>errors.push(error.message))
  await page.goto(origin+'/chat',{waitUntil:'domcontentloaded'})
  // Exercise the currently shipped inbox/Topics navigation independently of
  // the historical list-layout assertions below, which need a separate migration.
  if (process.argv.includes('--current-rail')) {
    page.setDefaultTimeout(12000)
    const requestedViewport = process.argv.find(arg => arg.startsWith('--viewport='))
    const widths = requestedViewport ? [Number(requestedViewport.split('=')[1])] : [1478, 768, 390]
    assert.ok(widths.every(width => [1478,768,390].includes(width)), 'Supported test viewport')
    for (const width of widths) {
      await page.setViewportSize({width,height:920})
      await page.goto(origin+'/chat',{waitUntil:'domcontentloaded'})
      console.log('Testing current group rail '+width+'px')
      const mobile = width <= 760
      const rail = page.locator(mobile ? '.conversation-avatar-rail' : '.desktop-conversation-rail')
      const rows = rail.locator(mobile ? '.conversation-avatar-rail-item' : '.desktop-conversation-rail-entry')
      const folders = rail.locator('.chat-inbox-folder-tabs')
      await rows.filter({hasText:'Linh Anh'}).waitFor({state:'visible'})
      await folders.locator('[data-folder-key="groups"]').click()
      assert.equal(await folders.locator('[data-folder-key="groups"]').getAttribute('aria-pressed'),'true')
      await rows.filter({hasText:'Team ChatNet'}).waitFor({state:'visible'})
      assert.equal(await rows.filter({hasText:'Linh Anh'}).count(),0,'Group filter excludes direct conversations')
      await folders.locator('[data-folder-key="all"]').click()
      await rows.filter({hasText:'Linh Anh'}).waitFor({state:'visible'})
      const groupRow = rows.filter({hasText:'Team ChatNet'})
      await groupRow.locator(mobile ? '.conversation-avatar-rail-photo' : '.desktop-conversation-rail-avatar').click()
      const pane = page.locator('.group-channel-sidebar:visible')
      await pane.waitFor({state:'visible'})
      console.log('  group picker opened')
      const channel = pane.getByRole('button',{name:/Mở kênh Thiết kế giao diện/})
      await channel.waitFor({state:'visible'})
      // The route can remount the layout during channel loading. Read geometry
      // atomically after the actual group route and channel picker settle.
      await page.waitForURL(url => url.pathname === '/chat/91' || url.pathname.startsWith('/chat/91/'))
      const before = await page.waitForFunction(() => {
        const layout=document.querySelector('.social-chat-layout')
        const pane=document.querySelector('.group-channel-sidebar')
        const bounds=layout?.getBoundingClientRect()
        const picker=pane?.getBoundingClientRect()
        return bounds && picker && picker.width>0 && bounds.width>0 && bounds.width<=innerWidth+1
          ? bounds.toJSON() : false
      }, undefined, {timeout:12000})
      assert.ok((await before.jsonValue()).width <= width+1,'Group layout fits viewport')
      await channel.click()
      console.log('  channel selected')
      await page.locator('.chat-head').getByText('Thiết kế giao diện',{exact:true}).waitFor()
      const channelMessage = page.locator('[data-message-id="47"]')
      await channelMessage.getByText('Cập nhật bản thiết kế mới',{exact:true}).waitFor({state:'visible'})
      assert.ok(calls.some(call=>call==='GET /api/conversations/91/channels'),'Channels loaded from group API')
      await page.waitForFunction(()=>document.documentElement.scrollWidth<=innerWidth+1)
      if (!mobile) {
        // The row keeps its full intrinsic width while the rail clips its text.
        // Click the visible avatar, not the clipped row centre beneath the channels.
        await rows.filter({hasText:'Linh Anh'}).locator('.desktop-conversation-rail-avatar').click()
        await page.waitForURL(url=>url.pathname==='/chat/93')
        const directTitle = page.locator('.chat-head').getByText('Linh Anh',{exact:true})
        try {
          await directTitle.waitFor({state:'visible'})
          await page.waitForFunction(()=>{
            const layout=document.querySelector('.social-chat-layout')
            return layout && !layout.classList.contains('picker-exiting') &&
              !layout.classList.contains('group-channel-workspace')
          }, undefined, {timeout:12000})
          const layout = await page.locator('.conversation-panel > .chat-head').evaluate(header => {
            const bounds = header.getBoundingClientRect()
            const title = header.querySelector('.room-copy')?.getBoundingClientRect()
            const actions = [...header.querySelectorAll('.translate-controls button')].filter(button => button.getClientRects().length>0)
            return { titleWidth:title?.width ?? 0, actions:actions.map(button=>{
              const r=button.getBoundingClientRect()
              const center=document.elementFromPoint(r.x+r.width/2,r.y+r.height/2)
              return {label:button.getAttribute('aria-label'),width:r.width,height:r.height,inside:r.left>=bounds.left-1&&r.right<=bounds.right+1,clickable:!!center&&button.contains(center)}
            }) }
          })
          assert.ok(layout.titleWidth>=40,'Direct chat title retains usable width: '+JSON.stringify(layout))
          assert.equal(layout.actions.length,5,'All five desktop header controls remain visible')
          assert.ok(layout.actions.every(action=>action.width>=32 && action.height>=32 && action.inside && action.clickable),'Header controls must remain usable: '+JSON.stringify(layout))
          await page.locator('.chat-head .translate-controls').getByRole('button',{name:'Thông tin hội thoại'}).click()
          const detailToggle=page.locator('.chat-head .translate-controls').getByRole('button',{name:'Thông tin hội thoại'})
          await page.waitForFunction(()=>document.querySelector('.social-chat-layout')?.classList.contains('details-open'))
          assert.equal(await detailToggle.getAttribute('aria-expanded'),'true')
          const details=page.locator('#conversation-details-panel')
          await details.waitFor({state:'visible'})
          await details.getByRole('button',{name:'Đóng thông tin hội thoại'}).click()
          await details.waitFor({state:'hidden'})
          await page.waitForFunction(()=>!document.querySelector('.social-chat-layout')?.classList.contains('details-open'))
          assert.equal(await detailToggle.getAttribute('aria-expanded'),'false')
        } catch (error) {
          console.error('Direct chat visibility diagnostic:', JSON.stringify(await page.evaluate(() => {
            const title = [...document.querySelectorAll('.chat-head button')].find(node=>node.textContent.trim()==='Linh Anh')
            const ancestors=[]
            for (let node=title; node && ancestors.length<12; node=node.parentElement) {
              const style=getComputedStyle(node)
              ancestors.push({className:node.className,display:style.display,visibility:style.visibility,rect:node.getBoundingClientRect().toJSON()})
            }
            return {path:location.pathname,viewport:innerWidth,ancestors}
          })))
          throw error
        }
      } else {
        await page.goto(origin+'/chat',{waitUntil:'domcontentloaded'})
        await rows.filter({hasText:'Linh Anh'}).waitFor({state:'visible'})
      }
      console.log('PASS current group rail '+width+'px: group filter, channel selection and return to direct inbox')
    }
    assert.deepEqual(errors,[],'No uncaught browser errors')
    await browser.close()
    await vite.close()
    process.exit(0)
  }
  if (process.env.CHATNET_DESKTOP_RAIL_SMOKE === '1') {
    const rail = page.locator('.desktop-conversation-rail')
    await rail.waitFor({state:'visible'})
    const direct = rail.getByRole('button',{name:/Mở tin nhắn Linh Anh/})
    const group = rail.getByRole('button',{name:/Mở nhóm Team ChatNet/})
    await direct.waitFor()
    await group.waitFor()
    // Expanding the ONE rail changes width, not avatar coordinates or order.
    const railGeometry = () => page.evaluate(() => {
      const dock = document.querySelector('.desktop-conversation-rail')
      const rect = element => {
        const r = element.getBoundingClientRect()
        return {x:r.x,y:r.y,width:r.width,height:r.height}
      }
      return {dock:rect(dock),
        avatars:[...dock.querySelectorAll('.desktop-conversation-rail-avatar')].map(rect),
        scrollTop:dock.querySelector('.desktop-conversation-rail-scroller')?.scrollTop}
    })
    const assertStableRail = (before,after,label) => {
      const stable=(a,b)=>['x','y','width','height'].every(k=>Math.abs(a[k]-b[k])<1)
      assert.ok(before.avatars.length===after.avatars.length &&
        before.avatars.every((avatar,i)=>stable(avatar,after.avatars[i])) &&
        before.scrollTop===after.scrollTop,
        'Avatar coordinates must not change on '+label+': '+JSON.stringify({before,after}))
    }
    await page.waitForTimeout(350)
    assert.equal(await rail.getAttribute('data-expanded'),'true','Desktop Messages opens the details rail')
    assert.equal(await page.locator('.conversation-sidebar').isVisible(),false,'No separate conversation-list screen')
    const baseRailGeometry=await railGeometry()
    assert.equal(await rail.getByRole('button',{name:/Mở nhóm Team ChatNet/}).locator('.conversation-avatar-member').count(),3,
      'Missing group photo uses three participant avatars from the avatar branch')
    assert.equal(await rail.locator('.desktop-conversation-rail-home').count(),0,
      'Manual expand/collapse button is removed')
    const topCategory=rail.locator('.desktop-conversation-rail-top-category .category-filter-trigger')
    const topCreate=rail.locator('.desktop-conversation-rail-top-actions .desktop-conversation-rail-plus')
    const topToggle=rail.getByRole('button',{name:'Thu gọn cột avatar'})
    for(const button of [topToggle,topCategory,topCreate])await button.waitFor({state:'visible'})
    assert.equal(await rail.locator('.category-manage-trigger').count(),0,
      'Tag manager is available inside the tag filter menu, not on the rail')
    await topCategory.click()
    await page.locator('.category-popover:popover-open').getByRole('button',{name:'Quản lý thẻ phân loại'}).waitFor()
    await page.keyboard.press('Escape')
    const navLayer=await page.evaluate(() => {
      const sidebar=document.querySelector('.app-sidebar')
      const dock=document.querySelector('.desktop-conversation-rail')
      return {
        navZ:Number(getComputedStyle(sidebar).zIndex),
        railZ:Number(getComputedStyle(dock).zIndex),
        navLeft:sidebar.getBoundingClientRect().left,
        railLeft:dock.getBoundingClientRect().left,
      }
    })
    assert.ok(navLayer.navZ>navLayer.railZ && navLayer.navLeft===0 && navLayer.railLeft>=76,
      'Global navigation must stay above the avatar dock: '+JSON.stringify(navLayer))
    const expandedCategory=await topCategory.boundingBox()
    const expandedCreate=await topCreate.boundingBox()
    assert.ok(Math.abs(expandedCategory.y-expandedCreate.y)<2 &&
      expandedCategory.x<expandedCreate.x,
      'Expanded filter and create align in the first row')
    const searchField=rail.locator('.desktop-conversation-rail-search-field')
    const searchRect=await searchField.boundingBox()
    const firstAvatarRect=await rail.locator('.desktop-conversation-rail-avatar').first().boundingBox()
    assert.ok(Math.abs(expandedCategory.y-searchRect.y)<3 &&
      searchRect.x+searchRect.width<=expandedCategory.x+1 &&
      expandedCategory.x+expandedCategory.width<=expandedCreate.x+1 &&
      firstAvatarRect.y-(searchRect.y+searchRect.height)<30,
      'Search, filter and create must share one compact row in that order: '+
      JSON.stringify({expandedCategory,searchRect,expandedCreate,firstAvatarRect}))
    const filters = page.locator('.conversation-rail-floating-filters .conversation-rail-filter-options')
    assert.equal(await filters.count(),0,'Filters are hidden until the search field receives focus')
    await rail.getByRole('searchbox',{name:'Tìm trong danh sách hội thoại'}).click()
    await filters.getByRole('button',{name:'Nhóm'}).click()
    assert.equal(await filters.getByRole('button',{name:'Nhóm'}).getAttribute('aria-pressed'),'true',
      'Group filter from the original conversation list remains accessible after search focus')
    await filters.getByRole('button',{name:'Tất cả'}).click()
    assert.equal(await filters.getByRole('button',{name:'Tất cả'}).getAttribute('aria-pressed'),'true')
    await rail.getByRole('button',{name:'Mở tin nhắn Linh Anh'}).click()
    assert.equal(await filters.count(),0,'Filters hide when clicking outside the search field')
    await direct.click({button:'right'})
    await page.getByRole('dialog',{name:/Tùy chọn cuộc trò chuyện Linh Anh/}).waitFor()
    await page.getByRole('button',{name:'Ghim cuộc trò chuyện'}).waitFor()
    await page.keyboard.press('Escape')
    await direct.click()
    await page.locator('.chat-head').getByText('Linh Anh').waitFor()
    await page.waitForTimeout(340)
    assert.equal(await rail.getAttribute('data-expanded'),'true','Personal chat expands the conversation info like Telegram')
    assertStableRail(baseRailGeometry,await railGeometry(),'direct chat opened')
    assert.ok(await rail.isVisible(),'Direct chat keeps the conversation rail')
    const chatFrame = () => page.evaluate(() => {
      const panel=document.querySelector('.conversation-panel')
      const bounds=node => {
        if (!node) return null
        const r=node.getBoundingClientRect()
        return {x:r.x,y:r.y,width:r.width,height:r.height}
      }
      return {panel:bounds(panel),header:bounds(panel?.querySelector('.chat-head')),
        messages:bounds(panel?.querySelector('.messages')),
        composer:bounds(panel?.querySelector('.media-composer'))}
    })
    const directFrame=await chatFrame()
    const onlineBadge=await rail.getByRole('button',{name:/Mở tin nhắn Linh Anh/})
      .locator('.desktop-conversation-rail-avatar .presence-dot').evaluate(node=>{
        const avatar=node.parentElement
        const r=node.getBoundingClientRect()
        const a=avatar.getBoundingClientRect()
        return {width:r.width,height:r.height,visible:getComputedStyle(node).display!=='none',
          overflow:getComputedStyle(avatar).overflow,
          extendsPastPortrait:r.right>a.right-1}
      })
    assert.ok(onlineBadge.visible && onlineBadge.width>=12 && onlineBadge.height>=12 &&
      onlineBadge.overflow==='visible' && onlineBadge.extendsPastPortrait,
      'Online presence must be a clearly visible green dot outside avatar crop: '+JSON.stringify(onlineBadge))
    const directEntry=rail.getByRole('button',{name:/Mở tin nhắn Linh Anh/})
    const directStatus=directEntry.locator('.conversation-rail-notification-state')
    assert.equal(await directStatus.count(),0,
      'Enabled notifications must show no bell icon')
    const categoryLabel=directEntry.locator(
      '.conversation-rail-title-group > .conversation-rail-status > .conversation-category-badge.category-icon-only.category-plain')
    await categoryLabel.waitFor({state:'visible'})
    const labelLook=await categoryLabel.evaluate(node=>{
      const style=getComputedStyle(node)
      const tag=node.querySelector('svg').getBoundingClientRect()
      const name=node.closest('.conversation-rail-title-group').querySelector('strong').getBoundingClientRect()
      const rect=node.getBoundingClientRect()
      return {bg:style.backgroundColor,color:style.color,content:node.textContent.trim(),
        title:node.title,x:rect.x,nameRight:name.right,tagWidth:tag.width,fill:getComputedStyle(node.querySelector('svg')).fill}
    })
    assert.ok((labelLook.bg==='rgba(0, 0, 0, 0)' || labelLook.bg==='transparent') &&
      labelLook.content==='' && labelLook.title==='Công việc' &&
      labelLook.x>=labelLook.nameRight-1 && labelLook.x-labelLook.nameRight<15 &&
      labelLook.tagWidth>=10 && labelLook.color==='rgb(154, 52, 18)',
      'Only colored tag icon after conversation name, no label or background: '+JSON.stringify(labelLook))
    assert.equal(await rail.locator('.desktop-conversation-rail-mute').count(),0,
      'Notification toggle is no longer directly on avatar list')
    await page.locator('.chat-head').getByRole('button',{name:'Thông tin hội thoại'}).click()
    const info=page.locator('#conversation-details-panel')
    await info.getByRole('button',{name:'Tắt thông báo hội thoại'}).click()
    await info.getByRole('button',{name:'Bật thông báo hội thoại'}).waitFor()
    const mutedStatus=directEntry.locator('.conversation-rail-title-group > .conversation-rail-status > .conversation-rail-notification-state.is-muted')
    await mutedStatus.waitFor()
    const mutedPosition=await mutedStatus.boundingBox()
    const categoryPosition=await categoryLabel.boundingBox()
    assert.ok(mutedPosition.x>=categoryPosition.x+categoryPosition.width-1 &&
      mutedPosition.x-categoryPosition.x-categoryPosition.width<15,
      'Muted bell follows colored tag on the name line')
    await info.getByRole('button',{name:'Bật thông báo hội thoại'}).click()
    await info.getByRole('button',{name:'Tắt thông báo hội thoại'}).waitFor()
    assert.equal(await directStatus.count(),0,
      'Re-enabling notifications removes the bell entirely')
    await info.getByRole('button',{name:'Đóng thông tin hội thoại'}).click()
    assert.equal(await page.locator('.group-channel-sidebar:visible').count(),0)
    await group.click()
    const channelPanel = page.locator('.desktop-channel-panel-open .group-channel-sidebar')
    await channelPanel.waitFor({state:'visible'})
    await page.waitForTimeout(350)
    assert.equal(await rail.getAttribute('data-expanded'),'false','Selecting a group collapses the rail')
    assert.equal(await channelPanel.locator('.group-channel-sidebar-heading').count(),0,
      'The group-name header has been removed entirely')
    assert.equal(await channelPanel.locator('.group-channel-sidebar-caption').count(),0,
      'The redundant channel-list caption is removed')
    await channelPanel.locator('.group-channel-sidebar-topbar .group-channel-sidebar-search').waitFor()
    const groupFrame=await chatFrame()
    const equalFrame=(a,b)=>Math.abs(a-b)<1.5
    assert.ok(['panel','header','messages','composer'].every(section=>
      directFrame[section] && groupFrame[section] &&
      equalFrame(directFrame[section].width,groupFrame[section].width)) &&
      equalFrame(directFrame.panel.height,groupFrame.panel.height) &&
      equalFrame(directFrame.header.height,groupFrame.header.height),
      'Desktop group and direct chat share equal frames: '+
        JSON.stringify({direct:directFrame,group:groupFrame}))
    assert.equal(await rail.locator('.desktop-conversation-rail-selected-check').count(),1,
      'Selected group avatar has a visible check marker')
    const collapsedRailGeometry = await railGeometry()
    assert.ok(collapsedRailGeometry.dock.width < baseRailGeometry.dock.width)
    assert.equal(await topCategory.count(),0,'Compact avatar dock has no category filter')
    assert.equal(await topCreate.count(),0,'Compact avatar dock hides the create button')
    const compactToggle=rail.getByRole('button',{name:'Mở rộng cột avatar'})
    await compactToggle.waitFor({state:'visible'})
    assert.equal(await rail.locator('.category-filter-trigger').count(),0,
      'Tag filter is not rendered when avatar dock is compact')
    assert.equal(await rail.getByRole('searchbox',{name:'Tìm trong danh sách hội thoại'}).count(),0,
      'Compact dock has no inline search input')
    assertStableRail(baseRailGeometry,collapsedRailGeometry,'group channel drawer opened')
    assert.equal(await compactToggle.getAttribute('aria-expanded'),'false',
      'Right-pointing chevron indicates compact avatar rail')
    assert.equal(await rail.locator('.conversation-rail-compact-status').count()>0,true,
      'Compact avatar rail keeps classification and mute badges')
    await compactToggle.click()
    await rail.getByRole('searchbox',{name:'Tìm trong danh sách hội thoại'}).waitFor({state:'visible'})
    assert.equal(await rail.getAttribute('data-expanded'),'true',
      'Compact chevron expands the same conversation avatar rail')
    assert.equal(await rail.getByRole('button',{name:'Thu gọn cột avatar'}).getAttribute('aria-expanded'),'true',
      'Chevron reverses direction when the rail opens')
    await rail.getByRole('searchbox',{name:'Tìm trong danh sách hội thoại'}).click()
    await filters.waitFor({state:'visible'})
    await group.click()
    await channelPanel.waitFor({state:'visible'})
    await page.waitForTimeout(360)
    assert.equal(await rail.getAttribute('data-expanded'),'false','Reopening group returns to compact dock')
    assert.equal(await channelPanel.getByRole('button',{name:'Đóng danh sách kênh'}).count(),0,
      'Group header no longer has a close X')
    await group.click()
    await page.waitForTimeout(400)
    assert.equal(await rail.getAttribute('data-expanded'),'true',
      'Tapping the active group avatar returns to expanded conversation list')
    assert.equal(await page.locator('.group-channel-sidebar').count(),0,
      'Active group avatar exits channel picker')
    assertStableRail(baseRailGeometry,await railGeometry(),'active group avatar as back action')
    await group.click()
    await channelPanel.waitFor({state:'visible'})
    await page.waitForTimeout(400)
    assert.equal(await rail.getAttribute('data-expanded'),'false',
      'Reopening group from expanded avatar list returns to channel picker')
    assert.equal(await channelPanel.locator('.group-channel-sidebar-more').count(),0,
      'Group picker has no options button beside channel search')
    assert.equal(await channelPanel.locator('.group-channel-sidebar-row [aria-haspopup]').count(),0,
      'Channel rows have no inline options button')
    await channelPanel.getByRole('button',{name:/Mở kênh Thiết kế giao diện/}).click({button:'right'})
    assert.equal(await page.locator('.group-channel-context-menu').count(),0,
      'Right click on a channel must not open a channel management menu')
    const more=page.locator('.chat-head').getByRole('button',{name:'Thông tin hội thoại'})
    await more.click()
    const channelInfo=page.locator('#conversation-details-panel')
    await channelInfo.locator('.conversation-info-group-menu').waitFor({state:'visible'})
    await channelInfo.getByRole('button',{name:'Thành viên'}).waitFor()
    await channelInfo.getByRole('button',{name:'Tắt thông báo nhóm'}).waitFor()
    await channelInfo.getByRole('button',{name:'Tắt thông báo nhóm'}).click()
    await channelInfo.getByRole('button',{name:'Bật thông báo nhóm'}).waitFor()
    await channelInfo.getByRole('button',{name:'Bật thông báo nhóm'}).click()
    await channelInfo.getByRole('button',{name:'Tắt thông báo nhóm'}).waitFor()
    await channelInfo.getByRole('button',{name:'Đóng thông tin hội thoại'}).click()
    await channelPanel.getByRole('button',{name:/Mở kênh Thiết kế giao diện/}).click()
    await page.locator('.chat-head').getByText('Thiết kế giao diện').waitFor()
    await more.click()
    await channelInfo.getByRole('button',{name:'Đổi tên kênh'}).waitFor()
    await channelInfo.getByRole('button',{name:'Sửa chủ đề kênh'}).waitFor()
    await channelInfo.getByRole('button',{name:'Xóa kênh'}).waitFor()
    await channelInfo.getByRole('button',{name:'Tắt thông báo kênh'}).waitFor()
    await channelInfo.getByRole('button',{name:'Tắt thông báo kênh'}).click()
    await channelInfo.getByRole('button',{name:'Bật thông báo kênh'}).waitFor()
    await channelInfo.getByRole('button',{name:'Đóng thông tin hội thoại'}).click()
    assert.ok(await page.locator('.chat-head').isVisible(), 'Chat stays visible while group menu opens')
    const positions = await page.evaluate(() => {
      const selectors = ['.desktop-conversation-rail', '.group-channel-sidebar', '.conversation-panel']
      return selectors.map(s => {
        const r = document.querySelector(s).getBoundingClientRect()
        return {left:r.left, right:r.right}
      })
    })
    assert.ok(Math.abs(positions[0].right-positions[1].left)<2 &&
      positions[1].right < positions[2].left,
      'Avatar rail and channel picker join seamlessly while chat stays separate: '+JSON.stringify(positions))
    const joinedFrame=await page.evaluate(()=>{
      const rail=document.querySelector('.desktop-conversation-rail')
      const panel=document.querySelector('.group-channel-sidebar')
      const divider=rail.querySelector('.desktop-conversation-rail-divider').getBoundingClientRect()
      const toolbar=panel.querySelector('.group-channel-sidebar-topbar').getBoundingClientRect()
      const a=rail.getBoundingClientRect(), b=panel.getBoundingClientRect()
      const ra=getComputedStyle(rail), pb=getComputedStyle(panel)
      return {railTop:a.top,pickerTop:b.top,railRight:a.right,pickerLeft:b.left,
        railTopRightRadius:ra.borderTopRightRadius,pickerTopLeftRadius:pb.borderTopLeftRadius,
        railTopBorder:ra.borderTopColor,pickerTopBorder:pb.borderTopColor,
        separator:pb.borderLeftWidth, dividerY:divider.top, toolbarBorderY:toolbar.bottom-1}
    })
    assert.ok(Math.abs(joinedFrame.railTop-joinedFrame.pickerTop)<1 &&
      Math.abs(joinedFrame.railRight-joinedFrame.pickerLeft)<1 &&
      joinedFrame.railTopRightRadius==='0px' && joinedFrame.pickerTopLeftRadius==='0px' &&
      joinedFrame.railTopBorder===joinedFrame.pickerTopBorder &&
      joinedFrame.separator==='1px' &&
      Math.abs(joinedFrame.dividerY-joinedFrame.toolbarBorderY)<1.5,
      'Top and toolbar separator lines match across square joint: '+JSON.stringify(joinedFrame))
    await channelPanel.getByRole('button',{name:/Mở kênh Thiết kế giao diện/}).click()
    await page.locator('.chat-head').getByText('Thiết kế giao diện').waitFor()
    assertStableRail(baseRailGeometry, await railGeometry(), 'channel switched')
    assert.ok(await channelPanel.isVisible(), 'Desktop channel drawer stays open after channel selection')
    await group.click()
    await page.waitForTimeout(370)
    assert.equal(await rail.getAttribute('data-expanded'),'true',
      'Tapping the active group avatar expands the conversation rail on desktop')
    assert.equal(await page.locator('.group-channel-sidebar').count(),0,
      'Group avatar toggle exits the channel picker')
    assert.ok((await rail.locator('.desktop-conversation-rail-meta:visible').count())>0,
      'Group avatar toggle reveals conversation names and previews')
    assertStableRail(baseRailGeometry,await railGeometry(),'back from group to expanded avatars')
    await direct.click()
    await page.locator('.chat-head').getByText('Linh Anh').waitFor()
    await page.waitForTimeout(350)
    assert.equal(await rail.getAttribute('data-expanded'),'true','Returning from group to personal chat expands its info column')
    assertStableRail(baseRailGeometry,await railGeometry(),'reselecting personal chat')
    await direct.click()
    await page.waitForTimeout(350)
    assert.equal(await rail.getAttribute('data-expanded'),'true','Reopening the same person keeps the info column expanded')
    assertStableRail(baseRailGeometry,await railGeometry(),'same direct chat selected')
    assert.equal(await page.locator('.conversation-sidebar').isVisible(),false,'Legacy conversation screen remains hidden')
    assert.equal(await rail.locator('.desktop-conversation-rail-home').count(),0,
      'Manual expand/collapse control must not return')
    for (const width of [768,1024,1478]) {
      await page.setViewportSize({width,height:920})
      await page.waitForTimeout(100)
      const before = await railGeometry()
      await group.click()
      await page.waitForTimeout(370)
      const groupAtWidth=await chatFrame()
      assert.equal(await rail.getAttribute('data-expanded'),'false','Group selects compact mode')
      assert.equal(await rail.locator('.desktop-conversation-rail-search-field').count(),0,
        'Compact mode does not render search input or icon')
      assertStableRail(before,await railGeometry(),'desktop '+width+'px collapse')
      await direct.click()
      await page.waitForTimeout(370)
      const directAtWidth=await chatFrame()
      assert.ok(['panel','header','messages','composer'].every(part=>
        groupAtWidth[part] && directAtWidth[part] &&
        Math.abs(groupAtWidth[part].width-directAtWidth[part].width)<1.5) &&
        Math.abs(groupAtWidth.panel.height-directAtWidth.panel.height)<1.5 &&
        Math.abs(groupAtWidth.header.height-directAtWidth.header.height)<1.5,
        width+'px group/direct chat surfaces must have matching dimensions: '+
          JSON.stringify({group:groupAtWidth,direct:directAtWidth}))
      assert.equal(await rail.getAttribute('data-expanded'),'true','Direct chat expands rail')
      assertStableRail(before,await railGeometry(),'desktop '+width+'px expansion')
      const regions = await page.evaluate(() => {
        const bounds = selector => {
          const el=document.querySelector(selector)
          return el?.getBoundingClientRect().toJSON() || null
        }
        return {
          nav:bounds('.app-sidebar'),
          rail:bounds('.desktop-conversation-rail'),
          chat:bounds('.conversation-panel'),
        }
      })
      assert.ok(regions.rail && regions.chat && regions.rail.right <= regions.chat.left + 1 &&
        regions.chat.width > 190 && (!regions.nav || regions.nav.right <= regions.rail.left + 1),
        'Expanded rail must not cover personal messages or the main navigation: '+JSON.stringify(regions))
    }
    console.log('PASS desktop 768/1024/1478px: one expanding avatar rail and stable positions')
    await browser.close()
    await vite.close()
    process.exit(0)
  }
  assert.equal(await page.locator('.app-sidebar').getByRole('button',{name:'Nhóm & cộng đồng'}).count(),0)
  // The shipped inbox has one persistent avatar rail and a separate channel
  // picker; the removed conversation-list sidebar is no longer its contract.
  for (const width of [768,1024,1478]) {
    await page.setViewportSize({width,height:850})
    await page.goto(origin+'/chat',{waitUntil:'domcontentloaded'})
    const rail=page.locator('.desktop-conversation-rail')
    const rows=rail.locator('.desktop-conversation-rail-entry')
    const folders=rail.locator('.chat-inbox-folder-tabs')
    const direct=rows.filter({hasText:'Linh Anh'})
    const group=rows.filter({hasText:'Team ChatNet'})
    await direct.waitFor({state:'visible'})
    await folders.locator('[data-folder-key="groups"]').click()
    assert.equal(await folders.locator('[data-folder-key="groups"]').getAttribute('aria-pressed'),'true')
    await group.waitFor({state:'visible'})
    assert.equal(await direct.count(),0,'Groups folder excludes direct chats')
    await folders.locator('[data-folder-key="all"]').click()
    await direct.waitFor({state:'visible'})
    await direct.locator('.desktop-conversation-rail-avatar').click()
    await page.waitForURL(url=>url.pathname==='/chat/93')
    await page.locator('.chat-head').getByText('Linh Anh',{exact:true}).waitFor()
    await group.locator('.desktop-conversation-rail-avatar').click()
    await page.waitForURL(url=>url.pathname==='/chat/91'||url.pathname.startsWith('/chat/91/'))
    const picker=page.locator('.group-channel-sidebar:visible')
    const channel=picker.getByRole('button',{name:/Mở kênh Thiết kế giao diện/})
    await channel.waitFor({state:'visible'})
    await channel.click()
    await page.locator('.chat-head').getByText('Thiết kế giao diện',{exact:true}).waitFor()
    await page.locator('[data-message-id="47"]').waitFor({state:'visible'})
    await page.waitForFunction(()=>document.documentElement.scrollWidth<=innerWidth+1)
    assert.ok(await rail.isVisible(),'Group channel retains inbox rail')
    await direct.locator('.desktop-conversation-rail-avatar').click()
    await page.waitForURL(url=>url.pathname==='/chat/93')
    await page.locator('.chat-head').getByText('Linh Anh',{exact:true}).waitFor()
    await page.waitForFunction(()=>document.documentElement.scrollWidth<=innerWidth+1)
    console.log('PASS current direct/group navigation and viewport fit at '+width+'px')
  }

  // e28548e9 and 3bc5f9de moved joined communities to Feed sidebar and discovery to Explore.
  const dir=resolve(root,'output','groups-redesign')
  await mkdir(dir,{recursive:true})
  await page.setViewportSize({width:1478,height:850})
  await page.goto(origin+'/feed',{waitUntil:'domcontentloaded'})
  const joined=page.locator('.social-feed-my-communities')
  const joinedGroup=joined.getByRole('button',{name:'Mở cộng đồng Team ChatNet',exact:true})
  await joinedGroup.waitFor({state:'visible'})
  assert.equal(await joined.getByRole('button',{name:'Mở cộng đồng Linh Anh',exact:true}).count(),0,'Direct chats are excluded from joined communities')
  await page.screenshot({path:resolve(dir,'feed-community-list.png'),fullPage:true})
  await joined.getByRole('button',{name:'Xem tất cả',exact:true}).click()
  await page.waitForURL(url=>url.pathname==='/discover')
  for(const width of [390,768,1024,1478]) {
    await page.setViewportSize({width,height:850})
    await page.locator('.explore-tabs').getByRole('button',{name:'Cộng đồng',exact:true}).click()
    await page.locator('.explore-community-card').getByRole('heading',{name:'Cộng đồng công khai'}).waitFor()
    await page.waitForFunction(()=>document.documentElement.scrollWidth<=innerWidth+3)
    console.log('PASS public community discovery at '+width+'px')
  }
  await page.goto(origin+'/feed',{waitUntil:'domcontentloaded'})
  // Earlier navigation checks read channels; reset fixture for independent unread scenario.
  channels.find(channel=>channel.id===0).unreadCount=2
  channels.find(channel=>channel.id===202).unreadCount=3
  groups[0].unreadCount=5
  await joinedGroup.click()
  await page.waitForURL(url=>url.pathname==='/chat/91'||url.pathname.startsWith('/chat/91/'))
  await page.locator('.group-chat-panel').waitFor()
  assert.ok(await page.locator('.chat-head').isVisible(),'Clicking community must open the Messages conversation')
  assert.equal(await page.locator('.group-avatar-rail').count(),0,
    'Opening a group must not show the additional group-avatar rail')
  assert.equal(await page.locator('#conversation-details-panel').count(),0,
    'Group information must stay closed until the information button is clicked')
  console.log('PASS group opens with channels and messages, while conversation info stays closed')
  const channelSidebar=page.locator('.group-channel-sidebar')
  await channelSidebar.getByRole('searchbox',{name:'Tìm kênh hội thoại'}).waitFor()
  assert.ok(await channelSidebar.isVisible(),'Group channel navigation must remain visible on desktop')
  const designChannel=channelSidebar.getByRole('button',{name:/Mở kênh Thiết kế giao diện/})
  assert.match((await designChannel.innerText()),/3/,'Unread count of another channel must remain visible')

  // 17ddb025 changed the picker to a compact two-line row with hash icon.
  await designChannel.locator('.group-channel-sidebar-name-row').getByText('Thiết kế giao diện',{exact:true}).waitFor()
  await designChannel.locator('.group-channel-sidebar-meta-row').getByText('Cập nhật bản thiết kế mới',{exact:true}).waitFor()
  assert.equal(await designChannel.locator('img').count(),0,'Topic rows use a hash icon')
  assert.equal(await designChannel.locator('.chat-topic-hash').count(),1)
  for(const width of [390,768,1478]) {
    await page.setViewportSize({width,height:850})
    if(!(await channelSidebar.isVisible())) {
      await page.goto(origin+'/chat',{waitUntil:'domcontentloaded'})
      const rail=page.locator(width<=760?'.conversation-avatar-rail':'.desktop-conversation-rail')
      await rail.getByRole('button',{name:/Mở nhóm Team ChatNet/}).click()
    }
    await designChannel.waitFor({state:'visible'})
    const order=await designChannel.evaluate(row=>['.group-channel-sidebar-name-row','.group-channel-sidebar-meta-row'].map(selector=>row.querySelector(selector)?.getBoundingClientRect().toJSON()))
    assert.ok(order.every(Boolean)&&order[0].bottom<=order[1].top+2,'Name and message preview occupy separate lines: '+JSON.stringify(order))
    await page.waitForFunction(()=>document.documentElement.scrollWidth<=innerWidth+3)
  }
  await page.setViewportSize({width:1478,height:850})
  console.log('PASS compact channel name and message preview at all widths')
  await channelSidebar.getByRole('searchbox',{name:'Tìm kênh hội thoại'}).fill('UI/UX')
  assert.equal(await channelSidebar.locator('.group-channel-sidebar-row').count(),1,'Description remains searchable')
  await channelSidebar.getByRole('searchbox',{name:'Tìm kênh hội thoại'}).fill('')
  await channelSidebar.getByRole('searchbox',{name:'Tìm kênh hội thoại'}).fill('thiết kế')
  assert.equal(await channelSidebar.locator('.group-channel-sidebar-row').count(),1,
    'Sidebar search must filter by channel name')
  await channelSidebar.getByRole('searchbox',{name:'Tìm kênh hội thoại'}).fill('')
  assert.equal(await channelSidebar.locator('.group-channel-sidebar-row').count(),2)
  await Promise.all([
    page.waitForResponse(response=>response.url().endsWith('/api/conversations/91/channel-read')&&
      response.request().method()==='POST'&&response.request().postDataJSON().channelId===202),
    designChannel.click(),
  ])
  await page.locator('.messages').getByText('Cập nhật bản thiết kế mới').waitFor()
  await page.waitForFunction(()=>!document.querySelector('.group-channel-sidebar-row.selected .group-channel-unread'))
  assert.equal(channels.find(channel=>channel.id===202)?.unreadCount,0,
    'Opening channel 202 should mark only channel 202 as read')
  await channelSidebar.getByRole('button',{name:/Mở kênh Thảo luận chung/}).click()
  await page.locator('.messages').getByText('Chào mọi người, đây là nhóm ChatNet.').waitFor()
  const design=channels.find(item=>item.id===202)
  design.unreadCount=1
  groups[0].unreadCount=channels.reduce((count,channel)=>count+channel.unreadCount,0)
  design.lastMessage='Tin mới từ kênh thiết kế'
  design.lastMessageAt=new Date().toISOString()
  await page.evaluate(message=>window.__chatnetTestSSE.emit('update',{
    type:'message',conversationId:91,message,
  }),{...sampleMsg,id:999,channelId:202,senderId:2,text:'Tin mới từ kênh thiết kế',createdAt:design.lastMessageAt})
  await channelSidebar.locator('.group-channel-sidebar-row').filter({hasText:'Thiết kế giao diện'})
    .locator('.group-channel-unread').getByText('1').waitFor()
  await designChannel.locator('.group-channel-sidebar-meta-row').getByText('Tin mới từ kênh thiết kế',{exact:true}).waitFor()
  await channelSidebar.getByRole('searchbox',{name:'Tìm kênh hội thoại'}).fill('UI/UX')
  assert.equal(await channelSidebar.locator('.group-channel-sidebar-row').count(),1,'Incoming messages do not overwrite searchable channel description')
  await channelSidebar.getByRole('searchbox',{name:'Tìm kênh hội thoại'}).fill('')
  assert.ok(await page.locator('.messages').getByText('Chào mọi người, đây là nhóm ChatNet.').isVisible(),
    'Receiving a message in another channel must not change the current chat')
  console.log('PASS inactive-channel realtime unread badge without leaving the active channel')
  console.log('PASS light channel sidebar, channel search, independent unread badges and read acknowledgement')

  // On phones the back arrow opens the picker, not the hidden hash toggle.
  for(const width of [320,390]) {
    await page.setViewportSize({width,height:850})
    // Enter a channel from the actual mobile picker before exercising its back action.
    await page.goto(origin+'/chat',{waitUntil:'domcontentloaded'})
    await page.locator('.conversation-avatar-rail-item').filter({hasText:'Team ChatNet'}).locator('.conversation-avatar-rail-photo').click()
    await channelSidebar.getByRole('button',{name:/Mở kênh Thảo luận chung/}).click()
    const back=page.locator('.chat-head').getByRole('button',{name:'Quay lại danh sách kênh',exact:true})
    await back.waitFor({state:'visible'})
    await back.click()
    await channelSidebar.waitFor({state:'visible'})
    const channelSearch=channelSidebar.getByRole('searchbox',{name:'Tìm kênh hội thoại'})
    if(await channelSearch.isVisible()) {
      await channelSearch.fill('thiết')
    } else {
      const search=page.locator('.chatnet-appbar').getByRole('button',{name:'Tìm kiếm',exact:true}).filter({visible:true})
      await search.click()
      await page.locator('.chatnet-appbar input:visible').fill('thiết')
    }
    await page.waitForFunction(()=>document.querySelectorAll('.group-channel-sidebar-row').length===1)
    await designChannel.waitFor({state:'visible'})
    await designChannel.click()
    await page.locator('.chat-head').getByText('Thiết kế giao diện',{exact:true}).waitFor({state:'visible'})
    await page.waitForFunction(()=>document.documentElement.scrollWidth<=innerWidth+3)
    console.log('PASS mobile channel back navigation and search at '+width+'px')
  }
  await page.setViewportSize({width:1478,height:850})
  await page.goto(origin+'/chat',{waitUntil:'domcontentloaded'})
  await page.locator('.desktop-conversation-rail-entry').filter({hasText:'Team ChatNet'}).locator('.desktop-conversation-rail-avatar').click()
  await channelSidebar.getByRole('button',{name:/Mở kênh Thảo luận chung/}).click()
  for(const width of [768,1024,1478]) {
    await page.setViewportSize({width,height:850})
    await channelSidebar.waitFor({state:'visible'})
    assert.ok(await page.locator('.group-channel-sidebar-row').first().isVisible(),'Desktop persistent channel list at '+width+'px')
    assert.equal(await page.locator('.social-chat-layout.group-channel-workspace > .conversation-sidebar').isVisible(),false,'Group channels must replace the regular conversation sidebar at '+width+'px')
    const cols=await page.evaluate(()=>{
      const nav=document.querySelector('.group-channel-sidebar').getBoundingClientRect()
      const chat=document.querySelector('.group-chat-panel .chat-head').getBoundingClientRect()
      return {navLeft:nav.left,navRight:nav.right,chatLeft:chat.left,chatRight:chat.right}
    })
    assert.ok(cols.navRight<=cols.chatLeft+2,
      'Channels must precede chat at '+width+'px: '+JSON.stringify(cols))
    assert.equal(await page.locator('#conversation-details-panel').count(),0,
      'Group information must stay closed at '+width+'px')
    console.log('PASS channel and chat columns without permanently open info at '+width+'px')
  }
  await page.screenshot({path:resolve(dir,'group-channels-desktop.png'),fullPage:true})
  for (const width of [320, 375, 390, 768, 1024, 1478]) {
    await page.setViewportSize({width, height:850})
    assert.equal(await page.locator('.group-channel-selector').count(),0,
      'Group header must not contain a channel dropdown at '+width+'px')
    assert.equal(await page.locator('.group-channel-picker').count(),0,
      'Obsolete header channel picker must be removed at '+width+'px')
    await page.locator('.chat-head .group-room-title').getByText('Thảo luận chung',{exact:true}).waitFor({state:'visible'})
    console.log('PASS group header has no channel dropdown at '+width+'px')
  }
  await page.locator('.translate-controls').getByRole('button',{name:'Thông tin hội thoại'}).click()
  const details=page.locator('#conversation-details-panel')
  await details.getByRole('heading',{name:'Thông tin hội thoại'}).waitFor()

  assert.equal(await details.getByRole('button',{name:/Đổi ảnh kênh/}).count(),0,
    'No channel photo editing controls should remain')
  assert.ok(await details.getByRole('button',{name:'Đổi ảnh nhóm'}).isVisible(),
    'Group owners can change the group avatar')
  await details.getByRole('button',{name:'Đổi ảnh nhóm'}).click()
  const photoModal=page.locator('.group-photo-modal')
  await photoModal.getByRole('heading',{name:'Đổi ảnh nhóm'}).count().then(count=>{
    assert.equal(count,0,'Group editor uses a compact title without changing the page')
  })
  assert.ok(await photoModal.getByText('Đổi ảnh nhóm').isVisible())
  const groupAvatarIcon=details.getByRole('button',{name:'Đổi ảnh nhóm'})
  assert.equal((await groupAvatarIcon.innerText()).trim(),'','Group photo action must be icon only')
  assert.equal(await groupAvatarIcon.locator('svg').count(),1,'Camera icon must be present')
  await photoModal.getByLabel('Tệp ảnh nhóm').setInputFiles({
    name:'large-photo.png',mimeType:'image/png',buffer:Buffer.alloc(13*1024*1024,1)
  })
  await photoModal.getByRole('alert').getByText(/vượt quá giới hạn 12 MB/).waitFor()
  assert.ok(await photoModal.getByRole('button',{name:'Lưu ảnh'}).isDisabled(),
    'Oversized images must never be uploaded')
  assert.equal(groupPhotoUpdates.length,0,'Oversized image must not reach the backend')
  await photoModal.getByLabel('Tệp ảnh nhóm').setInputFiles({
    name:'group-avatar.png',mimeType:'image/png',
    buffer:Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScL/nwAAAABJRU5ErkJggg==','base64')
  })
  groupPhotoCapabilityEnabled=false
  const uploadsBefore=calls.filter(call=>call==='POST /api/media/presign').length
  await photoModal.getByRole('button',{name:'Lưu ảnh'}).click()
  await page.getByText(/Backend hiện tại chưa hỗ trợ lưu ảnh nhóm/).waitFor()
  assert.equal(groupPhotoUpdates.length,0,'The unsupported backend must not receive a photo update')
  assert.equal(calls.filter(call=>call==='POST /api/media/presign').length,uploadsBefore,
    'Do not upload an orphan image to S3 when the backend cannot save it')
  assert.ok(await photoModal.isVisible(),'Keep the selected photo when the backend is too old')
  groupPhotoCapabilityEnabled=true
  await Promise.all([
    page.waitForResponse(response=>response.url().endsWith('/api/conversations/91/avatar')&&response.request().method()==='PUT'),
    photoModal.getByRole('button',{name:'Lưu ảnh'}).click()
  ])
  assert.equal(groupPhotoUpdates.length,1,'Group avatar update should be persisted')
  assert.ok(groupPhotoUpdates[0].attachment?.storageRef,'Uploaded image reference should be sent to backend')
  assert.equal(await photoModal.count(),0,'Editor closes only after successful save')
  await channelSidebar.locator('.desktop-topic-header .chat-topic-group-avatar img').waitFor()
  assert.equal(await details.locator('.conversation-info-panel-avatar img').count(),1,'The group info avatar refreshes')
  await details.getByRole('button',{name:'Đổi ảnh nhóm'}).click()
  await photoModal.getByRole('button',{name:'Gỡ ảnh'}).click()
  await Promise.all([
    page.waitForResponse(response=>response.url().endsWith('/api/conversations/91/avatar')&&response.request().method()==='PUT'),
    photoModal.getByRole('button',{name:'Lưu ảnh'}).click()
  ])
  assert.equal(groupPhotoUpdates.length,2)
  assert.equal(groupPhotoUpdates[1].attachment,null,'Removing group image clears the saved reference')
  await channelSidebar.locator('.desktop-topic-header .chat-topic-group-avatar img').waitFor({state:'detached'})
  console.log('PASS group avatar upload, preview, remove, fallback and no channel photo editor')

  // b6859934 intentionally anchors details over the chat, including wide desktop.
  for (const width of [1478,1024,390]) {
    await page.setViewportSize({width,height:850})
    await details.waitFor({state:'visible'})
    const measure=()=>page.evaluate(()=>{
      const chat=document.querySelector('.group-chat-panel .chat-head')?.getBoundingClientRect()
      const nav=document.querySelector('.group-channel-sidebar')?.getBoundingClientRect()
      const panel=document.querySelector('#conversation-details-panel')
      const info=panel?.getBoundingClientRect()
      const close=panel?.querySelector('button[aria-label="Đóng thông tin hội thoại"]')
      const button=close?.getBoundingClientRect()
      const hit=button&&document.elementFromPoint(button.x+button.width/2,button.y+button.height/2)
      return {chat:chat?.toJSON(),nav:nav?.toJSON(),info:info?.toJSON(),position:panel&&getComputedStyle(panel).position,closeClickable:!!hit&&!!close?.contains(hit),width:document.documentElement.scrollWidth,viewport:innerWidth}
    })
    const close=details.getByRole('button',{name:'Đóng thông tin hội thoại',exact:true})
    // Wait for responsive transition and pointer hit testing, without forcing the action.
    try { await close.click({trial:true,timeout:5000}) } catch(error) {
      console.error('Info close diagnostic at '+width+'px',JSON.stringify(await page.evaluate(()=>{
        const button=document.querySelector('#conversation-details-panel .sidebar-panel-close')
        const r=button?.getBoundingClientRect()
        const hit=r&&document.elementFromPoint(r.x+r.width/2,r.y+r.height/2)
        return {button:r?.toJSON(),hit:hit?.outerHTML.slice(0,500),panel:document.querySelector('#conversation-details-panel')?.getBoundingClientRect().toJSON()}
      })))
      throw error
    }
    const layout=await measure()
    assert.ok(layout.info&&layout.info.width>225,'Info must have usable width: '+JSON.stringify(layout))
    assert.ok(layout.width<=width+3,'Info must not cause horizontal overflow')
    assert.ok(layout.info.left>=0&&layout.info.right<=width+1,'Info remains within viewport')
    assert.ok(['absolute','fixed'].includes(layout.position),'Right-hand info is an overlay')
    assert.ok(layout.closeClickable,'Info close button must be accessible: '+JSON.stringify(layout))
    if(width>=1420){
      assert.ok(layout.nav.right<=layout.chat.left+2,'Channels precede the chat')
      assert.ok(Math.abs(layout.info.width-292)<=1,'Wide desktop overlay retains its 292px contract')
      assert.ok(layout.info.right>=layout.chat.right-2,'Overlay anchors to the right edge of chat')
    }
    await details.getByRole('button',{name:'Đóng thông tin hội thoại',exact:true}).click()
    await details.waitFor({state:'hidden'})
    const closed=await measure()
    assert.ok(Math.abs(closed.chat.width-layout.chat.width)<=2,'Opening details must not resize chat')
    await page.locator('.chat-head').getByRole('button',{name:'Thông tin hội thoại',exact:true}).filter({visible:true}).click()
    await details.waitFor({state:'visible'})
    console.log('PASS right-side conversation info overlay and close at '+width+'px')
  }
  await page.setViewportSize({width:1478,height:850})
  await page.screenshot({path:resolve(dir,'group-channels-with-conversation-info.png'),fullPage:true})
  await details.getByRole('button',{name:'Đóng thông tin hội thoại'}).click()
  assert.equal(await page.locator('#conversation-details-panel').count(),0,
    'Closing conversation info must restore the wider chat')
  await page.locator('.translate-controls').getByRole('button',{name:'Thông tin hội thoại'}).click()
  await details.getByRole('heading',{name:'Thông tin hội thoại'}).waitFor()
  await details.getByRole('button',{name:'Thành viên và quản lý nhóm',exact:true}).waitFor({state:'visible'})
  assert.ok(await details.getByRole('button',{name:/File phương tiện, liên kết/}).isVisible(),
    'Media, files and links must have one shared entry')
  await details.locator('.conversation-shared-preview-grid img').first().waitFor()
  assert.equal(await details.locator('.conversation-shared-preview-grid img').count(),4,
    'Show four actual shared images in Facebook-like thumbnails')
  const mediaCols=await details.locator('.conversation-shared-preview-grid').evaluate(el=>
    getComputedStyle(el).gridTemplateColumns.split(' ').length)
  assert.equal(mediaCols,2,'Facebook-like album preview shows 2 columns with 2 rows')
  assert.ok(await details.locator('.conversation-shared-preview-grid img').first().evaluate(img => img.complete && img.naturalWidth > 0),
    'Preview thumbnail must load an actual image')
  await details.locator('.conversation-shared-preview-grid button').first().click()
  await page.getByRole('dialog',{name:'Xem ảnh và video'}).waitFor()
  await page.getByRole('button',{name:'Đóng trình xem ảnh'}).click()
  assert.ok(await details.isVisible(),'Closing the image viewer returns to conversation details')
  assert.equal(await details.locator('.conversation-shared-preview-types').count(),0,
    'No extra image, file, or link shortcuts below the preview')
  const previewAboveTitle=await details.locator('.conversation-shared-preview').evaluate(el => {
    const preview=el.querySelector('.conversation-shared-preview-grid, .conversation-shared-preview-empty')
    const title=el.querySelector('.conversation-shared-preview-title')
    return Boolean(preview && title && preview.getBoundingClientRect().bottom <= title.getBoundingClientRect().top)
  })
  assert.ok(previewAboveTitle,'The media preview must be above the File phương tiện, liên kết row')
  await details.getByRole('button',{name:'File phương tiện, liên kết'}).click()
  const shared=page.getByRole('dialog',{name:'Nội dung đã chia sẻ'})
  await shared.getByRole('button',{name:'Tệp',exact:true}).click()
  await shared.getByText('Tài liệu nhóm.pdf').waitFor()
  await shared.getByRole('button',{name:'Liên kết',exact:true}).click()
  await shared.getByText('https://example.com/group').first().waitFor()
  await shared.getByRole('button',{name:'Đóng',exact:true}).click()
  assert.equal(await shared.count(),0,'Closing shared content dismisses only the media dialog')
  await details.getByRole('button',{name:'Thành viên và quản lý nhóm',exact:true}).waitFor()
  console.log('PASS media preview above the single shared content entry, without extra shortcuts')
  // A deployed backend may return [] for older messages with a NULL channel_id.
  // Both thumbnail and dialog must recover actual chat attachments/links.
  legacySharedResponse = true
  await details.getByRole('button',{name:'Đóng thông tin hội thoại'}).click()
  await page.locator('.translate-controls').getByRole('button',{name:'Thông tin hội thoại'}).click()
  await details.locator('.conversation-shared-preview-grid img').first().waitFor()
  assert.equal(await details.locator('.conversation-shared-preview-grid img').count(),1,
    'Legacy shared-content fallback finds an image preview in chat history')
  assert.equal(await details.locator('.conversation-shared-preview-grid video').count(),1,
    'Legacy shared-content fallback finds a video preview in chat history')
  await details.getByRole('button',{name:'File phương tiện, liên kết'}).click()
  const recovered=page.getByRole('dialog',{name:'Nội dung đã chia sẻ'})
  await recovered.locator('.shared-media-card').first().waitFor()
  assert.equal(await recovered.locator('.shared-media-card').count(),2,
    'Legacy shared-content fallback restores image and video in the media dialog')
  await recovered.getByRole('button',{name:'Tệp',exact:true}).click()
  await recovered.getByText('Tài liệu nhóm.pdf').waitFor()
  await recovered.getByRole('button',{name:'Liên kết',exact:true}).click()
  await recovered.getByText('https://example.com/group').first().waitFor()
  await recovered.getByRole('button',{name:'Đóng',exact:true}).click()
  assert.ok(await details.isVisible(),'Close shared content to return to conversation info after fallback')
  legacySharedResponse = false
  console.log('PASS fallback to chat history restores older image, video, file and link')
  assert.equal(await details.locator('.conversation-channel-list').count(),0,
    'Channels must stay in the left channel sidebar and not in Conversation Info')
  // Current information menu is grouped by purpose, with governance one level deeper.
  for(const removed of ['Gọi thoại','Gọi video','Dịch AI','Ảnh & video','Tệp tin','Liên kết']){
    assert.equal(await details.getByRole('button',{name:removed,exact:true}).count(),0,removed+' is not a duplicate info shortcut')
  }
  const groupMenu=details.locator('section.conversation-info-group-menu[aria-label="Quản lý nhóm"]')
  await groupMenu.getByRole('button',{name:'Thành viên và quản lý nhóm',exact:true}).waitFor()
  const createTrigger=groupMenu.getByRole('button',{name:'Tạo kênh',exact:true})
  await createTrigger.waitFor({state:'visible'})
  assert.equal(await page.locator('.chat-head').getByRole('button',{name:'Tạo kênh',exact:true}).count(),0,'No channel dropdown in message header')
  console.log('PASS grouped conversation management and shared media entry')

  for (const width of [390, 1478]) {
    await page.setViewportSize({width,height:850})
    const styles=await details.evaluate(root=>{
      const controls=[...root.querySelectorAll('section[aria-label="Quản lý nhóm"] > button')]
      const standard=controls.find(element=>element.textContent?.includes('Thành viên và quản lý nhóm'))
      const create=controls.find(element=>element.textContent?.trim()==='Tạo kênh')
      if (!standard || !create) return null
      const inspect=el=>{
        const style=getComputedStyle(el)
        const icon=el.querySelector('svg')
        return {
          height:el.getBoundingClientRect().height,
          padding:style.padding,
          background:style.backgroundColor,
          color:style.color,
          radius:style.borderRadius,
          fontSize:style.fontSize,
          fontWeight:style.fontWeight,
          gap:style.gap,
          iconWidth:icon?.getBoundingClientRect().width,
          iconColor:icon ? getComputedStyle(icon).color : null,
        }
      }
      return {standard:inspect(standard),create:inspect(create)}
    })
    assert.ok(styles,'Both group option buttons must be present')
    assert.deepEqual(styles.create,styles.standard,'Create channel action must match other options at '+width+'px')
    console.log('PASS create channel matches sibling option styles at '+width+'px')
  }
  await page.setViewportSize({width:1478,height:850})
  await createTrigger.click()
  const createForm=details.locator('.conversation-info-create-channel')
  assert.ok(await createForm.getByText('Chỉ trưởng nhóm có quyền tạo kênh.').isVisible())
  assert.ok(await createForm.getByRole('button',{name:'Hủy'}).isVisible())
  assert.ok(await createForm.getByRole('textbox',{name:'Mô tả kênh mới'}).isVisible())
  await page.screenshot({path:resolve(dir,'create-channel-form-info-menu.png'),fullPage:true})
  await createForm.getByRole('textbox',{name:'Tên kênh mới'}).fill('Backend API')
  await createForm.getByRole('textbox',{name:'Mô tả kênh mới'}).fill('Tài liệu backend')
  await Promise.all([
    page.waitForResponse(response=>response.url().endsWith('/api/conversations/91/channels')&&response.request().method()==='POST'),
    createForm.getByRole('button',{name:'Tạo kênh',exact:true}).click(),
  ])
  const backendChannel=channelSidebar.getByRole('button',{name:/Mở kênh Backend API/})
  await backendChannel.waitFor()
  assert.equal(await backendChannel.getAttribute('aria-current'),'page','New channel is automatically selected')
  assert.ok(calls.includes('POST /api/conversations/91/channels'))
  // Creation changes the selected room; explicitly dismiss the right-hand overlay
  // before testing the composer, which it can cover.
  if(await details.isVisible()) await details.getByRole('button',{name:'Đóng thông tin hội thoại',exact:true}).click()
  await details.waitFor({state:'hidden'})
  await page.locator('.chat-head').getByText('Backend API',{exact:true}).waitFor({state:'visible'})
  assert.equal(await page.locator('.messages').getByText('Chào mọi người, đây là nhóm ChatNet.').count(),0,'General chat messages cannot leak into a private channel')
  await page.getByRole('textbox',{name:'Tin nhắn',exact:true}).fill('Tin nhắn trong kênh riêng')
  const send=page.getByRole('button',{name:'Gửi tin nhắn',exact:true})
  await send.click({trial:true,timeout:5000})
  try { await Promise.all([
    page.waitForResponse(response=>response.url().includes('/api/conversations/91/messages')&&response.request().method()==='POST',{timeout:10000}),
    send.click(),
  ]) } catch(error) { console.error('Channel send diagnostic:', JSON.stringify({calls:calls.slice(-25),text:await page.locator('body').innerText().then(value=>value.slice(-1800)),errors}));throw error }
  assert.equal(payloads.find(item=>item.channelId===201)?.text,'Tin nhắn trong kênh riêng')
  await page.locator('.messages').getByText('Tin nhắn trong kênh riêng').waitFor()
  const ownAvatar=page.locator('.messages .message.channel-message.mine .chat-message-sender-avatar')
  assert.equal(await ownAvatar.count(),0,'Own group messages must not render an avatar')
  await channelSidebar.getByRole('button',{name:/Mở kênh Thảo luận chung/}).click()
  await page.locator('.messages').getByText('Chào mọi người, đây là nhóm ChatNet.').waitFor()
  assert.equal(await page.locator('.messages').getByText('Tin nhắn trong kênh riêng').count(),0)
  console.log('PASS owner creates channels inside group information options, no header dropdown')

  await page.locator('.translate-controls').getByRole('button',{name:'Thông tin hội thoại'}).click()
  await channelSidebar.getByRole('button',{name:/Mở kênh Backend API/}).click()
  await page.locator('.messages').getByText('Tin nhắn trong kênh riêng').waitFor()
  const realtimeMessage={...sampleMsg,id:991,channelId:201,senderId:2,text:'Realtime trong kênh Backend API',createdAt:new Date().toISOString()}
  channelMessages.push(realtimeMessage)
  await page.evaluate(message=>window.__chatnetTestSSE.emit('update',{type:'message',conversationId:91,message:message}),realtimeMessage)
  await page.locator('.messages').getByText('Realtime trong kênh Backend API').waitFor()
  const otherAvatar=page.locator('.messages .message.channel-message:not(.mine) .chat-message-sender-avatar')
  for (const width of [320, 390, 768, 1478]) {
    await page.setViewportSize({width,height:850})
    assert.equal(await ownAvatar.count(),0,'Own message must not have an avatar at '+width+'px')
    assert.ok(await otherAvatar.isVisible(),'Member avatar should be visible in channel at '+width+'px')
    const measures=await page.evaluate(() => {
      const entries=[...document.querySelectorAll('.message.channel-message .chat-message-sender-avatar')]
      return entries.map(el=>({display:getComputedStyle(el).display,width:el.getBoundingClientRect().width}))
    })
    assert.ok(measures.length>=1 && measures.every(m=>m.display!=='none' && m.width>=25),
      'Incoming member avatar must remain visible at '+width+'px: '+JSON.stringify(measures))
    console.log('PASS sender avatars only on incoming group messages at '+width+'px')
  }
  await page.setViewportSize({width:1478,height:850})
  console.log('PASS realtime message is rendered with its sender avatar in the active channel')

  console.log('PASS channel sidebar switches timelines independently of information panel')

  await page.locator('.translate-controls').getByRole('button',{name:'Thông tin hội thoại'}).click()
  await channelSidebar.getByRole('button',{name:/Mở kênh Thảo luận chung/}).click()
  await page.locator('.translate-controls').getByRole('button',{name:'Thông tin hội thoại'}).click()
  await details.getByRole('button',{name:'Thành viên và quản lý nhóm',exact:true}).click()
  const sidebar=page.locator('.group-settings-sidebar')
  await sidebar.getByRole('button',{name:/Xem danh sách 3 thành viên nhóm/}).waitFor()
  assert.equal(await sidebar.locator('.group-settings-tabs').count(),0,'Original group management layout must remain unchanged')
  assert.equal(await sidebar.getByRole('button',{name:'Đổi tên nhóm'}).count(),0,'Rename must be removed from group settings')
  assert.ok(calls.includes('GET /api/conversations/91/members'))
  await sidebar.getByRole('button',{name:/Xem danh sách 3 thành viên nhóm/}).click()
  await sidebar.getByText('Linh Anh').first().waitFor()
  await sidebar.getByRole('button',{name:'Quay lại quản lý nhóm'}).click()
  await sidebar.locator('.group-invite-friend').first().click()
  await Promise.all([
    page.waitForResponse(response=>response.url().endsWith('/api/conversations/91/members')&&response.request().method()==='POST'),
    sidebar.locator('.group-invite-submit').click(),
  ])
  assert.ok(calls.includes('POST /api/conversations/91/members'))
  const navigation=sidebar.getByRole('navigation',{name:'Danh mục quản lý nhóm'})
  for (const label of ['Thành viên','Thông tin cộng đồng','Quyền quản trị','Yêu cầu tham gia','Nội quy nhóm','Thông báo','Tệp đã chia sẻ','Nhật ký hoạt động'])
    assert.ok(await navigation.getByRole('button',{name:label,exact:true}).isVisible(),label+' must be reachable in group management')
  assert.equal(await navigation.getByRole('button',{name:'Vào trò chuyện'}).count(),0,'Remove the redundant back-to-chat menu item')
  await navigation.getByRole('button',{name:'Quyền quản trị',exact:true}).click()
  await sidebar.locator('.group-governance').getByText('Cho phép admin mời người và tạo link').waitFor()
  assert.ok(calls.includes('GET /api/conversations/91/group-settings'))
  assert.equal(await sidebar.locator('.group-governance').getByText('Cho phép admin đổi tên nhóm').count(),0)
  await navigation.getByRole('button',{name:'Yêu cầu tham gia',exact:true}).click()
  await sidebar.locator('.group-governance').getByText('Chưa có yêu cầu đang chờ.').waitFor()
  await navigation.getByRole('button',{name:'Nhật ký hoạt động',exact:true}).click()
  await sidebar.locator('.group-governance').getByText('Chưa có hoạt động quản trị được ghi nhận.').waitFor()

  await navigation.getByRole('button',{name:'Thông tin cộng đồng',exact:true}).click()
  await sidebar.getByRole('textbox',{name:'Mô tả cộng đồng'}).fill('Cộng đồng ChatNet mới')
  await Promise.all([
    page.waitForResponse(response=>response.url().endsWith('/api/conversations/91/community')&&response.request().method()==='PATCH'),
    sidebar.getByRole('button',{name:'Lưu thông tin'}).click(),
  ])
  assert.equal(profile.description,'Cộng đồng ChatNet mới')
  await navigation.getByRole('button',{name:'Nội quy nhóm',exact:true}).click()
  await sidebar.getByRole('textbox',{name:'Nội quy cộng đồng'}).fill('Tôn trọng và chia sẻ tích cực')
  await Promise.all([
    page.waitForResponse(response=>response.url().endsWith('/api/conversations/91/community')&&response.request().method()==='PATCH'),
    sidebar.getByRole('button',{name:'Lưu nội quy'}).click(),
  ])
  assert.equal(profile.rules,'Tôn trọng và chia sẻ tích cực')
  await navigation.getByRole('button',{name:'Thông báo',exact:true}).click()
  await sidebar.getByRole('checkbox',{name:'Thông báo tin nhắn mới'}).uncheck()
  await Promise.all([
    page.waitForResponse(response=>response.url().endsWith('/api/conversations/91/notification-settings')&&response.request().method()==='PUT'),
    sidebar.getByRole('button',{name:'Lưu cài đặt'}).click(),
  ])
  assert.equal(prefs.messageNotifications,false)
  console.log('PASS member directory, permissions, requests, community info, rules, notifications and audit in group management menu')

  for (const width of [390,768,1478]) {
    await page.setViewportSize({width,height:850})
    assert.ok(await navigation.isVisible(),'Group management navigation at '+width+'px')
    const layout=await navigation.evaluate(nav=>{
      const buttons=[...nav.querySelectorAll('button')]
      const rects=buttons.map(button=>button.getBoundingClientRect())
      return {columns:getComputedStyle(nav).gridTemplateColumns, rows:rects.map(r=>({top:r.top,bottom:r.bottom,width:r.width})), navWidth:nav.getBoundingClientRect().width}
    })
    assert.equal(layout.rows.length,8,'Only 8 group management actions must remain')
    assert.ok(layout.rows.every((row,index)=>row.width>layout.navWidth-35 && (index===0||row.top>=layout.rows[index-1].bottom-1)),'Group management menu must be a single vertical column at '+width+'px: '+JSON.stringify(layout))
    const measured=await page.evaluate(()=>({viewport:innerWidth,scrollWidth:document.documentElement.scrollWidth}))
    assert.ok(measured.scrollWidth<=measured.viewport+3,'Group management overflow at '+width+'px')
    await page.screenshot({path:resolve(dir,'group-management-'+width+'.png'),fullPage:true})
    console.log('PASS group management responsive '+width+'px')
  }
  await page.setViewportSize({width:1478,height:850})
  await navigation.getByRole('button',{name:'Tệp đã chia sẻ',exact:true}).click()
  const groupFiles=page.getByRole('dialog',{name:'Nội dung đã chia sẻ'})
  await groupFiles.getByText('Tài liệu nhóm.pdf',{exact:true}).waitFor()
  await groupFiles.getByRole('button',{name:'Đóng',exact:true}).click()
  await sidebar.waitFor({state:'hidden'})
  console.log('PASS shared files directly from group management')

  await page.getByRole('textbox',{name:'Tin nhắn',exact:true}).fill('Tin nhắn mới từ nhóm')
  await Promise.all([
    page.waitForResponse(response=>response.url().endsWith('/api/conversations/91/messages')&&response.request().method()==='POST'),
    page.getByRole('button',{name:'Gửi tin nhắn',exact:true}).click(),
  ])
  assert.ok(payloads.some(item=>item.text==='Tin nhắn mới từ nhóm'&& !item.channelId))
  console.log('PASS normal group messaging remains in Messages')

  for(const width of [320,375,390,768,1024,1478]){
    await page.setViewportSize({width,height:850})
    const state=await page.evaluate(()=>({viewport:innerWidth,scrollWidth:document.documentElement.scrollWidth}))
    assert.ok(state.scrollWidth<=state.viewport+3,'Chat overflow at '+width+'px '+JSON.stringify(state))
    console.log('PASS chat responsive '+width+'px')
  }
  members[0].role='admin'
  members[1].role='owner'
  await page.setViewportSize({width:1478,height:850})
  await page.goto(origin+'/chat',{waitUntil:'domcontentloaded'})
  const listRow=page.locator('.desktop-conversation-rail-entry').filter({hasText:'Team ChatNet'})
  await listRow.locator('.desktop-conversation-rail-avatar').click()
  await channelSidebar.getByRole('button',{name:/Mở kênh Thảo luận chung/}).click()
  await page.locator('.translate-controls').getByRole('button',{name:'Thông tin hội thoại'}).click()
  await details.getByRole('button',{name:'Thành viên và quản lý nhóm',exact:true}).waitFor()
  assert.equal(await details.getByRole('button',{name:'Tạo kênh',exact:true}).count(),0,'Admin must not see owner-only creation in information')
  assert.equal(await channelSidebar.locator('.chat-topic-create').count(),0,'Admin must not see owner-only creation in channel picker')
  await details.getByRole('button',{name:'Đóng thông tin hội thoại'}).click()
  await details.waitFor({state:'hidden'})
  console.log('PASS only the owner sees create channel actions')

  // Fresh unread scenario: previous navigation has intentionally read design.
  channels.find(item=>item.id===202).unreadCount=1
  groups[0].unreadCount=1
  await page.setViewportSize({width:390,height:850})
  await page.goto(origin+'/chat',{waitUntil:'domcontentloaded'})
  const mobileGroup=page.locator('.conversation-avatar-rail-item').filter({hasText:'Team ChatNet'})
  // The inbox opens expanded on mobile; assert the actually visible badge.
  const unreadBadge=mobileGroup.locator('.conversation-rail-compact-unread:visible, .conversation-avatar-rail-count:visible')
  await unreadBadge.getByText('1',{exact:true}).waitFor()
  await mobileGroup.locator('.conversation-avatar-rail-photo').click()
  await channelSidebar.getByRole('button',{name:/Mở kênh Thiết kế giao diện/}).click()
  await page.locator('.chat-head').getByText('Thiết kế giao diện',{exact:true}).waitFor({state:'visible'})
  await page.locator('.chat-head').getByRole('button',{name:'Quay lại danh sách kênh',exact:true}).click()
  await page.locator('.mobile-topic-header-slot').getByRole('button',{name:'Quay lại danh sách',exact:true}).click()
  await mobileGroup.waitFor({state:'visible'})
  await mobileGroup.locator('.conversation-rail-compact-unread, .conversation-avatar-rail-count').first().waitFor({state:'detached'})
  assert.equal(await unreadBadge.count(),0,'No visible unread badge remains')
  assert.equal(groups[0].unreadCount,0,'Reading remaining channel clears the group unread count')
  console.log('PASS mobile back navigation and group unread count clears')
  await page.setViewportSize({width:1478,height:850})
  await page.goto(origin+'/chat',{waitUntil:'domcontentloaded'})
  channelUnreadMetricsEnabled = false
  await listRow.locator('.desktop-conversation-rail-avatar').click()
  await page.evaluate(() => window.dispatchEvent(new CustomEvent('chatnet:group-community-updated',{detail:{conversationId:91}})))
  await page.locator('.group-channel-sidebar').getByText('Số tin chưa đọc theo kênh chưa khả dụng. Cần cập nhật backend.').waitFor()
  console.log('PASS old backend without per-channel unread metadata is clearly identified instead of showing false badges')
  // Photo picker shared with both personal avatar and cover. Canceling never uploads.
  await page.locator('.app-sidebar').getByRole('button',{name:'Cá nhân'}).click()
  const openPersonalAvatar=async()=>{
    await page.getByRole('button',{name:'Tùy chọn ảnh đại diện',exact:true}).click()
    await page.getByRole('menuitem',{name:'Đổi ảnh đại diện',exact:true}).click()
    await page.getByRole('dialog',{name:'Đổi ảnh đại diện',exact:true}).waitFor()
  }
  await openPersonalAvatar()
  const personalPhotoModal=page.getByRole('dialog',{name:'Đổi ảnh đại diện',exact:true})
  assert.ok(await personalPhotoModal.getByText('Đổi ảnh đại diện').isVisible())
  await personalPhotoModal.getByLabel('Tệp ảnh đại diện').setInputFiles({
    name:'oversized.png',mimeType:'image/png',buffer:Buffer.alloc(13*1024*1024,2)
  })
  await personalPhotoModal.getByRole('alert').getByText(/vượt quá 12 MB/).waitFor()
  assert.ok(await personalPhotoModal.getByRole('button',{name:'Lưu ảnh'}).isDisabled())
  assert.equal(personalPhotoUpdates.length,0,'Oversized personal avatar must not upload')
  await page.keyboard.press('Escape')
  await personalPhotoModal.waitFor({state:'hidden'})
  assert.equal(await personalPhotoModal.count(),0,'Cancel should close personal avatar editor')
  assert.equal(personalPhotoUpdates.length,0,'Cancel must never modify personal photos')
  await page.locator('.profile-page-cover-action').click()
  const coverModal=page.locator('.group-photo-modal')
  await coverModal.getByText('Đổi ảnh bìa').waitFor()
  assert.ok(await coverModal.locator('.group-photo-preview.cover').isVisible())
  await coverModal.getByLabel('Tệp ảnh bìa').setInputFiles({
    name:'cover.png',mimeType:'image/png',
    buffer:Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScL/nwAAAABJRU5ErkJggg==','base64')
  })
  assert.equal(personalPhotoUpdates.length,0,'Selecting a file must not upload until Save')
  await Promise.all([
    page.waitForResponse(response=>response.url().endsWith('/api/profile/media')&&response.request().method()==='PUT'),
    coverModal.getByRole('button',{name:'Lưu ảnh'}).click()
  ])
  await coverModal.waitFor({state:'hidden'})
  assert.equal(personalPhotoUpdates[0].kind,'cover')
  assert.ok(personalPhotoUpdates[0].attachment?.storageRef)
  await openPersonalAvatar()
  await personalPhotoModal.getByLabel('Tệp ảnh đại diện').setInputFiles({
    name:'avatar.png',mimeType:'image/png',
    buffer:Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScL/nwAAAABJRU5ErkJggg==','base64')
  })
  await Promise.all([
    page.waitForResponse(response=>response.url().endsWith('/api/profile/media')&&response.request().method()==='PUT'),
    personalPhotoModal.getByRole('button',{name:'Lưu ảnh'}).click()
  ])
  assert.equal(personalPhotoUpdates[1].kind,'avatar')
  await personalPhotoModal.waitFor({state:'hidden'})
  await openPersonalAvatar()
  await personalPhotoModal.getByRole('button',{name:'Gỡ ảnh'}).click()
  await Promise.all([
    page.waitForResponse(response=>response.url().endsWith('/api/profile/media')&&response.request().method()==='PUT'),
    personalPhotoModal.getByRole('button',{name:'Lưu ảnh'}).click()
  ])
  assert.equal(personalPhotoUpdates[2].attachment,null)
  assert.equal(personalProfile.avatarSet,false)
  console.log('PASS shared profile avatar/cover picker, oversized warning, cancel and remove')

  assert.deepEqual(errors,[])
  console.log('PASS current Feed community discovery and Chat group menu checks')
  await context.close()
} finally {await browser?.close();await vite.close()}