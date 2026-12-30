import React from 'react'
import ReactDOM from 'react-dom/client'
import App from './app/App'
import AppRouter from './app/router/AppRouter'
import { PWAUpdate } from './features/pwa/components/PWAUpdate'
import DesktopBootstrap from './app/DesktopBootstrap'
import { isDesktopBuild } from './platform/desktop'
import { watchAppearance } from './shared/theme/appearance'
import { watchSky } from './shared/theme/sky'
import './styles/sovo-tokens.css'
import './styles/tailwind.css'
import './styles/styles.css'
import './styles/mobile.css'
import './styles/mobile-nav.css'
import './features/notifications/styles/notifications.css'
import './features/contacts/styles/friends.css'
import './styles/zalo-inspired.css'
import './features/discover/styles/nearby-explorer.css'
import './features/chat/styles/conversation-content.css'
import './features/chat/styles/chat-file-transfer.css'
import './features/chat/styles/message-clipboard.css'
import './styles/soco-theme.css'
import './styles/soco-screens.css'
import './styles/soco-layout-v2.css'
import './features/chat/styles/group-settings-sidebar.css'
import './features/chat/styles/group-room-header.css'
import './styles/motion.css'
import './platform/desktop.css'
import './styles/app-shell.css'
import './features/feed/styles/social-feed.css'
import './features/feed/styles/smart-composer.css'
import './features/contacts/styles/friends-design-v2.css'
import './features/chat/styles/social-chat.css'
import './features/chat/styles/chat-translation-settings.css'
import './styles/form-surfaces.css'
import './features/auth/styles/auth-screen.css'
import './styles/adaptive-pwa.css'
import './features/chat/styles/mobile-chat-control-consistency.css'
import './features/chat/styles/desktop-mutual-split.css'
import './features/chat/styles/split-motion-polish.css'
import './features/chat/styles/rail-header-compact-actions.css'
import './features/chat/styles/rail-names-stable.css'
import './features/chat/styles/conversation-rail-menu.css'
import './styles/bottom-nav-glass.css'
import './styles/sky-shell.css'
import './styles/view-transitions.css'

if (window.location.search.includes('pwa=')) {
  window.history.replaceState(window.history.state, '', `${window.location.pathname}${window.location.hash}`)
}

// Light, dark or following the device (Settings → Appearance).
watchAppearance()
// Dawn, day, dusk or night tint behind the desktop shell.
watchSky()

ReactDOM.createRoot(document.getElementById('root')!).render(
  <React.StrictMode>
    <AppRouter>
      {isDesktopBuild ? <DesktopBootstrap /> : <App />}
      {import.meta.env.PROD && !isDesktopBuild && <PWAUpdate />}
    </AppRouter>
  </React.StrictMode>,
)