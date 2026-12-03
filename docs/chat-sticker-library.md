# Chat sticker library

The web/desktop picker uses GIPHY directly for search/trending and provider GIF URLs, including provider-supplied single-frame GIF renditions for still stickers. No bundled sticker artwork or downloaded provider files are added to Git. Favorites and recent entries store provider IDs locally and resolve metadata on demand.

## Configuration

- Frontend build: `VITE_GIPHY_API_KEY` (existing Vite alias `API_KEY_GIPHY` is supported locally).
- Chat service runtime: `REMOVE_BG_API_KEY`. Set in the service environment or secret manager, not in the frontend bundle or repository.
- Restart chat service and rebuild/restart frontend after configuring the keys.
- Without keys, the UI shows a configuration/unavailable state; it does not substitute emoji.

## AI-created stickers

The authenticated `POST /api/chat/stickers/create` accepts a raw JPEG or PNG up to 8 MiB (maximum 25 MP). Chat service forwards the selected photo only after the user confirms AI background removal. remove.bg returns a cropped transparent PNG. ChatNet does not persist the source photo during creation; provider privacy/retention terms apply. Preview and saving are separate from sending.

Personal stickers are stored in IndexedDB per account on this device (limit 30); they can be removed or reused without another AI call. Sending a created sticker uses the existing chat attachment pipeline, not Git. No cross-device sync for personal stickers yet. Rate limits: 5 AI calls/account/hour, 100 globally/hour; provider quotas and costs may also apply.

Provider documentation: https://developers.giphy.com/docs/api/ and https://www.remove.bg/api.
