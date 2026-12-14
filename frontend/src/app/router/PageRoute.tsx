import { useOutletContext } from "react-router-dom";
import AppPageErrorBoundary from "../layouts/AppPageErrorBoundary";
import type { RoutePageKey, AppPageContext } from "./routePageContext";

/**
 * Route-owned page surface. Keep the existing DOM and CSS class contracts:
 * global layout owns the header/sidebar, while this outlet owns the frame.
 */
export default function PageRoute({ page }: { page: RoutePageKey }) {
  const context = useOutletContext<AppPageContext>();
  const { beforeFeed, frameClassName } = context;
  // Shared dialogs remain in their original DOM order as feature-owned pages
  // are progressively routed. No new CSS or mounting boundary is introduced.
  const pageContent = page === "chat"
    ? <>{context.chat}{beforeFeed}{context.afterFeed}</>
    : page === "feed"
      ? <>{beforeFeed}{context.feed}{context.afterFeed}</>
      : page === "profile" || page === "travel"
        ? <>{beforeFeed}{context.afterFeed}{context.profile}</>
        : context[page];
  return (
    <section className={`phone-frame modern-frame ${frameClassName}`.trim()} data-route-page={page}>
      <AppPageErrorBoundary>{pageContent}</AppPageErrorBoundary>
    </section>
  );
}