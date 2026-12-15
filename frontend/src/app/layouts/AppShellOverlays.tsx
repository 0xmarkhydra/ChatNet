import { lazy, Suspense, type ComponentProps } from "react";
import GroupCreator from "../../features/chat/components/GroupCreator";
import AppShellUploadProgress from "./AppShellUploadProgress";

const ProfileQr = lazy(() => import("../../features/profile/components/ProfileQr"));

type Props = {
  qr: ComponentProps<typeof ProfileQr> | null;
  upload: ComponentProps<typeof AppShellUploadProgress>;
  group: ComponentProps<typeof GroupCreator> | null;
};

/** Keep shell-level dialogs mounted independently of the active page. */
export default function AppShellOverlays({ qr, upload, group }: Props) {
  return (
    <>
      {qr && (
        <Suspense fallback={null}>
          <ProfileQr {...qr} />
        </Suspense>
      )}
      <AppShellUploadProgress {...upload} />
      {group && <GroupCreator {...group} />}
    </>
  );
}