import { getCurrentPositionSmart, geolocationErrorMessage } from "../lib/geolocation";
import { stopNearbyPresence } from "../api/explore";
import type { FriendSearchResult } from "../../contacts";
import { type Session } from "../../../shared/types/session";
import { useRef, type SetStateAction } from "react";
import { type ToastKind } from "../../../shared/utils/toast";
import type { Dispatch, RefObject } from "react";

export type UseNearbyDiscoveryDeps = {
  apiFetch: (path: string, init?: RequestInit) => Promise<Response>;
  nearbyBusy: boolean;
  nearbyRadiusKm: number;
  nearbyRequest: RefObject<number>;
  session: Session | null;
  sessionRef: RefObject<Session | null>;
  setNearbyBusy: Dispatch<SetStateAction<boolean>>;
  setNearbyResultRadiusKm: Dispatch<SetStateAction<number>>;
  setNearbyScanning: Dispatch<SetStateAction<boolean>>;
  setNearbyUntil: Dispatch<SetStateAction<number>>;
  setNearbyUsers: Dispatch<SetStateAction<FriendSearchResult[]>>;
  setNotice: (message: string, kind?: ToastKind) => void;
};

export function useNearbyDiscovery({
  apiFetch,
  nearbyBusy,
  nearbyRadiusKm,
  nearbyRequest: nearbyRequestRef,
  session,
  sessionRef,
  setNearbyBusy,
  setNearbyResultRadiusKm,
  setNearbyScanning,
  setNearbyUntil,
  setNearbyUsers,
  setNotice,
}: UseNearbyDiscoveryDeps) {
  // React state updates are asynchronous. Claim the current scan synchronously
  // to prevent two rapid clicks issuing duplicate location/API requests.
  const inFlight = useRef<{ sessionId: string; request: number } | null>(null);
  async function findNearby() {
    const sessionId = session?.sessionId;
    if (!sessionId || nearbyBusy || inFlight.current?.sessionId === sessionId) return;
    const request = ++nearbyRequestRef.current;
    const flight = { sessionId, request };
    inFlight.current = flight;
    const isCurrentRequest = () =>
      request === nearbyRequestRef.current &&
      sessionRef.current?.sessionId === sessionId;
    setNearbyBusy(true);
    setNearbyScanning(true);
    let phase: 'location' | 'request' = 'location';
    try {
      const position = await getCurrentPositionSmart();
      if (!isCurrentRequest()) return;
      const { latitude, longitude } = position.coords;
      if (
        !Number.isFinite(latitude) ||
        !Number.isFinite(longitude) ||
        Math.abs(latitude) > 85.05112878 ||
        Math.abs(longitude) > 180
      ) {
        throw new Error(
          "Tọa độ trình duyệt không hợp lệ. Kiểm tra Latitude (vĩ độ) và Longitude (kinh độ) trong cài đặt vị trí giả lập nếu đang dùng.",
        );
      }
      phase = 'request';
      const response = await apiFetch("/api/users/nearby", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          latitude,
          longitude,
          radiusKm: nearbyRadiusKm,
        }),
      });
      if (!isCurrentRequest()) return;
      if (!response.ok)
        throw new Error(
          response.status === 429 ? "Chờ 10 giây trước khi tìm lại."
            : response.status === 400 ? "Máy chủ không chấp nhận tọa độ hoặc bán kính tìm kiếm (400)."
            : response.status === 401 || response.status === 403 ? "Không có quyền tìm người quanh đây. Kiểm tra phiên đăng nhập."
            : response.status === 404 || response.status === 405 ? "Máy chủ chưa hỗ trợ API tìm người quanh đây."
            : response.status >= 500 ? "Dịch vụ tìm người quanh đây đang gặp lỗi. Thử lại sau."
            : "Không tìm được bạn quanh đây. Thử lại sau.",
        );
      const result = (await response.json()) as {
        users: FriendSearchResult[];
        expiresAt: string;
        cacheExpiresAt?: string;
        radiusKm?: number;
      };
      if (!isCurrentRequest()) return;
      const expiresAt = Date.parse(result.expiresAt);
      if (!Array.isArray(result.users) || !Number.isFinite(expiresAt)) {
        throw new Error("Máy chủ trả dữ liệu Quanh đây không hợp lệ.");
      }
      setNearbyUsers(result.users);
      setNearbyResultRadiusKm(result.radiusKm ?? nearbyRadiusKm);
      setNearbyUntil(expiresAt);
      setNotice(
        result.users.length
          ? `Quét thành công: tìm thấy ${result.users.length} người trong bán kính ${nearbyRadiusKm} km.`
          : `Quét thành công nhưng chưa tìm thấy người dùng trong bán kính ${nearbyRadiusKm} km.`,
        result.users.length ? "success" : "info",
      );
    } catch (error) {
      if (!isCurrentRequest()) return;
      const message = phase === 'location' ? await geolocationErrorMessage(error)
        : error instanceof Error && error.message ? error.message : "Mất kết nối với dịch vụ Quanh đây.";
      if (isCurrentRequest()) {
        setNotice(message, "error");
        return message;
      }
    } finally {
      if (inFlight.current === flight) inFlight.current = null;
      if (isCurrentRequest()) {
        setNearbyBusy(false);
        setNearbyScanning(false);
      }
    }
  }
  async function stopNearby() {
    const sessionId = session?.sessionId;
    if (!sessionId || nearbyBusy || inFlight.current?.sessionId === sessionId) return;
    const request = ++nearbyRequestRef.current;
    const flight = { sessionId, request };
    inFlight.current = flight;
    const isCurrentRequest = () =>
      request === nearbyRequestRef.current && sessionRef.current?.sessionId === sessionId;
    setNearbyBusy(true);
    try {
      const response = await stopNearbyPresence(apiFetch);
      if (!isCurrentRequest()) return;
      if (!response.ok)
        throw new Error("Chưa tắt được Quanh đây. Thử lại sau.");
      setNearbyUntil(0);
      setNearbyUsers([]);
      setNotice("Đã tắt Quanh đây và xóa cache vị trí gần nhất.", "success");
    } catch (error) {
      if (!isCurrentRequest()) return;
      setNotice(
        error instanceof Error
          ? error.message
          : "Mất kết nối. Chưa xác nhận đã tắt Quanh đây.",
        "error",
      );
    } finally {
      if (inFlight.current === flight) inFlight.current = null;
      if (isCurrentRequest()) setNearbyBusy(false);
    }
  }

  return {
    findNearby,
    stopNearby,
  };
}