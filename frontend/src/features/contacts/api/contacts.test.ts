import { expect, it, vi } from "vitest";
import { listContactMetadata, listFriendRequests, listFriends, listFriendSuggestions, searchFriendUsers, listBlockedUsers } from "./contacts";

it("forwards cancellation signals to all independent contacts GET endpoints", async () => {
  const controller = new AbortController();
  const request = vi.fn(async (_path: string, _init?: RequestInit) => Response.json([]));
  await Promise.all([
    listFriends(request, controller.signal),
    listFriendRequests(request, controller.signal),
    listContactMetadata(request, controller.signal),
  ]);
  expect(request.mock.calls.map(([path, init]) => [path, init?.cache, init?.signal])).toEqual([
    ["/api/v1/entities/friends", "no-store", controller.signal],
    ["/api/v1/entities/friends/requests", "no-store", controller.signal],
    ["/api/contacts", "no-store", controller.signal],
  ]);
  controller.abort();
  expect(request.mock.calls.every(([, init]) => init?.signal?.aborted)).toBe(true);
});

it("keeps the versioned endpoint and cache behavior when a signal is not supplied", async () => {
  const request = vi.fn(async (_path: string, _init?: RequestInit) => Response.json([]));
  await listFriends(request);
  await listFriendRequests(request);
  await listContactMetadata(request);
  expect(request.mock.calls.map(([path, init]) => [path, init?.cache])).toEqual([
    ["/api/v1/entities/friends", "no-store"],
    ["/api/v1/entities/friends/requests", "no-store"],
    ["/api/contacts", "no-store"],
  ]);
});
it("centralizes friend search URLs, encoding and cancellation in Contacts API", async () => {
  const controller = new AbortController();
  const request = vi.fn(async (_path: string, _init?: RequestInit) => Response.json([]));
  await listFriendSuggestions(request, controller.signal);
  await searchFriendUsers(request, "a b&c", controller.signal);
  expect(request.mock.calls.map(([path, init]) => [path, init?.signal])).toEqual([
    ["/api/users/suggestions", controller.signal],
    ["/api/users/search?q=a%20b%26c", controller.signal],
  ]);
});
it("forwards blocked-list cancellation without changing the URL", async () => {
  const controller = new AbortController();
  const request = vi.fn(async (_path: string, _init?: RequestInit) => Response.json([]));
  await listBlockedUsers(request, controller.signal);
  expect(request).toHaveBeenCalledWith("/api/users/blocked", { signal: controller.signal });
});

it("falls back only for an absent collection endpoint", async () => {
  const request = vi.fn().mockResolvedValueOnce(new Response(null, { status: 404 }))
    .mockResolvedValueOnce(Response.json([{ id: 1 }]))
    .mockResolvedValueOnce(new Response(null, { status: 403 }))
  expect(await (await listFriends(request)).json()).toEqual([{ id: 1 }])
  expect((await listFriendRequests(request)).status).toBe(403)
  expect(request.mock.calls.map(([path]) => path)).toEqual([
    "/api/v1/entities/friends", "/api/friends", "/api/v1/entities/friends/requests",
  ])
})
