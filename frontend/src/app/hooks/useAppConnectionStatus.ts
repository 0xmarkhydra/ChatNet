import { useState } from "react";

/** Session connection status shared by data loaders and realtime lifecycle.
 * The shell currently consumes only its setter; preserve the existing state updates.
 */
export function useAppConnectionStatus() {
  const [status, setStatus] = useState("Đang kết nối...");
  return { status, setStatus };
}
