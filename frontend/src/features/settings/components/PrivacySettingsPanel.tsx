import { useUiTranslation } from '@/shared/i18n/locale'
import { useState } from "react";
import { Check, ChevronDown } from "lucide-react";
import { Button } from "@/shared/ui/button";
import type { UserPrivacy } from "../../profile";

type Props = {
  privacy: UserPrivacy | null;
  privacyLoading: boolean;
  privacyBusy: boolean;
  privacyError: string;
  onPrivacyRetry: () => void;
  onSavePrivacy: (next: UserPrivacy) => Promise<void>;
};

const privacyKeys = [
  "searchableByUsername", "searchableByName", "searchableByEmail",
  "allowFriendRequests", "showOnlineStatus",
] as const;

export default function PrivacySettingsPanel({ privacy, privacyLoading, privacyBusy, privacyError, onPrivacyRetry, onSavePrivacy }: Props) {
  const trUi = useUiTranslation()

  const [draft, setDraft] = useState<UserPrivacy | null>(privacy);
  const [previousPrivacy, setPreviousPrivacy] = useState(privacy);

  // Reset edits immediately when the server-provided privacy value changes,
  // without an effect that briefly displays a stale draft.
  if (previousPrivacy !== privacy) {
    setPreviousPrivacy(privacy);
    setDraft(privacy);
  }

  const changed = Boolean(
    privacy && draft && privacyKeys.some((key) => privacy[key] !== draft[key]),
  );
  const setPrivacyField = (key: keyof UserPrivacy, enabled: boolean) => {
    setDraft((previous) => previous ? { ...previous, [key]: enabled } : previous);
  };

  const audienceRow = (label: string, key: keyof UserPrivacy) => (
    <label className="box-border flex min-h-11.75 w-full items-center justify-between gap-3.5 rounded-[0.6875rem] bg-surface-input px-3.5 py-2.25 text-[0.6875rem] font-[590] text-foreground" key={key}>
      <span>{label}</span>
      <span className="inline-flex min-w-23.75 flex-[0_1_auto] items-center justify-end gap-2 text-muted-foreground">
        <select
          className="box-border max-w-30 cursor-pointer appearance-none border-0 bg-transparent px-0.5 py-1.25 text-right text-primary outline-offset-3 disabled:cursor-not-allowed disabled:opacity-55"
          value={draft?.[key] ? "everyone" : "private"}
          disabled={!draft || privacyBusy}
          onChange={(event) => setPrivacyField(key, event.target.value === "everyone")}
          aria-label={label}
        >
          <option value="everyone">{trUi("common.everyone")}</option>
          <option value="private">{trUi("profile.onlyMe")}</option>
        </select>
        <ChevronDown size={17} aria-hidden="true" />
      </span>
    </label>
  );

  const toggleRow = (label: string, key: keyof UserPrivacy, onText = trUi('common.on')) => (
    <div className="flex min-h-10.75 items-center justify-between gap-4 px-1.5 py-0.75 text-[0.6875rem] font-[550] text-foreground" key={key}>
      <span>{label}</span>
      <div className="inline-flex shrink-0 items-center gap-3.5">
        <small className="min-w-20.5 text-right text-ui-micro text-muted-foreground/80">{draft?.[key] ? onText : trUi("common.off")}</small>
        <button
          type="button"
          role="switch"
          aria-checked={Boolean(draft?.[key])}
          aria-label={label}
          className={"switch-button shrink-0" + (draft?.[key] ? " on" : "")}
          disabled={!draft || privacyBusy}
          onClick={() => setPrivacyField(key, !draft?.[key])}
        ><span /></button>
      </div>
    </div>
  );

  return (
          <div className="flex min-w-0 flex-auto flex-col">
            <section className="pt-4.5 pb-6" aria-labelledby="settings-workspace-profile-heading">
              <h3 id="settings-workspace-profile-heading" className="mx-0 mt-0 mb-4.5 text-ui-body font-[780] text-foreground">{trUi('settings.profileVisibility')}</h3>
              <p className="mx-0 -mt-2.5 mb-3.5 text-[0.6875rem] text-muted-foreground/80">
                {trUi('settings.audienceHint')}
              </p>
              <div className="grid gap-2.25">
                <div className="box-border flex min-h-11.75 w-full items-center justify-between gap-3.5 rounded-[0.6875rem] bg-surface-input px-3.5 py-2.25 text-[0.6875rem] font-[590] text-foreground">
                  <span>{trUi('settings.postAudience')}</span><span className="text-right font-[480] text-muted-foreground">{trUi('settings.perPost')}</span>
                </div>
                <div className="box-border flex min-h-11.75 w-full items-center justify-between gap-3.5 rounded-[0.6875rem] bg-surface-input px-3.5 py-2.25 text-[0.6875rem] font-[590] text-foreground">
                  <span>{trUi('settings.storyAudience')}</span><span className="text-right font-[480] text-muted-foreground">{trUi('settings.perStory')}</span>
                </div>
                {audienceRow(trUi('settings.accountSearch'), "searchableByUsername")}
                {audienceRow(trUi('settings.nameSearch'), "searchableByName")}
              </div>
            </section>
            <section className="border-t border-border-subtle pt-5 pb-6" aria-labelledby="settings-workspace-connections-heading">
              <h3 id="settings-workspace-connections-heading" className="mx-0 mt-0 mb-4.5 text-ui-body font-[780] text-foreground">{trUi('settings.connections')}</h3>
              <div className="grid gap-1.5">
                {toggleRow(trUi('settings.allowRequests'), "allowFriendRequests", trUi('settings.fromEveryone'))}
                {toggleRow(trUi('settings.emailSearch'), "searchableByEmail")}
                {toggleRow(trUi('settings.onlineStatus'), "showOnlineStatus")}
              </div>
            </section>

            {privacyError && (
              <div role="alert" className="flex items-center gap-2.5 rounded-[0.625rem] bg-danger/5 px-3 py-2.5 text-ui-caption text-danger">
                <span>{privacyError === 'Lưu thất bại. Cài đặt trước đó vẫn được giữ.' ? trUi('settings.saveFailed') : privacyError}</span>
                <button type="button" className="ml-auto border-0 bg-transparent text-inherit" onClick={onPrivacyRetry}><span className="font-bold">{trUi("common.retry")}</span></button>
              </div>
            )}
            <div className="mt-auto flex items-center justify-end gap-2.5 border-t border-border-subtle px-3 pt-4 pb-3 text-[0.6875rem]">
              <span className="mr-auto text-muted-foreground/80" aria-live="polite">{changed ? trUi('settings.unsavedChanges') : trUi('settings.savedOnServer')}</span>
              <Button variant="secondary" size="sm" className="px-4.25 gap-1.75 text-primary" disabled={!changed || privacyBusy} onClick={() => setDraft(privacy)}><span className="font-bold">{trUi("common.cancel")}</span></Button>
              <Button
                size="sm"
                className="settings-workspace-save px-4.25 gap-1.75"
                disabled={!changed || privacyBusy || privacyLoading}
                onClick={() => { if (draft) void onSavePrivacy(draft); }}
              >
                <Check size={16} aria-hidden="true" /><span className="font-bold">{trUi("common.saveChanges")}</span></Button>
            </div>
          </div>
  );
}