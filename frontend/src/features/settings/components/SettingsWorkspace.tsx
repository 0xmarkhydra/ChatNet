import type { ReactNode } from "react";
import { UI_MESSAGES, type UIMessageKey } from "../../i18n";
import { useLocation, useNavigate } from "react-router-dom";
import {
  Bell, Database, Languages, LockKeyhole, MessageCircle,
  Monitor, Palette, ShieldCheck, UserRound,
} from "lucide-react";
import type { UserPrivacy } from "../../profile";
import PrivacySettingsPanel from "./PrivacySettingsPanel";
import { cn } from "@/shared/lib/utils";

export type Section =
  | "account" | "privacy" | "security" | "notifications" | "language"
  | "messages" | "appearance" | "storage" | "devices";

type Props = {
  t?: (key: UIMessageKey) => string;
  privacy: UserPrivacy | null;
  privacyLoading: boolean;
  privacyBusy: boolean;
  privacyError: string;
  onPrivacyRetry: () => void;
  onSavePrivacy: (next: UserPrivacy) => Promise<void>;
  account: ReactNode;
  security: ReactNode;
  notifications: ReactNode;
  language: ReactNode;
  messages: ReactNode;
  appearance: ReactNode;
  storage: ReactNode;
  devices: ReactNode;
};

export const SETTINGS_SECTIONS = [
  { id: "account", label: "settings.account", subtitle: "settings.accountHint", icon: UserRound },
  { id: "privacy", label: "settings.privacy", subtitle: "settings.privacyHint", icon: ShieldCheck },
  { id: "security", label: "settings.security", subtitle: "settings.securityHint", icon: LockKeyhole },
  { id: "notifications", label: "settings.notifications", subtitle: "settings.notificationsHint", icon: Bell },
  { id: "language", label: "settings.language", subtitle: "settings.languageHint", icon: Languages },
  { id: "messages", label: "settings.messages", subtitle: "settings.messagesHint", icon: MessageCircle },
  { id: "appearance", label: "settings.appearance", subtitle: "settings.appearanceHint", icon: Palette },
  { id: "storage", label: "settings.storage", subtitle: "settings.storageHint", icon: Database },
  { id: "devices", label: "settings.devices", subtitle: "settings.devicesHint", icon: Monitor },
] as const;


export default function SettingsWorkspace({
  t = key => UI_MESSAGES[key], privacy, privacyLoading, privacyBusy, privacyError, onPrivacyRetry, onSavePrivacy,
  account, security, notifications, language, messages, appearance, storage, devices,
}: Props) {
  const location = useLocation();
  const navigate = useNavigate();
  const segment = location.pathname.startsWith("/settings/")
    ? location.pathname.slice("/settings/".length).replace(/\/$/, "")
    : "privacy";
  const selected: Section = SETTINGS_SECTIONS.some((item) => item.id === segment)
    ? segment as Section : "privacy";
  const currentSection = SETTINGS_SECTIONS.find((item) => item.id === selected) ?? SETTINGS_SECTIONS[1];
  const CurrentIcon = currentSection.icon;

  const otherContent: Record<Exclude<Section, "privacy">, ReactNode> = {
    account, security, notifications, language, messages, appearance, storage, devices,
  };

  return (
    <div className="settings-workspace mx-auto grid min-h-[max(590px,calc(100dvh-136px))] w-[min(100%,1460px)] grid-cols-[minmax(215px,250px)_minmax(0,1fr)] items-stretch gap-3.5 settings-compact:grid-cols-[minmax(190px,215px)_minmax(0,1fr)] settings-compact:gap-2.5 settings-stacked:min-h-0 settings-stacked:grid-cols-1" aria-label={t("settings.title")}>
      <aside className="settings-workspace-menu box-border min-w-0 rounded-[1.0625rem] bg-card px-2.5 pt-5.75 pb-5 settings-compact:px-2 settings-stacked:py-3.75">
        <h2 className="mx-2 mt-0 mb-5.5 text-ui-subtitle font-extrabold text-foreground settings-stacked:mb-2.5">{t("settings.title")}</h2>
        <nav className="flex flex-col gap-2 text-ui-caption settings-stacked:flex-row settings-stacked:gap-1 settings-stacked:overflow-x-auto" aria-label={t("settings.categories")}>
          {SETTINGS_SECTIONS.map(({ id, label, icon: Icon }) => (
            <button
              type="button"
              key={id}
              className={cn("box-border flex min-h-11.5 w-full items-center gap-3.25 border-0 px-3.5 py-2.75 text-left settings-stacked:min-h-10.5 settings-stacked:w-auto settings-stacked:shrink-0 settings-stacked:px-2.5",
                selected === id ? "bg-secondary text-primary" : "bg-transparent text-muted-foreground hover:bg-surface-page hover:text-primary")}
              aria-current={selected === id ? "page" : undefined}
              onClick={() => navigate(id === "privacy" ? "/settings" : `/settings/${id}`)}
            >
              <Icon size={18} strokeWidth={1.8} className="shrink-0" aria-hidden="true" />
              <span className={selected === id ? "font-[750]" : "font-[570]"}>{t(label)}</span>
            </button>
          ))}
        </nav>
      </aside>

      <section className="settings-workspace-panel box-border min-w-0 rounded-[1.0625rem] bg-card flex flex-col px-5.5 pt-5 pb-5.5 settings-compact:px-4 settings-stacked:min-h-145" aria-labelledby="settings-workspace-title">
        <header className="flex items-start gap-3.5 border-b border-border-subtle px-0.5 pb-4.25">
          <CurrentIcon size={21} strokeWidth={1.9} className="mt-0.75 shrink-0 text-primary" aria-hidden="true" />
          <div>
            <h2 id="settings-workspace-title" className="m-0 text-[1.1875rem] font-[820] leading-[1.3] tracking-[-0.35px]">{t(currentSection.label)}</h2>
            <p className="mx-0 mt-1.75 mb-0 text-[0.6875rem] leading-[1.6] text-muted-foreground/80">{t(currentSection.subtitle)}</p>
          </div>
        </header>

        {selected === "privacy" ? (
          <PrivacySettingsPanel privacy={privacy} privacyLoading={privacyLoading} privacyBusy={privacyBusy} privacyError={privacyError} onPrivacyRetry={onPrivacyRetry} onSavePrivacy={onSavePrivacy} />
        ) : (
          <div className="settings-workspace-content w-full py-5">{otherContent[selected]}</div>
        )}
      </section>
    </div>
  );
}