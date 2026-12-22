import type { ApiRequest } from "../../../shared/types/api";

export type EventRSVPStatus = "going" | "interested" | "declined";

export type SocialEvent = {
  id: number;
  creatorId: number;
  title: string;
  description: string;
  location: string;
  startsAt: string;
  conversationId?: number;
  goingCount: number;
  interestedCount: number;
  myRsvp?: EventRSVPStatus;
  createdAt: string;
};

export async function listSocialEvents(request: ApiRequest): Promise<SocialEvent[]> {
  const res = await request("/api/feed/events", { cache: "no-store" });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return (await res.json()) as SocialEvent[];
}

export async function createSocialEvent(
  request: ApiRequest,
  body: {
    title: string;
    description?: string;
    location?: string;
    startsAt: string;
    conversationId?: number;
  },
): Promise<SocialEvent> {
  const res = await request("/api/feed/events", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return (await res.json()) as SocialEvent;
}

export async function rsvpSocialEvent(
  request: ApiRequest,
  eventId: number,
  status: EventRSVPStatus,
): Promise<{ eventId: number; status: EventRSVPStatus }> {
  const res = await request(`/api/feed/events/${eventId}/rsvp`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ status }),
  });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return (await res.json()) as { eventId: number; status: EventRSVPStatus };
}
