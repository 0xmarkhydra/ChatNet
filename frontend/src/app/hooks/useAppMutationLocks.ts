import { useRef } from "react";

/** One registry for the authenticated app mount, shared by Chat, Feed and logout.
 * Logout replaces the set in this stable ref to preserve the existing teardown contract.
 * Do not instantiate a separate registry in each feature.
 */
export function useAppMutationLocks() {
  return useRef(new Set<string>());
}
