import { describe, expect, it } from "vitest";
import { postDetailClosePlan, postDetailOpenContext } from "./postDetailNavigation";

describe("post detail route planning", () => {
  it("keeps unrelated feed query values and the exact return location", () => {
    expect(postDetailOpenContext({ pathname: "/feed", search: "?tab=feed&tag=a&tag=b&sort=latest", hash: "#from" })).toEqual({
      search: "?tag=a&tag=b&sort=latest",
      state: { threadReturnTo: "/feed?tab=feed&tag=a&tag=b&sort=latest#from", threadPushed: true },
    });
  });

  it("does not carry non-feed filters or give a legacy modal its own return entry", () => {
    expect(postDetailOpenContext({ pathname: "/users/alice", search: "?tab=posts&sort=latest", hash: "#from" })).toEqual({
      search: "",
      state: { threadReturnTo: "/users/alice?tab=posts&sort=latest#from", threadPushed: true },
    });
    expect(postDetailOpenContext({ pathname: "/", search: "?post=42&tab=feed&sort=latest", hash: "" })).toEqual({
      search: "?sort=latest",
      state: { threadReturnTo: undefined, threadPushed: false },
    });
  });

  it("goes back only for a pushed detail with a valid local return entry", () => {
    const address = { pathname: "/alice/post/42", search: "?ref=share", hash: "#post" };
    const returnTo = "/users/bob?tab=posts#saved";
    const pushed = { ...address, state: { threadReturnTo: returnTo, threadPushed: true } };
    expect(postDetailClosePlan(pushed, "back")).toEqual({ returnTo, goBack: true });
    expect(postDetailClosePlan(pushed, "replace")).toEqual({ returnTo, goBack: false });
    expect(postDetailClosePlan({ ...address, state: { threadReturnTo: returnTo, threadPushed: false } }, "back")).toEqual({
      returnTo, goBack: false,
    });
  });

  it("falls back locally, removes share only for a permalink and ignores an unrelated route", () => {
    expect(postDetailClosePlan({
      pathname: "/feed/posts/42",
      search: "?ref=share&sort=latest&tab=feed",
      hash: "#today",
      state: { threadReturnTo: "not-a-local-path", threadPushed: true },
    }, "back")).toEqual({ returnTo: "/?sort=latest#today", goBack: false });
    expect(postDetailClosePlan({ pathname: "/feed", search: "?post=42&ref=share", hash: "" }, "back")).toEqual({
      returnTo: "/?ref=share", goBack: false,
    });
    expect(postDetailClosePlan({ pathname: "/feed", search: "?sort=latest", hash: "" }, "back")).toBeUndefined();
  });
});
