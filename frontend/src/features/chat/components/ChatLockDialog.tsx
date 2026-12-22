import { useState, type FormEvent } from "react";
import { Lock } from "lucide-react";
import { useUiTranslation } from "../../../shared/i18n/locale";

export type ChatLockDialogProps = {
  open: boolean;
  mode: "setup" | "unlock";
  error?: string;
  busy?: boolean;
  onSubmit: (payload: { pin: string; password?: string }) => void | Promise<void>;
  onClose: () => void;
};

export default function ChatLockDialog({
  open,
  mode,
  error = "",
  busy = false,
  onSubmit,
  onClose,
}: ChatLockDialogProps) {
  const t = useUiTranslation();
  const [pin, setPin] = useState("");
  const [password, setPassword] = useState("");

  if (!open) return null;

  const isSetup = mode === "setup";
  const pinValid = /^[0-9]{6}$/.test(pin);
  const canSubmit = pinValid && !busy && (!isSetup || password.length > 0);

  const handleSubmit = (event: FormEvent) => {
    event.preventDefault();
    if (!canSubmit) return;
    void onSubmit({ pin, password: isSetup ? password : undefined });
  };

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-labelledby="chat-lock-dialog-title"
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-ui-4"
    >
      <form
        onSubmit={handleSubmit}
        className="w-full max-w-sm rounded-ui-lg border border-border bg-card p-ui-5 text-foreground shadow-ui-overlay"
      >
        <div className="mb-ui-3 flex items-center gap-ui-2">
          <span className="inline-flex size-control-md items-center justify-center rounded-ui-md bg-muted text-primary">
            <Lock className="size-icon-md" aria-hidden="true" />
          </span>
          <div>
            <h2
              id="chat-lock-dialog-title"
              className="text-ui-subtitle font-bold leading-tight text-foreground"
            >
              {t(isSetup ? "chat.lock.setupTitle" : "chat.lock.unlockTitle")}
            </h2>
            <p className="text-ui-caption text-muted-foreground">
              {t("chat.lock.subtitle")}
            </p>
          </div>
        </div>

        <label className="block text-ui-label font-medium text-foreground">
          {t("chat.lock.pinLabel")}
          <input
            type="password"
            inputMode="numeric"
            maxLength={6}
            autoComplete="one-time-code"
            value={pin}
            onChange={(e) => setPin(e.target.value.replace(/\D/g, "").slice(0, 6))}
            className="mt-1 h-control-touch w-full rounded-ui-md border border-border bg-surface-input px-ui-3 text-ui-body tracking-widest text-foreground focus-visible:outline-2 focus-visible:outline-primary"
          />
        </label>

        {isSetup && (
          <label className="mt-ui-3 block text-ui-label font-medium text-foreground">
            {t("chat.lock.passwordLabel")}
            <input
              type="password"
              autoComplete="current-password"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              className="mt-1 h-control-touch w-full rounded-ui-md border border-border bg-surface-input px-ui-3 text-ui-body text-foreground focus-visible:outline-2 focus-visible:outline-primary"
            />
          </label>
        )}

        {error && (
          <p role="alert" className="mt-ui-2 text-ui-caption font-medium text-destructive">
            {error}
          </p>
        )}

        <div className="mt-ui-4 flex items-center justify-end gap-ui-2">
          <button
            type="button"
            onClick={onClose}
            className="h-control-touch rounded-ui-md border border-border bg-card px-ui-4 text-ui-label font-semibold text-foreground"
          >
            {t("chat.lock.cancel")}
          </button>
          <button
            type="submit"
            disabled={!canSubmit}
            className="h-control-touch rounded-ui-md bg-primary px-ui-4 text-ui-label font-semibold text-primary-foreground disabled:opacity-50"
          >
            {t(isSetup ? "chat.lock.save" : "chat.lock.unlock")}
          </button>
        </div>
      </form>
    </div>
  );
}
