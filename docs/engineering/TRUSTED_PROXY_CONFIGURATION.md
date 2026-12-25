# Auth trusted proxy configuration

When `AUTH_TRUSTED_PROXY_CIDRS` is set, Auth uses the socket peer address unless the peer is trusted. It ignores `X-Real-IP` and ignores `X-Forwarded-For` from untrusted peers.

Set `AUTH_TRUSTED_PROXY_CIDRS` on the auth service to a comma-separated list of CIDRs belonging to the actual gateway and trusted ingress proxies. Use the narrowest ranges available. Confirm the network ranges with the deployment owner before setting them. Never trust public client networks or all addresses. Invalid CIDRs prevent startup.

Auth walks `X-Forwarded-For` from right to left, stopping at the first untrusted address. Trusted proxies must append the observed peer address. The gateway's reverse proxy appends its socket peer. If ingress proxies do not append the observed peer, do not trust those proxies for client identification.

## Temporary fallback without configuration

When `AUTH_TRUSTED_PROXY_CIDRS` is empty and the peer has a loopback or private address, Auth uses the first address in `X-Forwarded-For`. This keeps users behind the gateway in separate rate limit buckets, as in the earlier release. A client can forge that first address and avoid the per-IP limits; per-account limits still apply.

Backend follow-up before removing the fallback:

- [ ] Confirm which proxies sit in front of Auth (Cloudflare, the Railway edge, the Web nginx and the gateway) and what each one appends to `X-Forwarded-For`.
- [ ] Set `AUTH_TRUSTED_PROXY_CIDRS` in production, then remove the fallback from `backend/cmd/auth/client_ip.go`.
- [ ] Set `CHATNET_TOTP_ENCRYPTION_KEY` (base64 of 32 random bytes) and keep it fixed. Two-factor authentication stays unavailable until then.
- [ ] Chat lock PINs use `JWT_SECRET` while `CHAT_LOCK_PEPPER` is unset. Before rotating `JWT_SECRET`, set `CHAT_LOCK_PEPPER` to its current value; any other value makes existing PINs invalid.
- [ ] Take a production database backup, restore it to a separate database and run the migrations there.

Verify client isolation and spoofed-header rejection in the deployment environment before release.
