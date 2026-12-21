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

export function listSavedPlaces(request: ApiRequest, category?: PlaceCategory): Promise<SavedPlace[]> {
  const query = category ? `?category=${encodeURIComponent(category)}` : "";
  return request(`/api/places/saved${query}`, { cache: "no-store" });
}

export function savePlace(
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
  return request("/api/places/saved", { method: "POST", body });
}

export function deleteSavedPlace(request: ApiRequest, id: number): Promise<void> {
  return request(`/api/places/saved/${id}`, { method: "DELETE" });
}
