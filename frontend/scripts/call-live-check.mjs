import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
const root = new URL('../', import.meta.url)
const read = (file) => readFileSync(new URL(file, root), 'utf8')
const ui = [
  read('src/features/calls/components/CallManager.tsx'),
  read('src/features/calls/components/SecureCallRoom.tsx'),
  read('src/features/calls/hooks/useCallMediaControls.ts'),
  read('src/features/calls/hooks/useCallVoiceConsent.ts'),
  read('src/features/calls/hooks/useCallRemoteConsent.ts'),
  read('src/features/calls/hooks/useCallInterpreterSessions.ts'),
  read('src/features/calls/hooks/useCallRoomLifecycle.ts'),
  read('src/features/calls/components/CallRoomControls.tsx'),
  read('src/features/calls/components/CallRoomNotices.tsx'),
].join('\n')
const voiceConsent = read('src/features/calls/hooks/useCallVoiceConsent.ts')
const remoteConsent = read('src/features/calls/hooks/useCallRemoteConsent.ts')
const interpreterSessions = read('src/features/calls/hooks/useCallInterpreterSessions.ts')
const keySync = read('src/features/calls/lib/callE2EEKeySync.ts')
const lifecycle = read('src/features/calls/hooks/useCallRoomLifecycle.ts')
const transport = read('src/features/calls/lib/callMediaInterpreter.ts')
const backend = read('../backend/cmd/call/translation.go')
const callRoutes = read('../backend/cmd/call/main.go')
const callKeyRoutes = read('../backend/cmd/call/call_e2ee.go')
const groupRoutes = read('../backend/cmd/chat/groups.go')
const revocations = read('../backend/cmd/call/revocations.go')
const secrets = ['GEMINI_API_KEY', 'generativelanguage.googleapis.com', 'auth_tokens', 'BidiGenerateContent', 'liveConnectConstraints', 'gemini-3.5-live']
for (const source of [ui, transport]) {
  for (const secret of secrets) assert.equal(source.includes(secret), false, 'client must not have provider detail: ' + secret)
}
assert.equal(ui.includes('type="checkbox"'), false, 'translation must not require checkboxes')
const controls = read('src/features/calls/components/CallRoomControls.tsx')
assert.ok(controls.includes('onClick={toggleTranslation}') &&
  controls.includes('aria-pressed={translationOn}') &&
  controls.includes('trUi("chat.aiTranslation")'), 'call translation toggle must exist')
for (const locale of ['vi', 'en', 'ja', 'ko', 'zh']) {
  assert.match(read(`src/shared/i18n/locales/${locale}/chat.ts`), /"chat\.aiTranslation"\s*:\s*"[^"\n]+"/, `call translation label must exist in ${locale}`)
}
assert.ok(transport.includes('/translation-session') && transport.includes('/translation-stream'))
assert.ok(backend.includes('GEMINI_API_KEY') && backend.includes('connectGeminiLive'))
assert.ok(backend.includes('GetDel('), 'one-time tickets must be consumed once')
assert.ok(ui.includes('/translation-consent') && ui.includes('updateVoiceConsent('), 'speaker consent must persist through authenticated API')
assert.ok(callRoutes.includes('POST /api/calls/{id}/translation-consent') &&
  callRoutes.includes('GET /api/calls/{id}/translation-consent'), 'authenticated consent routes must be registered')
assert.ok(callKeyRoutes.includes('joinedCallParticipant(') &&
  callKeyRoutes.includes('joinedCallUserIDs('), 'E2EE key access must require joined call membership')
assert.ok(groupRoutes.includes("VALUES('member_removed',$1,$2,$3)") &&
  revocations.includes('case "member_removed":') &&
  revocations.includes('revokeCallParticipant(ctx, call.callSession, job.TargetUserID)') &&
  revocations.includes('removeLiveKitParticipantAndRevoke(') &&
  revocations.includes('protowire.AppendTag') &&
  revocations.includes('protowire.AppendVarint') &&
  revocations.includes('callRevocationTokenWindow'),
  'group departure must enqueue durable LiveKit revocation')
assert.ok(ui.includes("phase !== 'connected'") &&
  ui.includes('[room, phase, translationOn,'), 'AI media streaming must stop on LiveKit reconnect/disconnect')
assert.ok(backend.includes('callTranslationConsentAllowed(') && backend.includes('speaker has not consented to AI translation'), 'Gemini tickets require server-verified speaker consent')
assert.ok(backend.includes('consentErr != nil || !consented'), 'AI streams must terminate after consent is revoked')
// Static lifetime/permission regression guards; these do not prove actual media delivery.
assert.ok(ui.includes('let disposed = false') && !ui.includes('disposed.current = false'), 'StrictMode setup cancellation must be effect-local')
assert.ok(keySync.includes('isDisposed() || syncingHost') && keySync.includes('isDisposed() || syncingParticipant') &&
  lifecycle.includes('window.clearInterval(hostSyncTimer)') && lifecycle.includes('window.clearInterval(participantSyncTimer)'),
  'key sync must be bounded and stop after cleanup')
assert.ok(keySync.includes('hostWrappedKeys.get(record.userId) === fingerprint') &&
  keySync.includes('hostWrappedKeys.set(record.userId, fingerprint)'),
  'host must not resend an unchanged wrapped media key')
assert.ok(keySync.includes('envelope.generation === getLastEnvelopeGeneration()') &&
  keySync.includes('setLastEnvelopeGeneration(envelope.generation)'),
  'participant must ignore a previously applied E2EE key generation')
assert.ok(lifecycle.includes('hostSyncTimer = window.setInterval(') &&
  lifecycle.includes('participantSyncTimer = window.setInterval(') &&
  lifecycle.includes('1800'), 'E2EE polling cadence must remain unchanged')
for (const [start, end] of [['async function toggleMic()', 'async function toggleCamera()'], ['async function toggleCamera()', 'async function toggleScreen()']]) {
  const handler = ui.slice(ui.indexOf(start), ui.indexOf(end))
  assert.ok(handler.includes("if (next && room.state !== 'connected') return"), 'mute/camera off must still work while reconnecting')
  assert.ok(handler.includes('if (next) await requireDesktopMedia('), 'capture enable requires explicit native permission')
}
assert.ok(ui.includes('isDesktopBuild ? { audio: false } : undefined'), 'Desktop screen capture must not implicitly include system audio')
assert.ok(voiceConsent.includes('revisionAtLoad === consentRevision.current') &&
  voiceConsent.includes('consentUpdating.current'), 'late consent reads must not overwrite newer grants or revocations')
assert.ok(voiceConsent.includes('if (!allowed) setAllowMyVoice(false)') &&
  voiceConsent.includes('setMicrophoneEnabled(false)'), 'failed AI consent revocation must fail closed by stopping microphone')
assert.ok(remoteConsent.includes('RoomEvent.ParticipantDisconnected, onLeft') &&
  remoteConsent.includes('delete next[participant.identity]'), 'departed participants must lose consent state')
assert.ok(interpreterSessions.includes("phase !== 'connected'") &&
  interpreterSessions.includes('session.stop()') &&
  interpreterSessions.includes('cancelled = true'), 'AI interpreters must stop during reconnect and unmount')
console.log('PASS: backend provider/consent boundaries, one-click UI, bounded media lifecycle and permission source guards (static, not live media)')
