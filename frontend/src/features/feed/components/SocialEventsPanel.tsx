import { useEffect, useState, type FormEvent } from "react";
import { Calendar, MapPin, Plus } from "lucide-react";
import { useUiTranslation, type UiCopyKey } from "../../../shared/i18n/locale";
import type { ApiRequest } from "../../../shared/types/api";
import { useLatest } from "../../../shared/hooks/useLatest";
import {
  createSocialEvent,
  listSocialEvents,
  rsvpSocialEvent,
  type EventRSVPStatus,
  type SocialEvent,
} from "../api/events";

const rsvpLabelKeys: Record<EventRSVPStatus, UiCopyKey> = {
  going: "feed.events.rsvp.going",
  interested: "feed.events.rsvp.interested",
  declined: "feed.events.rsvp.declined",
};

type Props = { request: ApiRequest };

export default function SocialEventsPanel({ request }: Props) {
  const t = useUiTranslation();
  const requestRef = useLatest(request);
  const [events, setEvents] = useState<SocialEvent[]>([]);
  const [loading, setLoading] = useState(true);
  const [title, setTitle] = useState("");
  const [location, setLocation] = useState("");
  const [busy, setBusy] = useState(false);

  const [refresh, setRefresh] = useState(0);

  useEffect(() => {
    let current = true;
    const show = (items: SocialEvent[]) => {
      if (!current) return;
      setEvents(items);
      setLoading(false);
    };
    void listSocialEvents(requestRef.current).then(
      (data) => show(Array.isArray(data) ? data : []),
      () => show([]),
    );
    return () => {
      current = false;
    };
  }, [requestRef, refresh]);

  async function handleCreate(event: FormEvent) {
    event.preventDefault();
    const trimmed = title.trim();
    if (!trimmed || busy) return;
    setBusy(true);
    try {
      const startsAt = new Date(Date.now() + 3 * 24 * 60 * 60 * 1000).toISOString();
      const created = await createSocialEvent(request, {
        title: trimmed,
        location: location.trim(),
        startsAt,
      });
      setEvents((curr) => [created, ...curr]);
      setTitle("");
      setLocation("");
    } catch {
      /* Leave draft intact if creation fails. */
    } finally {
      setBusy(false);
    }
  }

  async function handleRsvp(eventId: number, status: EventRSVPStatus) {
    try {
      await rsvpSocialEvent(request, eventId, status);
      setRefresh((value) => value + 1);
    } catch {
      /* Ignore failed RSVP toggle. */
    }
  }

  return (
    <section
      aria-labelledby="social-events-heading"
      className="@container space-y-ui-3 rounded-ui-lg border border-border bg-card p-ui-4 shadow-ui-sm"
    >
      <div className="flex items-center gap-ui-2">
        <Calendar className="size-icon-md text-primary" aria-hidden="true" />
        <h2 id="social-events-heading" className="text-ui-section font-semibold text-foreground">
          {t("feed.events.title")}
        </h2>
      </div>

      <form onSubmit={handleCreate} className="grid gap-ui-2 @lg:grid-cols-[1fr_1fr_auto]">
        <input
          type="text"
          value={title}
          onChange={(e) => setTitle(e.target.value)}
          placeholder={t("feed.events.titlePlaceholder")}
          className="h-control-md min-w-0 rounded-ui-md border border-border bg-surface-input px-ui-3 text-ui-body text-foreground"
        />
        <input
          type="text"
          value={location}
          onChange={(e) => setLocation(e.target.value)}
          placeholder={t("feed.events.locationPlaceholder")}
          className="h-control-md min-w-0 rounded-ui-md border border-border bg-surface-input px-ui-3 text-ui-body text-foreground"
        />
        <button
          type="submit"
          disabled={!title.trim() || busy}
          className="inline-flex h-control-md items-center justify-center gap-1 rounded-ui-md bg-primary px-ui-4 text-ui-label font-semibold text-primary-foreground disabled:opacity-50"
        >
          <Plus className="size-icon-sm" aria-hidden="true" />
          {t("feed.events.create")}
        </button>
      </form>

      {loading ? (
        <p className="text-ui-body text-muted-foreground">{t("feed.events.loading")}</p>
      ) : events.length === 0 ? (
        <p className="text-ui-body text-muted-foreground">{t("feed.events.empty")}</p>
      ) : (
        <ul role="list" className="m-0 list-none space-y-ui-2 p-0">
          {events.map((ev) => (
            <li key={ev.id} className="rounded-ui-md border border-border p-ui-3">
              <p className="wrap-anywhere text-ui-body font-semibold text-foreground">{ev.title}</p>
              {ev.location && (
                <p className="mt-1 flex items-center gap-1 wrap-anywhere text-ui-caption text-muted-foreground">
                  <MapPin className="size-icon-sm" aria-hidden="true" />
                  {ev.location}
                </p>
              )}
              <p className="mt-1 text-ui-caption text-muted-foreground">
                {t("feed.events.counts", { going: ev.goingCount, interested: ev.interestedCount })}
              </p>
              <div className="mt-ui-2 flex flex-wrap gap-ui-2">
                {(["going", "interested", "declined"] as const).map((st) => (
                  <button
                    key={st}
                    type="button"
                    aria-pressed={ev.myRsvp === st}
                    onClick={() => void handleRsvp(ev.id, st)}
                    className={`h-control-sm rounded-ui-sm border px-ui-3 text-ui-caption font-semibold ${
                      ev.myRsvp === st
                        ? "border-primary bg-primary text-primary-foreground"
                        : "border-border bg-card text-foreground"
                    }`}
                  >
                    {t(rsvpLabelKeys[st])}
                  </button>
                ))}
              </div>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
