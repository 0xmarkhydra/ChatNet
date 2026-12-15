import { parsePostExtras } from "./postExtras";
import type { Post, PublishLocation } from "../types";

const TARGET_ACCURACY = 10;
const IMPROVEMENT_MS = 5000;
const CAPTURE_MS = 20000;

export function toPublishLocation(position: GeolocationPosition, now = Date.now()): PublishLocation | null {
  const { latitude, longitude, accuracy } = position.coords;
  if (![latitude, longitude, accuracy, position.timestamp].every(Number.isFinite) ||
    Math.abs(latitude) > 90 || Math.abs(longitude) > 180 || accuracy <= 0 || accuracy > 20040000 ||
    now - position.timestamp > 120000 || position.timestamp - now > 15000) return null;
  return { latitude, longitude, accuracy, capturedAt: new Date(position.timestamp).toISOString() };
}

export function publishLocationLabel(accuracy: number): string {
  const distance = accuracy >= 1000 ? `${Math.ceil(accuracy / 100) / 10} km` : `${Math.ceil(accuracy)} m`;
  return `📍 Vị trí đăng · ±${distance}`;
}

function captureCoordinates(): Promise<PublishLocation> {
  return new Promise((resolve, reject) => {
    if (!window.isSecureContext || !navigator.geolocation) {
      reject(new Error("Cần HTTPS (hoặc localhost) và dịch vụ định vị để đăng bài công khai."));
      return;
    }
    let watch: number | undefined;
    let improvementTimer: ReturnType<typeof setTimeout> | undefined;
    let best: PublishLocation | undefined;
    let done = false;
    let highError: GeolocationPositionError | undefined;
    let lowError: GeolocationPositionError | undefined;
    const finish = () => {
      if (done) return;
      done = true;
      clearTimeout(timer);
      clearTimeout(improvementTimer);
      if (watch !== undefined) navigator.geolocation.clearWatch(watch);
      if (best) { resolve(best); return; }
      const denied = highError?.code === 1 || lowError?.code === 1;
      const detail = (lowError?.message || highError?.message || "").trim().slice(0, 180);
      const suffix = detail ? " Chi tiết trình duyệt: " + detail : "";
      if (denied) {
        // PERMISSION_DENIED can be caused by OS or browser policy, not only a denied site prompt.
        const permission = navigator.permissions?.query({ name: "geolocation" });
        if (permission) {
          void permission.then(status => {
            reject(new Error((status.state === "denied"
              ? "Trình duyệt đang chặn vị trí của trang này. Kiểm tra quyền Location của đúng địa chỉ ứng dụng."
              : "Trang đã có thể được cấp quyền nhưng trình duyệt không lấy được vị trí (GPS 1). Kiểm tra Windows > Settings > Privacy & security > Location, bật Location services và quyền vị trí cho ứng dụng desktop.") + suffix));
          }, () => reject(new Error("Không lấy được vị trí (GPS 1). Kiểm tra quyền của trang và dịch vụ vị trí hệ điều hành." + suffix)));
        } else reject(new Error("Không lấy được vị trí (GPS 1). Kiểm tra quyền của trang và dịch vụ vị trí hệ điều hành." + suffix));
      } else {
        reject(new Error("Không xác định được vị trí. Hãy bật dịch vụ vị trí, Wi-Fi hoặc dữ liệu di động và thử lại." + suffix));
      }
    };
    const timer = setTimeout(finish, CAPTURE_MS);
    const accept = (position: GeolocationPosition) => {
      if (done) return;
      const location = toPublishLocation(position);
      if (!location) return;
      if (!best || location.accuracy < best.accuracy) best = location;
      if (best.accuracy <= TARGET_ACCURACY) finish();
      else if (improvementTimer === undefined) improvementTimer = setTimeout(finish, IMPROVEMENT_MS);
    };
    const failHigh = (error: GeolocationPositionError) => {
      if (done) return;
      highError = error;
      // One provider failing must not cancel a successful network-assisted fix.
      if (error.code === 1 && lowError) finish();
    };
    const failLow = (error: GeolocationPositionError) => {
      if (done) return;
      lowError = error;
      if (highError?.code === 1) finish();
    };
    try {
      watch = navigator.geolocation.watchPosition(accept, failHigh, { enableHighAccuracy: true, maximumAge: 0, timeout: CAPTURE_MS });
      if (done) navigator.geolocation.clearWatch(watch);
    } catch {
      // Continue with the independent network provider even if the watch cannot start.
    }
    if (!done) {
      try {
        navigator.geolocation.getCurrentPosition(accept, failLow, { enableHighAccuracy: false, maximumAge: 60000, timeout: CAPTURE_MS });
      } catch {
        if (watch === undefined) finish();
      }
    }
  });
}

// Resolve only the publishing device's current coordinates, never stored posts.
export function locationPlaceName(data: Record<string, unknown>, accuracy: number): string {
  const keys = accuracy > 50000 ? ["principalSubdivision", "countryName"] :
    accuracy > 10000 ? ["city", "principalSubdivision", "countryName"] :
    ["locality", "city", "principalSubdivision", "countryName"];
  const names = keys.map(key => typeof data[key] === "string" ? (data[key] as string).trim() : "")
    .filter(Boolean);
  return Array.from(new Set(names)).join(", ").slice(0, 160);
}

export async function resolvePublishPlace(location: PublishLocation): Promise<PublishLocation> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 3500);
  try {
    const query = new URLSearchParams({ latitude: String(location.latitude), longitude: String(location.longitude), localityLanguage: "vi" });
    const response = await fetch("https://api.bigdatacloud.net/data/reverse-geocode-client?" + query, { signal: controller.signal, credentials: "omit", referrerPolicy: "no-referrer" });
    if (!response.ok) return location;
    const data = await response.json();
    const placeName = data && typeof data === "object" ? locationPlaceName(data, location.accuracy) : "";
    return placeName ? { ...location, placeName } : location;
  } catch {
    return location;
  } finally {
    clearTimeout(timer);
  }
}

export async function capturePublicPostLocation(): Promise<PublishLocation> {
  return resolvePublishPlace(await captureCoordinates());
}

export function publishLocationTag(location: PublishLocation): string {
  const name = location.placeName?.trim();
  return name || "";
}
/** Keep device GPS and user-selected check-ins independent. */
export function postLocationTags(post: Pick<Post, "visibility" | "publishLocation" | "content">) {
  const tags: { label: string; title: string; href: string; usesGps: boolean }[] = [];
  const gps = post.visibility === "public" ? post.publishLocation : undefined;
  if (gps) {
    const label = publishLocationTag(gps);
    // Show a named area, or a rounded map point when reverse geocoding fails.
    // Explicit user-selected check-ins below retain their original map behavior.
    const precision = gps.accuracy > 50000 ? 0 : gps.accuracy > 10000 ? 1 : 2;
    const query = label || `${gps.latitude.toFixed(precision)},${gps.longitude.toFixed(precision)}`;
    tags.push({ label, title: publishLocationLabel(gps.accuracy), href: "https://www.google.com/maps/search/?api=1&query=" + encodeURIComponent(query), usesGps: true });
  }
  const value = parsePostExtras(post.content).location;
  const name = checkInDisplayName(value);
  const pin = parseMapCheckIn(value);
  if (name) tags.push({ label: name, title: pin ? "Mở vị trí đã ghim trên bản đồ" : "Mở bản đồ theo tên địa điểm", href: "https://www.google.com/maps/search/?api=1&query=" + encodeURIComponent(checkInMapQuery(value)), usesGps: false });
  return tags;
}

export function postLocationTag(post: Pick<Post, "visibility" | "publishLocation" | "content">) {
  return postLocationTags(post)[0] ?? null;
}

// Preserve the existing check-in content format, including on older backend deployments.
export type MapCheckIn = { name: string; latitude: number; longitude: number };
const pinSuffix = / \[map:(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)\]$/;
export function parseMapCheckIn(value: string): MapCheckIn | null {
  const match = value.match(pinSuffix);
  if (!match) return null;
  const latitude = Number(match[1]), longitude = Number(match[2]);
  if (!Number.isFinite(latitude) || !Number.isFinite(longitude) || Math.abs(latitude) > 90 || Math.abs(longitude) > 180) return null;
  return { name: value.slice(0, match.index).trim() || "Vị trí đã chọn", latitude, longitude };
}
export function formatMapCheckIn(pin: MapCheckIn): string {
  if (!Number.isFinite(pin.latitude) || !Number.isFinite(pin.longitude) || Math.abs(pin.latitude) > 90 || Math.abs(pin.longitude) > 180) return "";
  const name = pin.name.replace(/[\r\n]+/g, " ").trim().slice(0, 120) || "Vị trí đã chọn";
  return `${name} [map:${pin.latitude.toFixed(6)},${pin.longitude.toFixed(6)}]`;
}
export function checkInDisplayName(value: string): string { return parseMapCheckIn(value)?.name ?? value; }
export function checkInMapQuery(value: string): string {
  const pin = parseMapCheckIn(value);
  return pin ? `${pin.latitude},${pin.longitude}` : value;
}