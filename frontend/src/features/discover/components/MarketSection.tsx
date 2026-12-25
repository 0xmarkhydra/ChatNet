import { useUiTranslation } from '@/shared/i18n/locale'
import { lazy } from "react";
import { useSearchParams } from "react-router-dom";
import { Suspense } from "react";
import { ErrorBoundary } from "../../../shared/ui/ErrorBoundary";
import { AsyncSectionFallback } from "../../../shared/ui/AsyncSectionFallback";
import { type Session } from "../../../shared/types/session";
import type { Tab } from "../../../shared/types/navigation";

const Marketplace = lazy(() => import("./Marketplace"));

export type MarketSectionProps = {
  searchQuery: string;
  apiFetch: (path: string, init?: RequestInit) => Promise<Response>;
  session: Session;
  switchTab: (nextTab: Tab) => void;
};

export default function MarketSection({
  searchQuery,
  apiFetch,
  session,
}: MarketSectionProps) {
  const trUi = useUiTranslation()
  const [params] = useSearchParams()

  return (
      <ErrorBoundary resetKey={session.sessionId} fallback={(retry) => <AsyncSectionFallback title={trUi("discover.market")} onRetry={retry} onReload={() => window.location.reload()} />}>
      <Suspense fallback={<AsyncSectionFallback title={trUi("discover.market")} loading />}>
            <Marketplace
              searchQuery={searchQuery}
              initialView={params.get("view") === "orders" ? "orders" : undefined}
              key={session.sessionId}
              userId={session.user.id}
              request={apiFetch}
            />
          </Suspense>
      </ErrorBoundary>
  );
}
