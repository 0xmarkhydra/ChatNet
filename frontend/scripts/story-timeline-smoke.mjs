import assert from 'node:assert/strict'
import { chromium } from 'playwright'
const browser = await chromium.launch({ headless: true, args: ['--autoplay-policy=no-user-gesture-required'] })
try {
  const page = await browser.newPage({ reducedMotion: 'reduce' })
  const count = 44100 * 3
  const wav = Buffer.alloc(44 + count * 2)
  wav.write('RIFF',0); wav.writeUInt32LE(wav.length-8,4); wav.write('WAVEfmt ',8); wav.writeUInt32LE(16,16); wav.writeUInt16LE(1,20); wav.writeUInt16LE(1,22); wav.writeUInt32LE(44100,24); wav.writeUInt32LE(88200,28); wav.writeUInt16LE(2,32); wav.writeUInt16LE(16,34); wav.write('data',36); wav.writeUInt32LE(count*2,40)
  for (let i=0;i<count;i++) wav.writeInt16LE(Math.round(Math.sin(i*2*Math.PI*440/44100)*2000),44+i*2)
  await page.route('https://api.jamendo.com/**', route => route.fulfill({json:{headers:{status:'success'},results:[{id:'123456',audio:'https://music-fixture.invalid/test.wav'}]},headers:{'access-control-allow-origin':'*'}}))
  await page.route('https://music-fixture.invalid/**', route => route.fulfill({body:wav,contentType:'audio/wav',headers:{'access-control-allow-origin':'*'}}))
  await page.goto(process.argv[2] || 'http://127.0.0.1:5191/', {waitUntil:'domcontentloaded'})
  await page.evaluate(async () => {
    const entry = await fetch('/src/main.tsx').then(r=>r.text())
    const react = (await import(entry.match(/"(\/node_modules\/\.vite\/deps\/react\.js\?v=[^"]+)"/)[1])).default
    const dom = (await import(entry.match(/"(\/node_modules\/\.vite\/deps\/react-dom_client\.js\?v=[^"]+)"/)[1])).default
    const {default:Viewer} = await import('/src/features/feed/components/StoryViewer.tsx')
    const canvas=document.createElement('canvas'); canvas.width=160; canvas.height=284
    const ctx=canvas.getContext('2d'); const stream=canvas.captureStream(25)
    const mime=['video/mp4','video/webm;codecs=vp8','video/webm'].find(t=>MediaRecorder.isTypeSupported(t))
    const recorder=new MediaRecorder(stream,{mimeType:mime})
    const chunks=[]; recorder.ondataavailable=e=>chunks.push(e.data)
    const stopped=new Promise(resolve=>recorder.onstop=resolve)
    const draw=()=>{ctx.fillStyle='#345678';ctx.fillRect(0,0,160,284);ctx.fillStyle='white';ctx.fillRect(10,10,Math.random()*90,4)}
    draw();recorder.start(); const timer=setInterval(draw,40)
    await new Promise(r=>setTimeout(r,5200));recorder.stop();await stopped;clearInterval(timer);stream.getTracks().forEach(t=>t.stop())
    const blob=new Blob(chunks,{type:recorder.mimeType.split(';')[0]})
    const url=URL.createObjectURL(blob)
    localStorage.setItem('chatnet-story-muted','false')
    const host=document.createElement('div');document.body.append(host)
    const root=dom.createRoot(host)
    const story={id:111,author:'test',createdAt:new Date().toISOString(),expiresAt:'2099-01-01T00:00:00Z',attachment:{kind:'video',url,name:'test-video'},music:{provider:'jamendo',trackId:'123456',title:'Test',artist:'Test',start:0,duration:1.5}}
    window.__timelineSmoke={root,host,closed:[],url}
    root.render(react.createElement(Viewer,{mode:'highlight',title:'Test',activeStory:story,stories:[story],setActiveStoryId:id=>window.__timelineSmoke.closed.push(id)}))
  })
  const video=page.locator('[data-slot="story-viewer"] video').last()
  await video.waitFor()
  await page.waitForFunction(()=>window.__timelineSmoke.host.querySelector('video').currentTime>0.4,null,{timeout:10000})
  const first=await page.evaluate(()=>{const h=window.__timelineSmoke.host;const v=h.querySelector('video');const b=h.querySelector('[role="progressbar"] span span');return {time:v.currentTime,duration:v.duration,scale:Number(b.style.transform.match(/scaleX\((.*)\)/)?.[1]),width:b.getBoundingClientRect().width,parentWidth:b.parentElement.getBoundingClientRect().width}})
  await page.waitForFunction(()=>window.__timelineSmoke.host.querySelector('video').currentTime>2.8,null,{timeout:10000})
  const later=await page.evaluate(()=>{const h=window.__timelineSmoke.host;const v=h.querySelector('video');const b=h.querySelector('[role="progressbar"] span span');return {time:v.currentTime,scale:Number(b.style.transform.match(/scaleX\((.*)\)/)?.[1]),closed:window.__timelineSmoke.closed.length}})
  assert.ok(first.scale>0 && first.scale<1 && first.width>0)
  assert.ok(later.scale>first.scale)
  assert.equal(later.closed,0)
  await page.waitForFunction(()=>window.__timelineSmoke.closed.includes(null),null,{timeout:10000})
  console.log(JSON.stringify({first,later,closed:true}))
  await page.evaluate(()=>{const {root,url}=window.__timelineSmoke;root.unmount();URL.revokeObjectURL(url)})
} finally {await browser.close()}
