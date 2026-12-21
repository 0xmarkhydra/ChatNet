import { useUiTranslation } from "../../../shared/i18n/locale";

export type TypingIndicatorProps = {
  names: string[];
};

export default function TypingIndicator({ names }: TypingIndicatorProps) {
  const t = useUiTranslation();
  if (!names.length) return null;

  const label =
    names.length === 1
      ? t("chat.typing.single", { name: names[0] })
      : t("chat.typing.multiple", { count: names.length });

  return (
    <div
      role="status"
      aria-live="polite"
      data-testid="chat-typing-indicator"
      className="flex items-center gap-ui-2 px-ui-3 py-ui-1 text-ui-caption text-muted-foreground"
    >
      <span
        aria-hidden="true"
        className="inline-flex items-center gap-1 rounded-full border border-border bg-card px-2 py-1"
      >
        <span className="h-1.5 w-1.5 rounded-full bg-muted-foreground animate-pulse motion-reduce:animate-none" />
        <span className="h-1.5 w-1.5 rounded-full bg-muted-foreground animate-pulse [animation-delay:150ms] motion-reduce:animate-none" />
        <span className="h-1.5 w-1.5 rounded-full bg-muted-foreground animate-pulse [animation-delay:300ms] motion-reduce:animate-none" />
      </span>
      <span className="truncate font-medium">{label}</span>
    </div>
  );
}
