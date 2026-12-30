import { expect, it } from "vitest";
import { createContactPresentation, mergeContactSearchResults } from "./contactPresentation";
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

it("preserves local order, duplicates, query semantics and unmatched server results", () => {
  const friend: FriendConnection = { id: 1, username: "peer", displayName: "Đà Nẵng", online: true, status: "accepted", updatedAt: "" };
  const duplicate: FriendConnection = { ...friend, status: "pending", direction: "incoming" };
  const another: FriendConnection = { ...friend, id: 2, username: "tokyo", displayName: "東京" };
  const stale = { ...friend, displayName: "Stale" };
  const remote = { ...friend, id: 3, username: "remote", displayName: "Remote" };
  const remoteDuplicate = { ...remote, displayName: "Remote 2" };
  const locals = [friend, another], requests = [duplicate], results = [stale, remote, remoteDuplicate];
  const cases = [
    { query: "", expected: [friend, another, duplicate, remote, remoteDuplicate] },
    { query: "  @  ", expected: [friend, another, duplicate, remote, remoteDuplicate] },
    { query: " @PEER ", expected: [friend, duplicate, remote, remoteDuplicate] },
    { query: "ĐÀ NẴNG", expected: [friend, duplicate, remote, remoteDuplicate] },
    { query: "東京", expected: [another, stale, remote, remoteDuplicate] },
    { query: "not-present", expected: [stale, remote, remoteDuplicate] },
  ];
  for (const { query, expected } of cases) {
    const actual = mergeContactSearchResults(query, locals, requests, results);
    expect(actual).toHaveLength(expected.length);
    actual.forEach((entry, index) => expect(entry).toBe(expected[index]));
  }
  expect(locals).toEqual([friend, another]);
  expect(requests).toEqual([duplicate]);
  expect(results).toEqual([stale, remote, remoteDuplicate]);
  expect(mergeContactSearchResults("", [], [], [])).toEqual([]);
});
