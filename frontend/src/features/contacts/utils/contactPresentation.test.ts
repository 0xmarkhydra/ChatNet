import { expect, it } from "vitest";
import { createContactPresentation } from "./contactPresentation";
import type { FriendConnection } from "../types";

it("prefers the current local friend over stale results, keeping relationship and search consistent", () => {
  const friend: FriendConnection = { id: 1, username: "peer", displayName: "Peer", online: true, status: "accepted", updatedAt: "" };
  const request: FriendConnection = { ...friend, id: 2, username: "pending", status: "pending", direction: "incoming" };
  const result = createContactPresentation({ friends: [friend], friendRequests: [request] }, { friendQuery: "@peer", friendResults: [{ ...friend, displayName: "Stale" }] });
  expect(result.contactSearchResults).toEqual([friend, request]);
  expect(result.friendRelationship(1)).toBe("accepted");
  expect(result.friendRelationship(2)).toBe("incoming");
  expect(result.friendRelationship(3)).toBe("none");
});
