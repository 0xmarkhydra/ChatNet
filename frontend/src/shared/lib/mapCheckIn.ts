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
