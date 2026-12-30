import { createContext, useContext } from 'react'
import type { EntityStore } from '../api/entityStore'

/** Session-scoped entity store. Null outside the signed-in tree. */
export const EntityStoreContext = createContext<EntityStore | null>(null)

export function useEntityStore(): EntityStore | null {
  return useContext(EntityStoreContext)
}
