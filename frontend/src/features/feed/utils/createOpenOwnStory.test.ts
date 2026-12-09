import { expect, it, vi } from "vitest";
import { createOpenOwnStory } from "./createOpenOwnStory";
import type { Story } from "../types";

it("opens the oldest own story without modifying the original order", () => {
  const create = (id: number, author: string, createdAt: string): Story => ({
    id, author, createdAt, expiresAt: "2026-12-10", text: "Story", background: "teal",
  });
  const stories = [create(3, "me", "2026-12-09T11:00:00Z"), create(1, "peer", "2026-12-09T08:00:00Z"), create(2, "me", "2026-12-09T09:00:00Z")];
  const open = vi.fn();
  expect(createOpenOwnStory(stories, "missing", open)).toBeUndefined();
  createOpenOwnStory(stories, "me", open)?.();
  expect(open).toHaveBeenCalledWith(2);
  expect(stories.map(story => story.id)).toEqual([3, 1, 2]);
});
