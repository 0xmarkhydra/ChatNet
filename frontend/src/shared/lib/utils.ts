import { clsx, type ClassValue } from "clsx";
import { extendTailwindMerge } from "tailwind-merge";

// Font-size tokens from tailwind.css (`--text-*`). Without them tailwind-merge
// reads `text-ui-body` as a colour and drops it next to `text-muted-foreground`.
export const fontSizeTokens = [
  "chat-badge", "interpretation-action", "map-marker", "preview-title",
  "profile-control", "profile-detail", "profile-mobile-name", "reaction-glyph",
  "reaction-glyph-desktop", "ui-body", "ui-caption", "ui-display", "ui-fine",
  "ui-label", "ui-micro", "ui-page", "ui-section", "ui-subtitle",
];

const twMerge = extendTailwindMerge({ extend: { theme: { text: fontSizeTokens } } });

/** Merge Tailwind utilities while retaining caller-provided classes. */
export function cn(...inputs: ClassValue[]) {
  return twMerge(clsx(inputs));
}
