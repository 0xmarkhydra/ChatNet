// Run from frontend with Playwright installed. No account or live API is used.
import assert from 'node:assert/strict'
import { fileURLToPath } from 'node:url'
import { chromium } from 'playwright'
import { createServer } from 'vite'

const fixture = `
import React from 'react'
import { createRoot } from 'react-dom/client'
import JourneyPlaces from '/src/features/profile/components/JourneyPlaces'
import { UiLocaleContext } from '/src/shared/i18n/locale'
import '/src/styles/tailwind.css'
import '/src/styles/styles.css'
import '/src/styles/mobile.css'
import '/src/styles/soco-theme.css'
import '/src/styles/soco-screens.css'
const spot = {
  postId:71,label:'Cafe Mây',province:'01',country:'VN',createdAt:'2026-11-25T14:00:00Z',
  visits:2,media:[{kind:'image',url:location.origin + '/src/features/profile/components/travel-art-bay.webp'}],
}
const places = [
  spot,
  {...spot, postId:64, label:'Điểm ngắm hoàng hôn bên suối',province:'',country:'',visits:1,media:[]},
  {...spot, postId:12, label:'Tokyo',province:'',country:'JP',visits:1,media:[]},
]
const props = {
  passport:{data:{countries:[],provinces:[{code:'01',firstVisitedAt:spot.createdAt}]},catalog:{provinces:[{code:'01',name:'Hà Nội'}]}},
  privateData:{wishes:[],writable:false},search:'', onOpenId:id=>document.body.dataset.opened=id,
  request:async path => {
    if(!path.startsWith('/api/feed/travel/me/visited')) throw Error(path)
    return Response.json({items:path.endsWith('?at=71') ? [
      {...spot,content:'📍 Cafe Mây\\nCoffee and friends'},
      {...spot,postId:33,content:'📍 Cafe Mây\\nFirst visit',media:[{kind:'video',url:location.origin+'/fixture.mp4'}]},
    ] : places,nextCursor:null})
  }
}
createRoot(document.getElementById('root')).render(React.createElement(UiLocaleContext.Provider,{value:{locale:'en'}},React.createElement(JourneyPlaces,props)))
`
const server = await createServer({
  root:fileURLToPath(new URL('../',import.meta.url)),
  server:{host:'127.0.0.1',port:0,strictPort:false,open:false},
  plugins:[{name:'journey-fixture',transformIndexHtml:{order:'pre',handler:()=>
    '<!doctype html><meta name="viewport" content="width=device-width, initial-scale=1"><main id="root" class="@container min-w-0"></main><script type="module">'+fixture+'</script>'}}],
})
let browser
try {
  await server.listen()
  browser=await chromium.launch({headless:true})
  for(const width of [360,1280]){
    const page=await browser.newPage({viewport:{width,height:800}})
    const errors=[]
    page.on('pageerror',e=>errors.push(e.message))
    page.setDefaultTimeout(20000)
    await page.goto(server.resolvedUrls.local[0])
    await page.getByText('Cafe Mây',{exact:true}).first().waitFor()
    assert.deepEqual(errors,[])
    assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true)
    const search=page.getByRole('searchbox')
    await search.fill('ngam hoang')
    await page.getByText('Điểm ngắm hoàng hôn bên suối').waitFor()
    assert.equal(await page.getByText('Tokyo',{exact:true}).count(),0)
    await search.clear()
    await page.getByRole('button',{name:'Abroad',exact:true}).click()
    await page.getByText('Tokyo',{exact:true}).waitFor()
    assert.equal(await page.getByText('Cafe Mây',{exact:true}).count(),0)
    await page.getByRole('button',{name:'All',exact:true}).first().click()
    const card=page.getByRole('button',{name:/Cafe Mây/})
    await card.locator('img').evaluate(img=>img.decode())
    await card.click()
    const dialog=page.getByRole('dialog')
    await dialog.getByText('Coffee and friends').waitFor()
    assert.equal(await dialog.locator('video').count(),1)
    assert.equal(await dialog.evaluate(el=>el.scrollWidth<=el.clientWidth+1),true)
    await dialog.getByRole('button',{name:'Open post'}).last().click()
    await dialog.waitFor({state:'hidden'})
    assert.equal(await page.getAttribute('body','data-opened'),'33')
    assert.deepEqual(errors,[])
    console.log('PASS',width,'px — cards, region, search, cover, history, media and opening original post')
    await page.close()
  }
} finally {
  await browser?.close()
  await server.close()
}
