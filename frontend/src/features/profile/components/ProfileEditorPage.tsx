import { useUiTranslation } from '@/shared/i18n/locale'
import { useEffect, useRef, type FormEvent } from 'react'
import { ArrowLeft, Camera, RotateCcw, Save } from 'lucide-react'
import UserAvatar from '../../../shared/ui/UserAvatar'
import { Button } from '../../../shared/ui/button'
import ProfileEditorPrivacyCard from './ProfileEditorPrivacyCard'
import ProfileEditorPreview from './ProfileEditorPreview'
import type { ProfileMediaState, ProfilePublicDetails, UserPrivacy } from '../types'
import ProfilePublicDetailsFields from './ProfilePublicDetailsFields'
import { profileEditorFieldClass, profileEditorInputClass, profileEditorLabelClass } from './profileEditorFieldStyles'

type Props = {
  profile: ProfileMediaState | null
  username: string
  displayName: string
  coverUrl?: string
  displayNameDraft: string
  setDisplayNameDraft: (value: string) => void
  usernameDraft: string
  setUsernameDraft: (value: string) => void
  bioDraft: string
  setBioDraft: (value: string) => void
  cityDraft: string
  setCityDraft: (value: string) => void
  publicDetailsDraft: ProfilePublicDetails
  setPublicDetailsDraft: (value: ProfilePublicDetails) => void
  profileSaving: boolean
  mediaBusy: boolean
  privacy: UserPrivacy | null
  privacyBusy: boolean
  privacyLoading: boolean
  privacyError: string
  retryPrivacy: () => void
  changePrivacy: (key: keyof UserPrivacy) => Promise<void>
  onSave: (event: FormEvent<HTMLFormElement>) => void
  onDiscard: () => void
  onChangeAvatar: (opener: HTMLButtonElement) => void
  onChangeCover: () => void
}


export default function ProfileEditorPage({
  profile, username, displayName, coverUrl,
  displayNameDraft, setDisplayNameDraft, usernameDraft, setUsernameDraft,
  bioDraft, setBioDraft, cityDraft, setCityDraft, publicDetailsDraft, setPublicDetailsDraft, profileSaving, mediaBusy,
  privacy, privacyBusy, privacyLoading, privacyError, retryPrivacy, changePrivacy,
  onSave, onDiscard, onChangeAvatar, onChangeCover,
}: Props) {
  const trUi = useUiTranslation()

  const heading = useRef<HTMLHeadingElement>(null)
  useEffect(() => { heading.current?.focus({ preventScroll: true }) }, [])

  const same = Boolean(profile) &&
    displayNameDraft.trim() === profile?.displayName &&
    usernameDraft.trim().toLowerCase() === profile?.username &&
    bioDraft.trim() === (profile?.bio ?? '') &&
    cityDraft.trim() === (profile?.city ?? '') &&
    publicDetailsDraft.workplace.trim() === (profile?.workplace ?? '') &&
    publicDetailsDraft.school.trim() === (profile?.school ?? '')
  const savingDisabled = !profile || profileSaving || same ||
    !displayNameDraft.trim() || !usernameDraft.trim() ||
    Array.from(bioDraft).length > 160 || Array.from(cityDraft).length > 100

  const cover = (preview: boolean) => (
    <div className={(preview ? 'profile-editor-cover profile-editor-preview-cover app-desktop:h-33.25 app-desktop:mt-4.5' : 'profile-editor-cover app-desktop:h-42.75') +
      ' app-desktop:relative app-desktop:w-full app-desktop:overflow-hidden app-desktop:rounded-ui-md app-desktop:bg-[url(/default-profile-cover.jpg)] app-desktop:bg-cover app-desktop:bg-position-[center_51%]'}>
      {profile?.coverSet && coverUrl && <img src={coverUrl} alt={preview ? '' : trUi("profile.currentCover")}
        onError={event => { event.currentTarget.hidden = true }} className="app-desktop:block app-desktop:size-full app-desktop:object-cover" />}
      {!preview && <Button variant="outline" className="profile-editor-cover-button app-desktop:absolute app-desktop:right-5.25 app-desktop:bottom-3.25 app-desktop:h-auto app-desktop:min-h-9 app-desktop:min-w-39.5 app-desktop:border-border-subtle app-desktop:px-3 app-desktop:text-primary app-desktop:shadow-[0_4px_14px_rgb(21_44_80/25%)]" onClick={onChangeCover} disabled={mediaBusy} aria-label={trUi("profile.coverChange")}>
        <span className="app-desktop:inline-flex app-desktop:items-center app-desktop:gap-1.75 app-desktop:text-ui-caption app-desktop:font-bold"><Camera size={17} aria-hidden="true" />{trUi("profile.coverChange")}</span></Button>}
    </div>
  )

  return (
    <div className="profile-editor-page app-desktop:box-border app-desktop:grid app-desktop:size-full app-desktop:min-h-0 app-desktop:grid-cols-[minmax(0,854fr)_minmax(300px,391fr)] app-desktop:content-start app-desktop:items-start app-desktop:gap-6 app-desktop:overflow-x-hidden app-desktop:overflow-y-auto app-desktop:bg-surface-page app-desktop:pt-6.25 app-desktop:pr-8.75 app-desktop:pb-7.5 app-desktop:pl-8 app-desktop:text-foreground profile-editor-stacked:flex profile-editor-stacked:flex-col profile-editor-stacked:items-stretch profile-editor-stacked:p-5" aria-label={trUi("profile.editProfile")}>
      <form className="profile-editor-form-card app-desktop:box-border app-desktop:min-w-0 app-desktop:rounded-ui-lg app-desktop:border app-desktop:border-border-subtle app-desktop:bg-card app-desktop:shadow-[0_3px_18px_rgba(30,51,96,0.035)] app-desktop:m-0 app-desktop:flex app-desktop:min-h-209 app-desktop:flex-col app-desktop:px-6.75 app-desktop:pt-5 app-desktop:pb-7 profile-editor-stacked:min-h-196.25 profile-editor-stacked:w-full profile-editor-stacked:flex-none" onSubmit={onSave}>
        <div className="profile-editor-form-heading app-desktop:flex app-desktop:min-h-[77px] app-desktop:items-start app-desktop:gap-[9px] app-desktop:[&>div]:min-w-0 app-desktop:[&>div]:flex-1">
          <button type="button" className="profile-editor-back app-desktop:hidden app-desktop:size-8.75 app-desktop:flex-none app-desktop:cursor-pointer app-desktop:place-items-center app-desktop:rounded-ui-md app-desktop:border-0 app-desktop:bg-secondary app-desktop:p-0 app-desktop:text-primary profile-editor-stacked:grid" onClick={onDiscard} aria-label={trUi("profile.backProfile")} title={trUi("profile.backProfile")}><ArrowLeft size={20} aria-hidden="true" /></button>
          <div>
            <h1 ref={heading} tabIndex={-1} className="app-desktop:m-0 app-desktop:text-[22px] app-desktop:font-[780] app-desktop:leading-[30px] app-desktop:tracking-[-.3px] app-desktop:text-[#192c4c]">{trUi("profile.basicInfo")}</h1>
            <p className="app-desktop:mt-[5px] app-desktop:text-[13px] app-desktop:leading-5 app-desktop:text-[#8492aa]">Chỉ thay đổi những thông tin bạn muốn người khác nhìn thấy.</p>
          </div>
        </div>

        <div className="profile-editor-cover-slot app-desktop:mt-[3px] app-desktop:shrink-0">{cover(false)}</div>
        <div className="profile-editor-avatar-ring app-desktop:relative app-desktop:z-(--soco-z-raised) app-desktop:-mt-10.75 app-desktop:ml-4 app-desktop:size-28.75 app-desktop:flex-none app-desktop:rounded-full app-desktop:bg-card app-desktop:p-1.5">
          <UserAvatar username={username} name={displayName} className="profile-editor-avatar app-desktop:size-25.75 app-desktop:rounded-full app-desktop:text-[1.75rem]" online />
          <button type="button" className="profile-editor-avatar-button app-desktop:absolute app-desktop:-right-1.5 app-desktop:-bottom-0.5 app-desktop:z-2 app-desktop:grid app-desktop:size-8.25 app-desktop:cursor-pointer app-desktop:place-items-center app-desktop:rounded-full app-desktop:border-3 app-desktop:border-card app-desktop:bg-primary app-desktop:p-0 app-desktop:text-card" disabled={mediaBusy} onClick={event => onChangeAvatar(event.currentTarget)}
            aria-label={trUi("profile.avatarChange")} title={trUi("profile.avatarChange")}><Camera size={17} aria-hidden="true" /></button>
        </div>

        <div className="profile-editor-fields app-desktop:mt-[27px] app-desktop:mb-[30px] app-desktop:mr-[6px] app-desktop:ml-[14px] app-desktop:grid app-desktop:gap-[15px] app-desktop:max-[1000px]:mx-0">
          <label className={profileEditorFieldClass}>
            <span className={profileEditorLabelClass}>{trUi("profile.displayName")}</span>
            <input className={profileEditorInputClass} autoComplete="name" type="text" name="displayName" required maxLength={100} disabled={profileSaving}
              value={displayNameDraft} onChange={event => setDisplayNameDraft(event.target.value)}
              placeholder={trUi("common.ui.displayNamePlaceholder")} />
          </label>
          <label className={profileEditorFieldClass}>
            <span className={profileEditorLabelClass}>{trUi("profile.username")}</span>
            <input className={profileEditorInputClass} autoComplete="username" type="text" name="username" required minLength={3} maxLength={32}
              autoCapitalize="none" autoCorrect="off" spellCheck={false} disabled={profileSaving}
              value={usernameDraft} onChange={event => setUsernameDraft(event.target.value.toLowerCase())}
              placeholder={trUi("common.ui.uniqueUsername")} />
          </label>
          <label className={profileEditorFieldClass}>
            <span className={profileEditorLabelClass}>{trUi("profile.bio")}</span>
            <input className={profileEditorInputClass} type="text" name="bio" maxLength={160} disabled={profileSaving} value={bioDraft}
              onChange={event => setBioDraft(event.target.value)} placeholder={trUi("common.ui.aboutYou")} />
          </label>
          <label className={profileEditorFieldClass}>
            <span className={profileEditorLabelClass}>{trUi("profile.city")}</span>
            <input className={profileEditorInputClass} type="text" name="city" maxLength={100} disabled={profileSaving} value={cityDraft}
              onChange={event => setCityDraft(event.target.value)} placeholder={trUi("common.ui.cityShare")} />
          </label>
          <ProfilePublicDetailsFields value={publicDetailsDraft} onChange={setPublicDetailsDraft}
            fieldClass={profileEditorFieldClass} labelClass={profileEditorLabelClass} inputClass={profileEditorInputClass} disabled={profileSaving} />
        </div>
        <footer className="profile-editor-form-footer app-desktop:mt-auto app-desktop:flex app-desktop:min-h-[67px] app-desktop:flex-wrap app-desktop:items-end app-desktop:justify-end app-desktop:gap-[13px] app-desktop:border-t app-desktop:border-border-subtle app-desktop:pt-[21px] app-desktop:pr-[7px]">
          <span className="profile-editor-save-hint app-desktop:mr-auto app-desktop:max-w-[260px] app-desktop:flex-[1_1_150px] app-desktop:self-center app-desktop:text-[11px] app-desktop:leading-[1.4] app-desktop:text-[#8291aa] app-desktop:max-[1000px]:max-w-none app-desktop:max-[1000px]:basis-full">Ảnh và quyền hiển thị được cập nhật ngay sau khi thay đổi.</span>
          <Button variant="secondary" className="profile-editor-discard app-desktop:h-10.75 app-desktop:min-w-38.5 app-desktop:px-3.5 app-desktop:text-primary app-desktop:hover:enabled:bg-primary/10" onClick={onDiscard} disabled={profileSaving}>
            <span className="app-desktop:inline-flex app-desktop:items-center app-desktop:gap-2 app-desktop:text-ui-label app-desktop:font-bold"><RotateCcw size={17} aria-hidden="true" /> Hủy thay đổi</span>
          </Button>
          <Button type="submit" className="profile-editor-submit app-desktop:h-10.75 app-desktop:min-w-43 app-desktop:px-3.5 app-desktop:hover:bg-primary app-desktop:hover:enabled:brightness-90" disabled={savingDisabled}>
            <span className="app-desktop:inline-flex app-desktop:items-center app-desktop:gap-2 app-desktop:text-ui-label app-desktop:font-bold"><Save size={17} aria-hidden="true" /> Lưu hồ sơ</span>
          </Button>
        </footer>
      </form>

      <aside className="profile-editor-side app-desktop:grid app-desktop:min-w-0 app-desktop:content-start app-desktop:gap-6 app-desktop:max-[1380px]:w-full app-desktop:max-[1380px]:shrink-0 app-desktop:max-[1380px]:grid-cols-2 app-desktop:max-[1380px]:gap-[15px] app-desktop:max-[1000px]:grid-cols-1" aria-label={trUi("common.ui.profilePreviewVisibility")}>
        <ProfileEditorPreview profile={profile} cover={cover(true)} username={username} displayName={displayName} displayNameDraft={displayNameDraft} usernameDraft={usernameDraft} bioDraft={bioDraft} cityDraft={cityDraft} />

        <ProfileEditorPrivacyCard privacy={privacy} privacyBusy={privacyBusy} privacyError={privacyError} retryPrivacy={retryPrivacy} changePrivacy={changePrivacy} />
      </aside>
    </div>
  )
}