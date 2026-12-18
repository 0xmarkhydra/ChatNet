import { describe, expect, it } from "vitest";
import { profilePath, profileSubpathFromPath, profileUsernameFromPath, visitorUsernameForSession } from "./profilePath";

describe("canonical profile paths", () => {
  it("uses a single normalized segment for valid usernames", () => {
    expect(profilePath("Alice.123")).toBe("/alice.123");
    expect(profileUsernameFromPath("/ALICE%2E123/")).toBe("alice.123");
    expect(visitorUsernameForSession("/ALICE%2E123", "alice.123")).toBeNull();
    expect(visitorUsernameForSession("/alice.123", "bob")).toBe("alice.123");
  });
  it("keeps application paths reserved and preserves existing reserved usernames", () => {
    for (const username of ["chat", "settings", "stories", "users", "admin", "api", "assets", "feed", "profile", "constructor", "push", "icon.svg", "login-hero.png", "index.html", "offline.html", "sw.js"]) {
      expect(profilePath(username)).toBe("/users/" + username);
      expect(profileUsernameFromPath("/" + username)).toBeNull();
      expect(profileUsernameFromPath("/" + username.toUpperCase())).toBeNull();
      expect(profileUsernameFromPath("/users/" + username)).toBe(username);
      expect(visitorUsernameForSession("/users/" + username, username)).toBeNull();
    }
  });
  it("rejects invalid root segments and retains safe legacy names", () => {
    for (const path of ["/a", "/alice/extra", "/alice%2Fbob", "/%5C", "/%00", "/%2e%2e", "/%E0%A4%A", "/alice%20smith", "/" + "a".repeat(65)]) {
      expect(profileUsernameFromPath(path)).toBeNull();
    }
    expect(profilePath("alice smith")).toBe("/users/alice%20smith");
    expect(profileUsernameFromPath("/users/alice%20smith")).toBe("alice smith");
  });
});
describe("profile sub-pages", () => {
  it("builds and parses Facebook-style sub-paths", () => {
    expect(profilePath("Alice", "about")).toBe("/alice/about");
    expect(profilePath("ab", "photos")).toBe("/users/ab/photos");
    expect(profileUsernameFromPath("/alice/settings/privacy")).toBe("alice");
    expect(profileSubpathFromPath("/alice/settings/privacy")).toBe("settings/privacy");
    expect(profileSubpathFromPath("/users/ab/friends")).toBe("friends");
    expect(profileSubpathFromPath("/alice")).toBeNull();
    expect(profileSubpathFromPath("/alice/posts")).toBe("posts");
  });

  it("rejects unknown sub-paths and reserved roots", () => {
    expect(profileUsernameFromPath("/alice/unknown")).toBeNull();
    expect(profileUsernameFromPath("/alice/settings/other")).toBeNull();
    expect(profileUsernameFromPath("/settings/privacy")).toBeNull();
    expect(profileUsernameFromPath("/chat/about")).toBeNull();
  });
});
