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

export function listSocialEvents(request: ApiRequest): Promise<SocialEvent[]> {
  return request("/api/feed/events", { cache: "no-store" });
}

export function createSocialEvent(
  request: ApiRequest,
  body: {
    title: string;
    description?: string;
    location?: string;
    startsAt: string;
    conversationId?: number;
  },
): Promise<SocialEvent> {
  return request("/api/feed/events", { method: "POST", body });
}

export function rsvpSocialEvent(
  request: ApiRequest,
  eventId: number,
  status: EventRSVPStatus,
): Promise<{ eventId: number; status: EventRSVPStatus }> {
  return request(`/api/feed/events/${eventId}/rsvp`, { method: "POST", body: { status } });
}
