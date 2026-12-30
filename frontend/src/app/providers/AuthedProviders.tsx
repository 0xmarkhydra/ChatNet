import { useEffect, useState, type ReactNode, type RefObject } from 'react'
import { EntityStore } from '../../shared/api/entityStore'
import { EntityStoreContext } from '../../shared/context/EntityStoreContext'
import { useApiRequest } from '../hooks/useApiRequest'
import { ApiContext } from '../../shared/context/ApiContext'
import { NoticeProvider } from '../../shared/context/NoticeContext'
import { SessionContext } from '../../shared/context/SessionContext'
import type { createSessionClient } from '../../features/auth/lib/session'
import type { SessionResponseCache } from '../../shared/lib/sessionCache'
import type { Session } from '../../shared/types/session'

type AuthedProvidersProps = {
  session: Session
  sessionRef: RefObject<Session | null>
  sessionClient: ReturnType<typeof createSessionClient>
  responseCache: RefObject<SessionResponseCache>
  children: ReactNode
}

/** Cross-cutting services for the signed-in app: session, API client, entity store and toasts. */
export default function AuthedProviders({
  session,
  sessionRef,
  sessionClient,
  responseCache,
  children,
}: AuthedProvidersProps) {
  const api = useApiRequest({ session, sessionRef, sessionClient, responseCache })
  // App.tsx keys this tree by user and session, so logout or an account switch unmounts it and drops every cached entity.
  const [entityStore, setEntityStore] = useState(() => new EntityStore())
  // StrictMode replays effect cleanup, which closes the store; replace it instead of serving a closed one.
  if (entityStore.isClosed) setEntityStore(new EntityStore())
  useEffect(() => () => entityStore.dispose(), [entityStore])
  return (
    <SessionContext.Provider value={{ session, sessionRef }}>
      <ApiContext.Provider value={api}>
        <EntityStoreContext.Provider value={entityStore}>
          <NoticeProvider>{children}</NoticeProvider>
        </EntityStoreContext.Provider>
      </ApiContext.Provider>
    </SessionContext.Provider>
  )
}
