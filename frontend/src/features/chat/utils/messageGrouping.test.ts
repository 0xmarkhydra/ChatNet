import { describe, expect, it } from "vitest";
import { areMessagesInSameBurst, getMessageGroupPosition, getMessageGroupPositions } from "./messageGrouping";
import type { Message } from "../types";

const message = (id: number, senderId: number, createdAt: string) =>
  ({ id, senderId, createdAt }) as Message;

describe("message burst grouping", () => {
  it("groups only consecutive messages from the same sender within five minutes", () => {
    const messages = [
      message(1, 10, "2026-11-13T10:00:00Z"),
      message(2, 10, "2026-11-13T10:01:00Z"),
      message(3, 10, "2026-11-13T10:02:00Z"),
      message(4, 20, "2026-11-13T10:02:01Z"),
      message(5, 10, "2026-11-13T10:03:00Z"),
      message(6, 10, "2026-11-13T10:09:00Z"),
    ];
    expect(messages.map((_, index) => getMessageGroupPosition(messages, index))).toEqual([
      "start", "middle", "end", "single", "single", "single",
    ]);
    expect(areMessagesInSameBurst(messages[0], message(8, 10, "2026-11-13T10:05:00Z"))).toBe(true);
    expect(areMessagesInSameBurst(messages[0], message(8, 10, "2026-11-13T10:05:01Z"))).toBe(false);
  });

  it("breaks groups at day boundaries, invalid or out-of-order timestamps", () => {
    expect(areMessagesInSameBurst(
      message(1, 10, "2026-11-13T23:59:00"),
      message(2, 10, "2026-11-14T00:01:00"),
    )).toBe(false);
    expect(areMessagesInSameBurst(
      message(1, 10, "2026-11-13T10:05:00Z"),
      message(2, 10, "2026-11-13T10:04:00Z"),
    )).toBe(false);
    expect(areMessagesInSameBurst(
      message(1, 10, "invalid"),
      message(2, 10, "2026-11-13T10:04:00Z"),
    )).toBe(false);
  });

  it("does not visually group across missing message ranges or group activities", () => {
    const messages = [
      message(1, 10, "2026-11-13T10:00:00Z"),
      message(2, 10, "2026-11-13T10:01:00Z"),
      message(3, 10, "2026-11-13T10:02:00Z"),
    ];
    expect(messages.map((_, i) => getMessageGroupPosition(messages, i, { gapBeforeId: 2 })))
      .toEqual(["single", "start", "end"]);
    expect(messages.map((_, i) => getMessageGroupPosition(messages, i, { unreadBeforeId: 2 })))
      .toEqual(["single", "start", "end"]);
    expect(messages.map((_, i) => getMessageGroupPosition(messages, i, {
      interruptions: [{ createdAt: "2026-11-13T10:01:30Z" }],
    }))).toEqual(["start", "end", "single"]);
  });
});

describe("bulk message grouping", () => {
  const localAt = (minute: string) => "2026-11-13T10:" + minute + ":00";
  const nominal = [
    message(1, 1, localAt("00")),
    message(2, 1, localAt("00")),
    message(3, 1, localAt("05")),
    message(4, 1, localAt("06")),
    message(5, 2, localAt("07")),
    message(6, 2, "invalid"),
    message(7, 2, localAt("04")),
    message(8, 2, localAt("03")),
    message(9, 2, "2026-11-13T23:59:00"),
    message(10, 2, "2026-11-14T00:00:00"),
  ];
  const offsetRows = [
    message(1, 1, "2026-11-13T10:00:00Z"),
    message(2, 1, "2026-11-13T11:01:00+01:00"),
    message(3, 1, "2026-11-13T09:02:00-01:00"),
    message(4, 1, "2026-11-13T10:01:00Z"),
  ];
  const eventOptions = {
    interruptions: [
      { createdAt: localAt("06") }, { createdAt: "invalid" },
      { createdAt: localAt("00") }, { createdAt: localAt("05") }, { createdAt: localAt("05") },
      { createdAt: "2026-11-13T11:02:00+01:00" }, { createdAt: "2026-11-13T10:00:00Z" },
    ],
  };
  type Options = NonNullable<Parameters<typeof getMessageGroupPosition>[2]>;

  // Characterize the old per-row predicate independently of the shared pair implementation.
  function original(rows: Message[], options: Options) {
    const joins = (older?: Message, newer?: Message) => {
      if (!older || !newer || older.senderId !== newer.senderId
        || options.gapBeforeId === newer.id || options.unreadBeforeId === newer.id) return false;
      const earlier = new Date(older.createdAt);
      const later = new Date(newer.createdAt);
      const elapsed = later.getTime() - earlier.getTime();
      return Number.isFinite(elapsed) && elapsed >= 0 && elapsed <= 300000
        && earlier.toDateString() === later.toDateString()
        && !(options.interruptions ?? []).some(event => {
          const time = Date.parse(event.createdAt);
          return Number.isFinite(time) && time > Date.parse(older.createdAt) && time <= Date.parse(newer.createdAt);
        });
    };
    return rows.map((row, i) => {
      const before = joins(rows[i - 1], row);
      const after = joins(row, rows[i + 1]);
      return before ? after ? "middle" : "end" : after ? "start" : "single";
    });
  }

  it("preserves both projections for ties, local day changes, offsets, invalid times and cut points", () => {
    for (const rows of [[], nominal.slice(0, 1), nominal, offsetRows, [...nominal].reverse()]) {
      for (const options of [{}, eventOptions, { ...eventOptions, gapBeforeId: 2 }, { unreadBeforeId: 4 }]) {
        const expected = original(rows, options);
        expect(getMessageGroupPositions(rows, options)).toEqual(expected);
        expect(rows.map((_, i) => getMessageGroupPosition(rows, i, options))).toEqual(expected);
      }
    }
    expect(getMessageGroupPosition(nominal, -1, eventOptions)).toBe("single");
  });
});
