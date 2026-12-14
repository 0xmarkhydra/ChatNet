import React, {useState} from 'react'
import { createRoot } from 'react-dom/client'
import { Compass, Map, Route, Images, NotebookPen } from 'lucide-react'
import AppSidebar from '../../src/app/navigation/AppSidebar'
import ExpandableSidebar from '../../src/shared/ui/ExpandableSidebar'
import '../../src/styles/tailwind.css'
import '../../src/styles/styles.css'
import '../../src/styles/mobile.css'
import '../../src/styles/mobile-nav.css'
import '../../src/features/notifications/styles/notifications.css'
import '../../src/features/contacts/styles/friends.css'
import '../../src/styles/zalo-inspired.css'
import '../../src/features/discover/styles/nearby-explorer.css'
import '../../src/features/chat/styles/conversation-content.css'
import '../../src/features/chat/styles/chat-file-transfer.css'
import '../../src/features/chat/styles/message-clipboard.css'
import '../../src/styles/soco-theme.css'
import '../../src/styles/soco-screens.css'
import '../../src/styles/soco-layout-v2.css'
import '../../src/features/chat/styles/group-settings-sidebar.css'
import '../../src/features/chat/styles/group-room-header.css'
import '../../src/styles/motion.css'
import '../../src/features/profile/styles/personal-timeline.css'
import '../../src/platform/desktop.css'
import '../../src/styles/app-shell.css'
import '../../src/features/profile/styles/profile-page.css'
import '../../src/features/profile/styles/profile-editor.css'
import '../../src/features/feed/styles/social-feed.css'
import '../../src/features/feed/styles/smart-composer.css'
import '../../src/features/contacts/styles/friends-design-v2.css'
import '../../src/features/chat/styles/social-chat.css'
import '../../src/features/chat/styles/chat-translation-settings.css'
import '../../src/styles/form-surfaces.css'
import '../../src/features/settings/styles/settings-workspace.css'
import '../../src/features/auth/styles/auth-screen.css'
import '../../src/styles/adaptive-pwa.css'
import '../../src/features/chat/styles/mobile-chat-control-consistency.css'
import '../../src/features/chat/styles/desktop-mutual-split.css'
import '../../src/features/chat/styles/split-motion-polish.css'
import '../../src/features/chat/styles/rail-header-compact-actions.css'
import '../../src/features/chat/styles/rail-names-stable.css'
import '../../src/features/chat/styles/conversation-rail-menu.css'
import '../../src/styles/bottom-nav-glass.css'
const tabs = [{key:'overview',label:'Tổng quan',Icon:Compass},{key:'places',label:'Địa điểm',Icon:Map},{key:'trips',label:'Chuyến đi',Icon:Route},{key:'memories',label:'Kỷ niệm',Icon:Images},{key:'timeline',label:'Nhật ký',Icon:NotebookPen}]
function Fixture(){
 const [active,setActive]=useState('overview')
 const [settings,setSettings]=useState(false)
 return <main className="modern-shell app-layout">
 <AppSidebar tab="travel" section={null} username="sidebar-qa" displayName="Sidebar QA" unreadTotal={3} notificationCount={4} feedSaved={false} settingsActive={settings} onNavigate={()=>setSettings(false)} onSaved={()=>{}} onSettings={()=>setSettings(true)} />
 <section className={settings?'settings-workspace-open':''} style={{margin:'16px',width:'250px'}}>
 <ExpandableSidebar label="Hành trình" navLabel="Travel QA" collapsible={false} className="relative! inset-auto! z-20! before:rounded-ui-lg before:border before:border-border-subtle" items={tabs.map(t=>({...t,active:t.key===active,action:()=>setActive(t.key)}))}/>
 </section>
 </main>
}
createRoot(document.getElementById('root')!).render(<Fixture/>)