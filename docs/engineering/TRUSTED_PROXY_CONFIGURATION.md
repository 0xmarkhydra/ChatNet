# Auth trusted proxy configuration

Auth uses the socket peer address for rate limiting by default. It ignores `X-Real-IP` and ignores `X-Forwarded-For` from untrusted peers.

Set `AUTH_TRUSTED_PROXY_CIDRS` on the auth service to a comma-separated list of CIDRs belonging to the actual gateway and trusted ingress proxies. Use the narrowest ranges available. Confirm the network ranges with the deployment owner before setting them. Never trust public client networks or all addresses. Invalid CIDRs prevent startup.

Auth walks `X-Forwarded-For` from right to left, stopping at the first untrusted address. Trusted proxies must append the observed peer address. The gateway's reverse proxy appends its socket peer. If ingress proxies do not append the observed peer, do not trust those proxies for client identification.

Without configuration, requests behind the gateway share its rate limit bucket. Verify client isolation and spoofed-header rejection in the deployment environment before release.
