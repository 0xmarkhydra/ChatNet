import type { ApiRequest } from "../../../shared/types/api";

export type PlaceCategory = "food" | "cafe" | "hotel" | "attraction" | "shop" | "other";

export type SavedPlace = {
  id: number;
  placeKey: string;
  name: string;
  category: PlaceCategory;
  address: string;
  note: string;
  lat?: number;
  lng?: number;
  createdAt: string;
};

export async function listSavedPlaces(request: ApiRequest, category?: PlaceCategory): Promise<SavedPlace[]> {
  const query = category ? `?category=${encodeURIComponent(category)}` : "";
  const res = await request(`/api/places/saved${query}`, { cache: "no-store" });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return (await res.json()) as SavedPlace[];
}

export async function savePlace(
  request: ApiRequest,
  body: {
    placeKey?: string;
    name: string;
    category: PlaceCategory;
    address?: string;
    note?: string;
    lat?: number;
    lng?: number;
  },
): Promise<SavedPlace> {
  const res = await request("/api/places/saved", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return (await res.json()) as SavedPlace;
}

export async function deleteSavedPlace(request: ApiRequest, id: number): Promise<void> {
  const res = await request(`/api/places/saved/${id}`, { method: "DELETE" });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
}
