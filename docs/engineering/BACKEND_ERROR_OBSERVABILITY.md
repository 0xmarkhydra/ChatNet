# Backend error observability

## Verified mappings

The table records representative handlers. Individual endpoints can have additional mappings.

| HTTP status | Meaning | Source |
| --- | --- | --- |
| 400 | Invalid request body or verification token | `backend/cmd/auth/main.go:157`, `:296` |
| 401 | Invalid credentials or verification code | `backend/cmd/auth/main.go:430`, `:322` |
| 403 | Invalid device ownership proof | `backend/cmd/auth/e2ee_devices.go:128` |
| 404 | User not found | `backend/cmd/auth/main.go:465` |
| 409 | Existing account | `backend/cmd/auth/main.go:231` |
| 429 | Too many attempts | `backend/cmd/auth/main.go:479` |
| 500 | Account verification cannot complete | `backend/cmd/auth/main.go:342` |
| 502 | Email provider or gateway upstream unavailable | `backend/cmd/auth/main.go:273`, `backend/cmd/gateway/main.go:135` |
| 503 | Verification or rate limiter unavailable | `backend/cmd/auth/main.go:309`, `:475` |

`httpx.Error` preserves the existing JSON envelope with an `error` string. Do not include provider response bodies, credentials, signed URLs, or raw transport errors in public errors or logs.

## Correlation

The gateway accepts a 32-character hexadecimal `X-Request-ID` or generates one. It forwards the ID to the upstream and returns it to the client. The ID is available through CORS. Gateway logs include the ID and status for upstream 5xx responses and the ID for connection failures. The ID is untrusted correlation data and must not be used for authorization.

Service-specific logs do not yet consistently include the request ID. Requests sent directly to a service bypass gateway correlation. Attachment inspection currently maps storage errors to the existing validation response. This can obscure a storage outage.

## Verification

Run `go test ./...` from `backend/`. Gateway tests cover forwarding, response headers, and safe failure logs. Mailer and attachment tests cover redaction of provider and storage errors.
