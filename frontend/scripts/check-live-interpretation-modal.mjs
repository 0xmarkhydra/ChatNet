import assert from 'node:assert/strict'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { createServer } from 'vite'
import { chromium, webkit, devices } from 'playwright'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const path = '/__test-live-interpretation'
const html = '<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"></head><body><div id="root"></div><script type="module" src="/scripts/fixtures/live-interpretation-harness.tsx"></script></body></html>'
const server = await createServer({root, logLevel:'error', server:{host:'127.0.0.1',port:0,strictPort:false,proxy:{}}, plugins:[{
  name:'live-interpretation-test-harness',
  configureServer(server) {
    server.middlewares.use(async (req,res,next) => {
      if (req.url?.split('?')[0] !== path) return next()
      res.setHeader('Content-Type','text/html')
      res.end(await server.transformIndexHtml(path, html))
    })
  },
}]})
let browser
try {
  await server.listen()
  const address = server.httpServer.address()
  const url = 'http://127.0.0.1:' + address.port + path
  const useWebKit = process.argv.includes('--webkit')
  const engine = useWebKit ? webkit : chromium
  browser = await engine.launch({headless:true}).catch(error => {
    if (useWebKit || !String(error).includes("Executable doesn't exist")) throw error
    return chromium.launch({headless:true,channel:'chrome'})
  })
  for (const [width,height] of [[320,490],[375,667],[390,844],[430,932],[1280,800]]) {
    const mobile = width < 761
    const page = await browser.newPage({...mobile ? devices['iPhone 13'] : {},viewport:{width,height}})
    await page.goto(url)
    const shortcut = page.getByTestId('global-interpretation-shortcut')
    await shortcut.waitFor()
    const before = await shortcut.boundingBox()
    const x = before.x + before.width/2, y = before.y + before.height/2
    if (mobile && !useWebKit) {
      const cdp = await page.context().newCDPSession(page)
      await cdp.send('Input.dispatchTouchEvent',{type:'touchStart',touchPoints:[{x,y}]})
      for(let step=1;step<=5;step++) await cdp.send('Input.dispatchTouchEvent',{type:'touchMove',touchPoints:[{x:x-20*step,y:y-16*step}]})
      await cdp.send('Input.dispatchTouchEvent',{type:'touchEnd',touchPoints:[]})
      await cdp.detach()
    } else {
      await page.mouse.move(x,y)
      await page.mouse.down()
      await page.mouse.move(x-100,y-80,{steps:5})
      await page.mouse.up()
    }
    const after = await shortcut.boundingBox()
    assert.ok(after.x < before.x - 50 && after.y < before.y - 50, width + ': drag moves shortcut')
    assert.equal(await page.getByRole('dialog').count(),0,width + ': drag does not open')
    await page.getByRole('link',{name:'Open thread'}).click()
    await page.getByRole('link',{name:'Back to chats'}).waitFor()
    await shortcut.waitFor({state:'detached'})
    assert.equal(await shortcut.count(),0,width + ': hidden in conversation')
    await page.getByRole('link',{name:'Back to chats'}).click()
    await shortcut.waitFor()
    assert.ok(Math.abs((await shortcut.boundingBox()).x-after.x)<2,width + ': preserves position after returning')
    if (mobile) await shortcut.tap()
    else await shortcut.click()
    const dialog = page.getByRole('dialog')
    await dialog.waitFor()
    assert.equal(await dialog.count(),1)
    assert.equal(await shortcut.count(),0)
    const mic = dialog.getByRole('button',{name:'Bắt đầu phiên dịch'})
    const bounds = await mic.boundingBox()
    assert.ok(bounds && bounds.x>=0 && bounds.y>=0 && bounds.y+bounds.height<=height+1 && bounds.x+bounds.width<=width-1,width + ': microphone fits viewport')
    const controls = await dialog.getByTestId('interpretation-controls').boundingBox()
    assert.ok(bounds.x+bounds.width<=controls.x+controls.width+1,width + ': microphone fits controls horizontally')
    assert.ok(await dialog.evaluate(el => el.scrollWidth <= el.clientWidth + 1),width + ': no horizontal modal overflow')
    assert.ok(await mic.evaluate(el=>{const r=el.getBoundingClientRect();const hit=document.elementFromPoint(r.x+r.width/2,r.y+r.height/2);return hit===el||el.contains(hit)}),width + ': microphone not covered')
    assert.equal(await dialog.locator('.live-language-button .live-language-flag').count(),2)
    assert.ok(await dialog.getByTestId('live-language-source').innerText().then(text => text.includes('🇺🇸')))
    await dialog.getByTestId('live-language-source').click()
    const search = dialog.getByRole('textbox',{name:'Tìm kiếm'})
    await search.fill('Japanese')
    await dialog.getByRole('button',{name:/日本語/}).click()
    assert.ok((await dialog.getByTestId('live-language-source').innerText()).includes('🇯🇵'))
    assert.equal(await dialog.count(),1)
    assert.equal(await dialog.getByRole('button',{name:'Thủ công'}).count(),0)
    const box = await dialog.boundingBox()
    if (mobile) {
      assert.ok(Math.abs(box.x)<1 && Math.abs(box.y)<1 && Math.abs(box.width-width)<1 && Math.abs(box.height-height)<1,width + ': mobile modal fills viewport')
      assert.equal(await dialog.evaluate(el=>getComputedStyle(el).borderRadius),'0px')
    } else {
      assert.ok(box.x>=10 && box.y>=10 && box.x+box.width<=width-10 && box.y+box.height<=height-10,width + ': desktop modal stays inside viewport')
      assert.ok(Math.abs(box.width-720)<1 && Math.abs(box.height-720)<1,width + ': desktop modal retains compact size')
    }
    await dialog.getByRole('button',{name:'Đóng',exact:true}).click()
    await dialog.waitFor({state:'detached'})
    await shortcut.waitFor()
    console.log('PASS '+ (useWebKit?'WebKit':'Chromium') +' '+width+'x'+height+' drag, chat hide, modal geometry, close')
    if (width === 1280) {
      const peak = await page.evaluate(async () => {
        const audio = new OfflineAudioContext(1, 48000, 48000)
        await audio.audioWorklet.addModule('/ambient-interpretation-playback.js')
        const player = new AudioWorkletNode(audio, 'ambient-interpretation-playback', {numberOfInputs:0,numberOfOutputs:1,outputChannelCount:[1]})
        player.connect(audio.destination)
        const pcm = new Int16Array(12000)
        for(let i=0;i<pcm.length;i++) pcm[i]=Math.round(Math.sin(i*2*Math.PI*440/24000)*30000)
        player.port.postMessage({type:'audio',sequence:1,pcm:pcm.buffer},[pcm.buffer])
        const rendered = await audio.startRendering()
        return rendered.getChannelData(0).reduce((max,value)=>Math.max(max,Math.abs(value)),0)
      })
      assert.ok(peak>0.65 && peak<0.85,'real browser worklet produces bounded PCM audio')
      console.log('PASS real browser AudioWorklet output')
    }
    await page.close()
  }
} finally {
  await browser?.close()
  await server.close()
}