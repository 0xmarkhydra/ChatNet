import type { Message } from "../types";

// A short pause from the same sender is one visual burst, not a new message block.
export const MESSAGE_GROUP_WINDOW_MS = 5 * 60 * 1000;

type GroupingMessage = Pick<Message, "id" | "senderId" | "createdAt">;
type Interruption = { createdAt: string };

export type MessageGroupPosition = "single" | "start" | "middle" | "end";

export function areMessagesInSameBurst(
  earlier: GroupingMessage | null | undefined,
  later: GroupingMessage | null | undefined,
): boolean {
  if (!earlier || !later || earlier.senderId !== later.senderId) return false;
  const start = new Date(earlier.createdAt);
  const end = new Date(later.createdAt);
  const elapsed = end.getTime() - start.getTime();
  return Number.isFinite(elapsed) &&
    elapsed >= 0 &&
    elapsed <= MESSAGE_GROUP_WINDOW_MS &&
    start.toDateString() === end.toDateString();
}

type GroupingOptions = {
  gapBeforeId?: number | null;
  unreadBeforeId?: number | null;
  interruptions?: readonly Interruption[];
};

function createAdjacencyCheck(options: GroupingOptions) {
  let interruptionTimes: number[] | undefined;
  return (earlier: GroupingMessage | undefined, later: GroupingMessage | undefined) => {
    if (!earlier || !later || options.gapBeforeId === later.id || options.unreadBeforeId === later.id
      || !areMessagesInSameBurst(earlier, later)) return false;

    interruptionTimes ??= (options.interruptions ?? []).map(item => Date.parse(item.createdAt))
      .filter(Number.isFinite).sort((a, b) => a - b);
    if (!interruptionTimes.length) return true;

    const start = Date.parse(earlier.createdAt);
    const end = Date.parse(later.createdAt);
    if (!Number.isFinite(start) || !Number.isFinite(end)) return true;

    // The first interruption strictly after the earlier message is the only possible boundary.
    let low = 0;
    let high = interruptionTimes.length;
    while (low < high) {
      const mid = Math.floor((low + high) / 2);
      if (interruptionTimes[mid] <= start) low = mid + 1;
      else high = mid;
    }
    return low === interruptionTimes.length || interruptionTimes[low] > end;
  };
}

function positionFromAdjacency(previous?: boolean, next?: boolean): MessageGroupPosition {
  if (previous && next) return "middle";
  if (previous) return "end";
  if (next) return "start";
  return "single";
}

export function getMessageGroupPosition(
  messages: readonly GroupingMessage[], index: number, options: GroupingOptions = {},
): MessageGroupPosition {
  const message = messages[index];
  if (!message) return "single";
  const joins = createAdjacencyCheck(options);
  return positionFromAdjacency(
    joins(messages[index - 1], message), joins(message, messages[index + 1]),
  );
}

export function getMessageGroupPositions(
  messages: readonly GroupingMessage[], options: GroupingOptions = {},
): MessageGroupPosition[] {
  const joins = createAdjacencyCheck(options);
  const precedingEdges = messages.map((message, index) => joins(messages[index - 1], message));
  return messages.map((_, index) => positionFromAdjacency(precedingEdges[index], precedingEdges[index + 1]));
}
