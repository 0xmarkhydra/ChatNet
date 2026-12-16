import assert from 'node:assert/strict'

// Called by check-social-ui.mjs --community-only. All API responses stay in the browser fixture.
export async function checkCommunity({ page, origin, fixturePost, errors }) {
  const board = {
    id: 3, name: 'Đà Lạt cuối tuần', visibility: 'public', topic: '#langbiang #dalat #travel',
    memberCount: 5, role: 'owner', canEdit: true, description: 'Chia sẻ cung đường quanh hồ.',
    rules: 'Tôn trọng các thành viên.',
  }
  const posts = [{ ...fixturePost, attachments: [], content: 'Community fixture', communityName: board.name, communityId: 3, visibility: 'private' }]
  let writes = 0, reads = 0, oldest = false, published
  const headers = { 'access-control-allow-origin': '*', 'access-control-allow-methods': 'GET, POST, PATCH, DELETE, OPTIONS', 'access-control-allow-headers': '*' }
  await page.route(url => url.pathname.startsWith('/api/'), route => {
    const req = route.request()
    const url = new URL(req.url())
    const path = url.pathname
    const json = value => route.fulfill({ json: value, headers })
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers })
    if (path === '/api/feed/reports') {
      assert.deepEqual(req.postDataJSON(), { targetType: 'community', targetId: 3, reason: 'Report testing' })
      return json({status:'received'})
    }
    if (path === '/api/groups/public' || path === '/api/groups/joined') return json([board])
    if (path === '/api/conversations/3/community') {
      if (req.method() === 'PATCH') Object.assign(board, req.postDataJSON())
      return json(board)
    }
    if (path === '/api/posts' && req.method() === 'POST') {
      writes++
      published = req.postDataJSON()
      posts.unshift({ ...posts[0], ...published, id: 90 })
      return json(posts[0])
    }
    if (path === '/api/posts' && url.searchParams.get('communityId') === '3') {
      reads++
      oldest = url.searchParams.get('order') === 'oldest'
      return json(oldest ? posts.slice().reverse() : posts)
    }
    if (path === '/api/groups/3/join') {
      board.pending = true
      return json({ status: 'pending' })
    }
    return route.fallback()
  })
  page.setDefaultTimeout(15000)
  try {
    await page.goto(origin + '/discover', { waitUntil: 'domcontentloaded', timeout: 90000 })
    const tab = page.locator('.explore-tabs').getByRole('button', { name: 'Cộng đồng', exact: true })
    await tab.click({ timeout: 45000 })
    assert.equal(new URL(page.url()).search, '?tab=communities')
    await page.locator('.explore-community-copy h3 a').first().click()
    await page.getByText('Community fixture', { exact: true }).first().waitFor()
    assert.equal(new URL(page.url()).pathname, '/discover')
    assert.equal(new URL(page.url()).search, '?tab=communities&community=3')
    await tab.click()
    await page.locator('.explore-page button:has(svg.lucide-plus)').first().click()
    await page.locator('input[name=name]').waitFor()
    await page.locator('form:has(input[name=name]) button[type=button]').click()
    await page.locator('.explore-page button[aria-pressed]').filter({hasText: 'của bạn'}).first().click()
    await page.locator('article a[href="/discover?tab=communities&scope=joined&community=3"]').first().click()
    await page.getByText('Community fixture', { exact: true }).first().waitFor()
    await page.locator('details summary').first().click()
    await page.getByText(board.rules, { exact: true }).waitFor()
    const composer = page.locator('form').filter({ has: page.locator('textarea[placeholder*="Đà Lạt"]') })
    for (const width of [1440, 390, 320]) {
      await page.setViewportSize({ width, height: 844 })
      await composer.locator('textarea').waitFor()
      assert.equal(await tab.getAttribute('aria-current'), 'page')
      assert(await tab.isVisible(), 'missing Discover tabs at ' + width)
      const bounds = await composer.evaluate(form => {
        const section = form.closest('section')
        return { width: section.clientWidth, content: section.scrollWidth, right: section.getBoundingClientRect().right }
      })
      assert(bounds.width > 0 && bounds.content <= bounds.width + 1 && bounds.right <= width + 1, JSON.stringify(bounds))
    }
    await composer.locator('textarea').evaluate(field => {
      const clipboardData = new DataTransfer()
      clipboardData.items.add(new File(['fixture-image'], 'board.png', { type: 'image/png' }))
      field.dispatchEvent(new ClipboardEvent('paste', { clipboardData, bubbles: true, cancelable: true }))
    })
    await composer.locator('img[alt="board.png"]').waitFor()
    await composer.locator('input[type=file]').setInputFiles({
      name: 'sample.mp4', mimeType: 'video/mp4', buffer: Buffer.from('fixture-video'),
    })
    await composer.locator('video').waitFor()
    await composer.locator('textarea').fill('A new group post')
    await composer.locator('button:not([type])').click()
    await page.getByText('A new group post', { exact: true }).first().waitFor()
    assert.equal(writes, 1)
    assert.equal(published.communityId, 3)
    assert.equal(published.visibility, 'private')
    assert.deepEqual(published.attachments.map(item => item.kind), ['image', 'video'])
    assert(published.attachments.every(item => item.storageRef.startsWith('feed/') && !item.url))
    assert(!published.topics && !published.publishLocation)
    await page.locator('select:has(option[value=oldest])').selectOption('oldest')
    await page.getByText('Community fixture', { exact: true }).first().waitFor()
    assert(oldest)
    await page.locator('button:has(svg.lucide-settings)').filter({visible:true}).last().click()
    await page.locator('textarea[name=rules]').fill('New community rules')
    await page.locator('form:has(textarea[name=rules]) button:not([type])').click()
    await page.locator('details:has-text("New community rules") summary').first().click()
    await page.getByText('New community rules', {exact:true}).first().waitFor()
    await page.getByText('Community fixture', {exact:true}).first().waitFor()
    await page.locator('section:has(details) button:has(svg.lucide-flag)').first().click()
    await page.locator('textarea[name=reason]').fill('Report testing')
    await page.locator('form:has(textarea[name=reason]) button:not([type])').click()
    await page.locator('textarea[name=reason]').waitFor({state:'detached'})
    const before = reads
    delete board.role
    board.canEdit = false
    await page.reload({waitUntil:'domcontentloaded'})
    await page.getByText('Tham gia nhóm để xem và đăng bài.').waitFor()
    assert.equal(await composer.count(), 0)
    await page.getByRole('button', {name: 'Tham gia', exact: true}).first().click()
    await page.getByRole('button', {name: 'Đã gửi yêu cầu'}).first().waitFor()
    assert.equal(reads, before)
    await page.locator('a[href="/discover?tab=communities&scope=joined"]').first().click()
    await page.locator('.explore-tabs button').first().click()
    assert.equal(new URL(page.url()).search, '')
    await page.goto(origin + '/?community=3', {waitUntil:'domcontentloaded'})
    await page.waitForURL('**/discover?tab=communities&scope=joined&community=3')
    assert.deepEqual(errors, [])
    console.log('PASS community list, detail, rules, responsive widths, paste, video, post, sort, settings, report, guest and approval')
  } catch (error) {
    console.error(errors, page.url(), (await page.locator('body').innerText()).slice(0, 800))
    throw error
  }
}