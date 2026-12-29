/** Time-of-day sky behind the app shell (styles/sky-shell.css reads html[data-sky]). */
export type SkyPhase = "dawn" | "day" | "dusk" | "night";

export function skyPhase(date: Date = new Date()): SkyPhase {
  const hour = date.getHours() + date.getMinutes() / 60;
  if (hour >= 5 && hour < 7.5) return "dawn";
  if (hour >= 7.5 && hour < 17) return "day";
  if (hour >= 17 && hour < 19.5) return "dusk";
  return "night";
}

/** Keeps html[data-sky] in step with the clock; returns a cleanup function. */
export function watchSky(root: HTMLElement = document.documentElement, now: () => Date = () => new Date()): () => void {
  const apply = () => {
    const phase = skyPhase(now());
    if (root.dataset.sky !== phase) root.dataset.sky = phase;
  };
  apply();
  const timer = window.setInterval(apply, 5 * 60_000);
  const onVisible = () => { if (document.visibilityState === "visible") apply(); };
  document.addEventListener("visibilitychange", onVisible);
  return () => {
    window.clearInterval(timer);
    document.removeEventListener("visibilitychange", onVisible);
  };
}
