import type { Story } from "../types";

/** Both own-profile surfaces enter the same oldest-first Story sequence. */
export function createOpenOwnStory(stories: Story[], username: string, open: (id: number) => void) {
  if (!stories.some(story => story.author === username)) return undefined;
  return () => {
    const own = stories.filter(story => story.author === username).sort((a, b) => Date.parse(a.createdAt) - Date.parse(b.createdAt));
    if (own[0]) open(own[0].id);
  };
}
