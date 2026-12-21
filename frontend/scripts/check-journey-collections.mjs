// Run from frontend with Playwright installed. No account or live API is used.
import assert from 'node:assert/strict'
import { fileURLToPath } from 'node:url'
import { chromium } from 'playwright'
import { createServer } from 'vite'

const fixture = `
import React from 'react'
import { createRoot } from 'react-dom/client'
import { MemoryRouter } from 'react-router-dom'
import TravelCollections from '/src/features/profile/components/TravelCollections'
import { UiLocaleContext, createUiTranslator } from '/src/shared/i18n/locale'
import '/src/styles/tailwind.css'
import '/src/styles/styles.css'
import '/src/styles/mobile.css'
import '/src/styles/soco-theme.css'
import '/src/styles/soco-screens.css'
const locale = new URLSearchParams(location.search).get('lang') || 'vi'
window.translate = createUiTranslator(locale)
const boards = new Map()
const items = new Map()
const place = {id:'hoan-kiem',name:'Hồ Hoàn Kiếm',province:'Hà Nội',kind:'poi',latitude:21,longitude:105,saved:false}
const post = {id:34,content:'Kyoto 旅の記録',author:'minh'}
async function request(path,init) {
  const {pathname,searchParams} = new URL(path,location.origin)
  if (pathname === '/api/feed/places') return Response.json(searchParams.has('saved') ? [] : [place])
  if (pathname === '/api/posts') {
    if (searchParams.get('scope') !== 'saved') throw Error(path)
    return Response.json(searchParams.get('q') === 'Kyoto' ? [post] : [])
  }
  if (pathname === '/api/posts/34') return Response.json(post)
  if (init?.method === 'PUT' || init?.method === 'DELETE') {
    const target = pathname.includes('/items/') ? items : boards
    const id = pathname.split('/').pop()
    if (init.method === 'DELETE') target.delete(id)
    else target.set(id,JSON.parse(init.body))
    return new Response(null,{status:204})
  }
  if (pathname.endsWith('/collections')) return Response.json({collections:[...boards.values()],nextCursor:null})
  if (pathname.endsWith('/items')) return Response.json({items:[...items.values()].map(i=>i.placeId?{...i,placeName:place.name}:i),nextCursor:null})
  throw Error(path)
}
const app = React.createElement(TravelCollections,{request,username:'tester'})
createRoot(document.getElementById('root')).render(React.createElement(MemoryRouter,null,
  React.createElement(UiLocaleContext.Provider,{value:{locale}},app)))
`
const server = await createServer({
  root:fileURLToPath(new URL('../',import.meta.url)),
  server:{host:'127.0.0.1',port:0,strictPort:false,open:false},
  plugins:[{name:'journey-collections',transformIndexHtml:{order:'pre',handler:()=>
    '<!doctype html><meta name="viewport" content="width=device-width, initial-scale=1"><main id="root" class="@container min-w-0"></main><script type="module">'+fixture+'</script>'}}],
})
let browser
try {
  await server.listen()
  browser=await chromium.launch({headless:true})
  for (const [width,locale] of [[360,'vi'],[390,'en'],[768,'ja'],[1024,'ko'],[1440,'zh']]) {
    const page = await browser.newPage({ viewport:{width,height:800} })
    const errors = []
    page.on('pageerror', e => { console.error(e.message); errors.push(e.message) })
    page.setDefaultTimeout(20000)
    await page.goto(server.resolvedUrls.local[0] + '?lang=' + locale, { waitUntil:'domcontentloaded', timeout:60000 })
    await page.waitForFunction(() => !!window.translate)
    const t = key => page.evaluate(key => window.translate(key),key)
    const dialog = page.getByRole('dialog')
    const action = async (scope,key) => {
      try {
        await scope.getByRole('button',{name:await t(key),exact:true}).first().click()
      } catch (error) {
        console.error(key,errors,await page.locator('body').ariaSnapshot())
        throw error
      }
    }
    const fits = async () => {
      assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),true,'page overflow ' + width)
      if (await dialog.count()) assert.equal(await dialog.evaluate(el=>el.scrollWidth<=el.clientWidth+1),true,'dialog overflow ' + width)
    }
    await action(page,'profile.travelCreateCollection')
    const title = 'Hành trình mùa thu ' + '旅'.repeat(60)
    await dialog.getByRole('textbox').fill(title)
    await dialog.getByRole('radio').last().check()
    await fits()
    const submit = dialog.locator('button[type="submit"]')
    assert.ok(await submit.isVisible(), 'create button must be visible at ' + width)
    await submit.click()
    await dialog.getByText('Hồ Hoàn Kiếm',{exact:true}).click()
    await action(dialog,'profile.travelSavedPosts')
    await dialog.getByText(await t('profile.travelNoSavedPosts'),{exact:false}).first().waitFor()
    await dialog.getByRole('searchbox').fill('Kyoto')
    await dialog.getByText('Kyoto 旅の記録').click()
    await fits()
    await dialog.locator('[data-slot="dialog-footer"] button').last().click()
    await page.locator('a[href*="/posts/34"]').waitFor()
    await page.locator('a[href*="place=hoan-kiem"]').waitFor()
    await fits()
    await action(page,'common.edit')
    await dialog.getByRole('textbox').fill('Đà Lạt')
    await dialog.getByRole('radio').first().check()
    await action(dialog,'common.save')
    await page.getByRole('heading',{name:'Đà Lạt'}).waitFor()
    await page.locator('article').filter({hasText:'Kyoto'}).getByRole('button').click()
    await action(dialog,'common.confirm')
    await page.locator('a[href*="/posts/34"]').waitFor({state:'hidden'})
    await action(page,'profile.boardBack')
    await page.getByText('Đà Lạt',{exact:true}).waitFor()
    await page.locator('article').getByRole('button',{name:await t('common.edit') + ' Đà Lạt'}).click()
    await action(dialog,'profile.boardDelete')
    await action(dialog,'common.confirm')
    await page.getByText(await t('profile.boardNoBoards'),{exact:true}).waitFor()
    assert.deepEqual(errors,[])
    console.log('PASS',width,locale,'create, search, add, edit visibility, remove item, delete and viewport fit')
    await page.close()
  }
} finally {
  await browser?.close()
  await server.close()
}
