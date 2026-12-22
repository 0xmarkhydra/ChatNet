import { useEffect, useState, type FormEvent } from "react";
import { MapPin, Plus, Trash2 } from "lucide-react";
import { useUiTranslation, type UiCopyKey } from "../../../shared/i18n/locale";
import type { ApiRequest } from "../../../shared/types/api";
import { useLatest } from "../../../shared/hooks/useLatest";
import {
  deleteSavedPlace,
  listSavedPlaces,
  savePlace,
  type PlaceCategory,
  type SavedPlace,
} from "../api/savedPlaces";

const categories: PlaceCategory[] = ["food", "cafe", "hotel", "attraction", "shop", "other"];
const categoryLabelKeys: Record<PlaceCategory | "all", UiCopyKey> = {
  all: "discover.savedPlaces.cat.all",
  food: "discover.savedPlaces.cat.food",
  cafe: "discover.savedPlaces.cat.cafe",
  hotel: "discover.savedPlaces.cat.hotel",
  attraction: "discover.savedPlaces.cat.attraction",
  shop: "discover.savedPlaces.cat.shop",
  other: "discover.savedPlaces.cat.other",
};

type Props = { request: ApiRequest };

export default function SavedPlacesPanel({ request }: Props) {
  const t = useUiTranslation();
  const requestRef = useLatest(request);
  const [places, setPlaces] = useState<SavedPlace[]>([]);
  const [category, setCategory] = useState<PlaceCategory | "all">("all");
  const [loadedCategory, setLoadedCategory] = useState<PlaceCategory | "all" | null>(null);
  const loading = loadedCategory !== category;
  const [name, setName] = useState("");
  const [address, setAddress] = useState("");
  const [formCategory, setFormCategory] = useState<PlaceCategory>("food");
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    let current = true;
    const show = (items: SavedPlace[]) => {
      if (!current) return;
      setPlaces(items);
      setLoadedCategory(category);
    };
    void listSavedPlaces(requestRef.current, category === "all" ? undefined : category).then(
      (data) => show(Array.isArray(data) ? data : []),
      () => show([]),
    );
    return () => {
      current = false;
    };
  }, [requestRef, category]);

  async function handleAdd(event: FormEvent) {
    event.preventDefault();
    const trimmed = name.trim();
    if (!trimmed || busy) return;
    setBusy(true);
    try {
      const created = await savePlace(request, {
        name: trimmed,
        category: formCategory,
        address: address.trim(),
      });
      setPlaces((curr) => [created, ...curr]);
      setName("");
      setAddress("");
    } catch {
      /* Leave draft intact if save fails. */
    } finally {
      setBusy(false);
    }
  }

  async function handleDelete(id: number) {
    try {
      await deleteSavedPlace(request, id);
      setPlaces((curr) => curr.filter((item) => item.id !== id));
    } catch {
      /* Leave item in list if delete fails. */
    }
  }

  return (
    <section
      aria-labelledby="saved-places-heading"
      className="space-y-ui-4 rounded-ui-lg border border-border bg-card p-ui-4 shadow-ui-sm"
    >
      <div className="flex flex-wrap items-center justify-between gap-ui-2">
        <h2 id="saved-places-heading" className="text-ui-section font-semibold text-foreground">
          {t("discover.savedPlaces.title")}
        </h2>
        <div className="flex flex-wrap gap-ui-1">
          {(["all", ...categories] as const).map((cat) => (
            <button
              key={cat}
              type="button"
              aria-pressed={category === cat}
              onClick={() => setCategory(cat)}
              className={`h-control-sm rounded-ui-sm border px-ui-3 text-ui-caption font-semibold ${
                category === cat
                  ? "border-primary bg-primary text-primary-foreground"
                  : "border-border bg-card text-muted-foreground"
              }`}
            >
              {t(categoryLabelKeys[cat])}
            </button>
          ))}
        </div>
      </div>

      <form onSubmit={handleAdd} className="grid gap-ui-2 sm:grid-cols-[1fr_1fr_auto_auto]">
        <input
          type="text"
          value={name}
          onChange={(e) => setName(e.target.value)}
          placeholder={t("discover.savedPlaces.namePlaceholder")}
          className="h-control-md rounded-ui-md border border-border bg-surface-input px-ui-3 text-ui-body text-foreground"
        />
        <input
          type="text"
          value={address}
          onChange={(e) => setAddress(e.target.value)}
          placeholder={t("discover.savedPlaces.addressPlaceholder")}
          className="h-control-md rounded-ui-md border border-border bg-surface-input px-ui-3 text-ui-body text-foreground"
        />
        <select
          value={formCategory}
          onChange={(e) => setFormCategory(e.target.value as PlaceCategory)}
          className="h-control-md rounded-ui-md border border-border bg-surface-input px-ui-2 text-ui-body text-foreground"
        >
          {categories.map((cat) => (
            <option key={cat} value={cat}>
              {t(categoryLabelKeys[cat])}
            </option>
          ))}
        </select>
        <button
          type="submit"
          disabled={!name.trim() || busy}
          className="inline-flex h-control-md items-center justify-center gap-1 rounded-ui-md bg-primary px-ui-4 text-ui-label font-semibold text-primary-foreground disabled:opacity-50"
        >
          <Plus className="size-icon-sm" aria-hidden="true" />
          {t("discover.savedPlaces.add")}
        </button>
      </form>

      {loading ? (
        <p className="text-ui-body text-muted-foreground">{t("discover.savedPlaces.loading")}</p>
      ) : places.length === 0 ? (
        <p className="text-ui-body text-muted-foreground">{t("discover.savedPlaces.empty")}</p>
      ) : (
        <ul className="divide-y divide-border">
          {places.map((place) => (
            <li key={place.id} className="flex items-center gap-ui-3 py-ui-3">
              <span className="inline-flex size-control-md shrink-0 items-center justify-center rounded-ui-md bg-muted text-primary">
                <MapPin className="size-icon-sm" aria-hidden="true" />
              </span>
              <div className="min-w-0 flex-1">
                <p className="truncate text-ui-body font-semibold text-foreground">{place.name}</p>
                <p className="truncate text-ui-caption text-muted-foreground">
                  {t(categoryLabelKeys[place.category])}
                  {place.address ? ` · ${place.address}` : ""}
                </p>
              </div>
              <button
                type="button"
                aria-label={t("discover.savedPlaces.delete")}
                onClick={() => void handleDelete(place.id)}
                className="inline-flex size-control-md items-center justify-center rounded-ui-md text-muted-foreground hover:text-destructive"
              >
                <Trash2 className="size-icon-sm" aria-hidden="true" />
              </button>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
