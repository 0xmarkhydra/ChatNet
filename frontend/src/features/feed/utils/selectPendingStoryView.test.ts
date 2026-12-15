import { expect, it } from "vitest";
import { selectPendingStoryView } from "./selectPendingStoryView";

it("caps upload progress before server confirmation and preserves pending status", () => {
  const pending = { draft: { kind: "text" }, input: { text: "Travel", background: "teal" }, status: "posting" } as const;
  expect(selectPendingStoryView(null, "story", null)).toBeNull();
  expect(selectPendingStoryView(pending, "story", { loaded: 100, total: 100 })).toEqual({ status: "posting", percent: 99, kind: "Chữ" });
  expect(selectPendingStoryView({ ...pending, status: "unconfirmed" }, "feed", { loaded: 1, total: 2 })).toEqual({ status: "unconfirmed", percent: null, kind: "Chữ" });
});
