import type { ComponentProps, ReactNode } from "react";
import AppHeader, { AppHeaderActions } from "./AppHeader";
import HeaderTitle, { type HeaderTitleProps } from "./HeaderTitle";
import HeaderActions, { type HeaderActionsProps } from "./HeaderActions";
import HeaderAccount from "./HeaderAccount";
import HeaderFeedTabs from "./HeaderFeedTabs";

type Props = {
  title: HeaderTitleProps;
  actions: Omit<HeaderActionsProps, "tab" | "desktopSection">;
  account: Omit<ComponentProps<typeof HeaderAccount>, "variant" | "desktopOnly">;
  feedTabs: ComponentProps<typeof HeaderFeedTabs>;
  quickSearch: ReactNode;
  mobileChatHeader: boolean;
};

/** Compose the shared toolbar; navigation and feature actions remain caller-owned. */
export default function AppShellHeader({ title, actions, account, feedTabs, quickSearch, mobileChatHeader }: Props) {
  const { tab, desktopSection } = title;
  const showHeaderAccount =
    tab === "profile" || tab === "feed" || tab === "notifications" ||
    (tab === "chat" && desktopSection === "groups");
  return (
    <AppHeader
      mobileSearchActions={tab !== "chat" || mobileChatHeader}
      className={`chatnet-appbar ${tab === "profile" || tab === "discover" ? "mobile-section-header" : ""}`}
      start={<HeaderTitle {...title} />}
      center={tab === "feed" ? (
        <>
          <div className="appbar-feed-desktop"><HeaderFeedTabs {...feedTabs} /></div>
          <div className="appbar-feed-mobile">{quickSearch}</div>
        </>
      ) : quickSearch}
      end={
        <AppHeaderActions account={<HeaderAccount {...account} variant={tab === "profile" ? "settings" : "profile"} desktopOnly={!showHeaderAccount} />}>
          <HeaderActions {...actions} tab={tab} desktopSection={desktopSection} />
        </AppHeaderActions>
      }
    />
  );
}