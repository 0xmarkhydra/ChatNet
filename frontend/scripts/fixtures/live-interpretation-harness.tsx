import React from 'react'
import { createRoot } from 'react-dom/client'
import { MemoryRouter, Routes, Route, Link } from 'react-router-dom'
import { UiLocaleContext } from '../../src/shared/i18n/locale'
import AppLayout from '../../src/app/layouts/AppLayout'
import '../../src/styles/tailwind.css'
import '../../src/styles/styles.css'
import '../../src/styles/mobile.css'
import '../../src/styles/soco-theme.css'
import '../../src/styles/app-shell.css'
import '../../src/styles/adaptive-pwa.css'
import '../../src/styles/bottom-nav-glass.css'

function Shell() {
  return <AppLayout className="app-shell modern-shell app-layout" interpretation={{accountId:1,request:async () => { throw new Error('No backend calls allowed in layout test') }}} sidebar={null} header={<header className="chatnet-appbar">ChatNet</header>} outletContext={{frameClassName:'',beforeFeed:null,afterFeed:null,chat:null,feed:null,contacts:null,discover:null,market:null,profile:null,notifications:null,search:null}}><nav className="bottom-navigation">Navigation</nav></AppLayout>
}
createRoot(document.getElementById('root')!).render(
  <UiLocaleContext.Provider value={{locale:'vi'}}>
    <MemoryRouter initialEntries={['/chat']}>
      <Routes><Route element={<Shell/>}><Route path="/chat" element={<section className="modern-frame"><Link to="/chat/123">Open thread</Link></section>}/><Route path="/chat/123" element={<section className="modern-frame"><Link to="/chat">Back to chats</Link></section>}/></Route></Routes>
    </MemoryRouter>
  </UiLocaleContext.Provider>
)
