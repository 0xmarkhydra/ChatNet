import assert from 'node:assert/strict'
import { chromium } from 'playwright'
import { createServer } from 'vite'
import { fileURLToPath } from 'node:url'
const root=fileURLToPath(new URL('../',import.meta.url))
process.env.VITE_STORY_REPLY_REFERENCE='1'
const vite=await createServer({root,server:{host:'127.0.0.1',port:5290,strictPort:false}})
await vite.listen()
const origin='http://127.0.0.1:'+vite.httpServer.address().port
const browser=await chromium.launch({headless:true})
const session={token:'mock.'+Buffer.from(JSON.stringify({exp:4102444800})).toString('base64url')+'.signed',refreshToken:'m'.repeat(43),sessionId:'story-reply-audit',user:{id:1,username:'layout_tester',displayName:'Layout Tester',email:'layout@example.com'}}
const conversation={id:12,type:'direct',name:'Minh Anh',otherUserId:2,otherUsername:'minhanh',memberCount:2,unreadCount:0,createdAt:'2026-11-05T06:30:00Z',lastMessageAt:'2026-11-05T06:30:00Z'}
const story={id:29,author:'minhanh',authorDisplayName:'Minh Anh',attachment:{storageRef:'test/story.jpg',kind:'image',name:'Story fixture',sizeBytes:1000,contentType:'image/jpeg',url:origin+'/default-profile-cover.jpg'},createdAt:'2026-12-08T10:00:00Z',expiresAt:'2099-01-01T00:00:00Z'}
try {
 for(const scenario of ['composer','legacy','lookup403','storageFail','e2ee','offlineLookup','missingAck','pendingEncryption','offlineBeforeSend','offlineAfterVerify']){
  const context=await browser.newContext({viewport:scenario==='composer'?{width:390,height:844}:{width:1440,height:900},serviceWorkers:'block',reducedMotion:'reduce'})
  const page=await context.newPage()
  const requests={direct:0,sent:0,encryption:0,body:null};const errors=[];let releaseLookup;const holdLookup=new Promise(resolve=>{releaseLookup=resolve})
  page.on('pageerror',err=>errors.push(err.message))
  await page.addInitScript(({session,scenario})=>{
   localStorage.setItem('chatnet-session',JSON.stringify(session))
   window.EventSource=class extends EventTarget{close(){}}
   if(scenario==='offlineBeforeSend'||scenario==='offlineAfterVerify'){
    window.__replyOffline=scenario==='offlineBeforeSend'
    Object.defineProperty(navigator,'onLine',{configurable:true,get:()=>!window.__replyOffline})
   }
   if(scenario==='storageFail'){const original=Storage.prototype.setItem;Storage.prototype.setItem=function(key,value){if(key.startsWith('chatnet:outbox:v2:'))throw new DOMException('QA quota','QuotaExceededError');return original.call(this,key,value)}}
  },{session,scenario})
  await page.route(url=>url.pathname.startsWith('/api/'),async route=>{
   const req=route.request(),path=new URL(req.url()).pathname
   const json=(data,status=200)=>route.fulfill({status,contentType:'application/json',body:JSON.stringify(data)})
   if(path==='/api/conversations/direct'&&req.method()==='POST'){
     requests.direct++
     if(scenario==='composer')await holdLookup
     if(scenario==='lookup403')return json({error:'QA forbidden'},403)
     if(scenario==='offlineLookup')return route.abort('internetdisconnected')
     return json(conversation)
   }
   if(path.endsWith('/e2ee/status')){
    requests.encryption++
    if(scenario==='offlineAfterVerify'&&requests.encryption===1)await page.evaluate(()=>{window.__replyOffline=true;window.dispatchEvent(new Event('offline'))})
    return json({mode:scenario==='e2ee'?'e2ee':'legacy',autoEnabled:scenario==='pendingEncryption'})
   }
   if(path==='/api/conversations/12/messages'&&req.method()==='POST'){
    requests.sent++;requests.body=req.postDataJSON()
    return json({id:90,conversationId:12,senderId:1,sender:session.user.username,clientId:requests.body.clientId,...(scenario==='missingAck'?{}:{replyToStoryId:requests.body.replyToStoryId}),text:requests.body.text,attachments:[],createdAt:new Date().toISOString()})
   }
   return json(path==='/api/profile'?{username:session.user.username,displayName:session.user.displayName,updatedAt:'2026-11-17T00:00:00Z'}:path==='/api/preferences'?{autoTranslate:false,targetLanguage:'vi',appLocale:'vi'}:path==='/api/i18n/bundle'?{locale:'vi',version:'mock',messages:{}}:path==='/api/stories'?(scenario==='composer'?[story,{...story,id:30,createdAt:'2026-12-08T11:00:00Z'}]:[story]):path==='/api/conversations'?[conversation]:path==='/api/privacy'?{searchableByUsername:true,searchableByName:true}:[])
  })
  try{
   await page.goto(origin+'/',{waitUntil:'domcontentloaded'})
   await page.locator('[data-slot="story-card"]').filter({hasText:'Minh Anh'}).first().click({timeout:20000}).catch(async()=>{await page.getByRole('button',{name:/Xem Story của Minh Anh/}).first().click({timeout:10000})})
   const viewer=page.locator('[data-slot="story-viewer"]')
   await viewer.waitFor({timeout:10000})
   const input=viewer.locator('input').first()
   if(scenario==='composer'){
     const form=viewer.locator('[data-slot="story-reply-composer"]')
     const submit=form.locator('button[type=submit]')
     assert.equal(await submit.isDisabled(),true)
     await input.fill('a'.repeat(1800));assert.ok((await form.innerText()).includes('1800/2000'))
     await input.fill('QA reply message');await input.press('ArrowLeft');assert.equal(new URL(page.url()).pathname,'/stories/29')
     await input.press('Escape');assert.equal(await viewer.isVisible(),true);assert.equal(await input.inputValue(),'QA reply message')
     await submit.click();await page.waitForFunction(()=>document.querySelector('[data-slot="story-reply-composer"] button[type=submit]')?.getAttribute('aria-busy')==='true')
     assert.equal(await submit.isDisabled(),true)
     await form.evaluate(el=>el.requestSubmit());assert.equal(requests.direct,1)
     releaseLookup();await page.waitForFunction(()=>document.querySelector('[data-slot="story-reply-composer"] input')?.value==='')
     assert.ok((await form.innerText()).includes('hàng đợi'));await page.waitForFunction(()=>!Object.keys(localStorage).some(k=>k.startsWith('chatnet:outbox:v2:')));assert.equal(requests.sent,1)
     assert.equal(await viewer.isVisible(),true)
     await input.fill('draft on first');await input.blur();await page.keyboard.press('ArrowRight');await page.waitForURL('**/stories/30');await page.locator('[data-slot="story-viewer"][data-story-id="30"]').waitFor();await input.fill('draft on second');await input.blur();await page.keyboard.press('ArrowLeft');await page.waitForURL('**/stories/29');await page.locator('[data-slot="story-viewer"][data-story-id="29"]').waitFor();assert.equal(await input.inputValue(),'draft on first')
     assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth-document.documentElement.clientWidth),0)
     assert.deepEqual(errors,[]);console.log('PASS mobile composer: length, Escape, keyboard, pending lock, queue feedback, per-story draft, layout');continue
   }
   await input.fill('QA reply message')
   await viewer.locator('button[type=submit]').click()
   await page.waitForTimeout(1800)
   const result=await page.evaluate(()=>({path:location.pathname,viewer:!!document.querySelector('[data-slot="story-viewer"]'),draft:document.querySelector('[data-slot="story-viewer"] input')?.value??null,outbox:Object.keys(localStorage).filter(k=>k.startsWith('chatnet:outbox:v2:')).map(k=>{const item=JSON.parse(localStorage.getItem(k)).item;return {status:item.status,containsReply:item.text.includes('QA reply message'),storyId:item.replyToStoryId??null}})}))
   console.log(JSON.stringify({scenario,requests,result,errors:errors.slice(0,2)}))
   assert.equal(result.viewer,true,scenario+' keeps viewer open')
   assert.equal(result.path,'/stories/29')
   assert.deepEqual(errors,[])
   if(scenario==='offlineAfterVerify'){
     assert.equal(requests.sent,0);assert.equal(result.draft,'');assert.deepEqual(result.outbox,[{status:'queued',containsReply:true,storyId:29}])
     const savedClientId=await page.evaluate(()=>JSON.parse(localStorage.getItem(Object.keys(localStorage).find(k=>k.startsWith('chatnet:outbox:v2:')))).item.clientId)
     await page.evaluate(()=>{window.__replyOffline=false;window.dispatchEvent(new Event('online'))})
     await page.waitForFunction(()=>!Object.keys(localStorage).some(k=>k.startsWith('chatnet:outbox:v2:')),{},{timeout:10000})
     assert.equal(requests.sent,1);assert.equal(requests.body.clientId,savedClientId);assert.equal(requests.body.replyToStoryId,29)
     console.log('PASS offline reconnect reused original clientId and story reference')
   }else if(scenario==='legacy'||scenario==='missingAck'){
     assert.equal(requests.sent,1);assert.equal(requests.body.replyToStoryId,29);assert.equal(result.draft,'')
     if(scenario==='legacy')assert.equal(result.outbox.length,0)
     else assert.deepEqual(result.outbox,[{status:'unconfirmed',containsReply:true,storyId:29}])
   }else{assert.equal(requests.sent,0);assert.equal(result.draft,'QA reply message');assert.equal(result.outbox.length,0);assert.ok((await viewer.locator('[data-slot="story-reply-composer"]').innerText()).includes('thử lại'))}
  }catch(error){console.log(JSON.stringify({scenario,blocked:String(error).slice(0,800),requests,errors:errors.slice(0,2)}));throw error}
  finally{await context.close()}
 }
}finally{await browser.close();await vite.close()}
