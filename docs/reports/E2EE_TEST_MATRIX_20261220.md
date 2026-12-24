# Ma trận kiểm thử E2EE (SOCCO-250)

Đối chiếu ngày 20/12/2026 trên refactor/solid (efbeaae6). Mục tiêu: biết phần nào của pilot MLS/E2EE đã có test, test nằm ở đâu, và phần nào chưa có. Ranh giới pilot theo `docs/06-security/E2EE_MLS_STATUS.md`: pilot chat trực tiếp, tự chọn, tắt mặc định, chỉ trên Web. Tài liệu này không nâng E2EE thành tính năng đã hoàn thiện.

Ký hiệu: **Có** là có test tự động và đang pass. **Thiếu** là chưa có test. **N/A** là nền tảng đó chưa có tính năng.

## Ma trận

| # | Tình huống | Backend | Web | Flutter | Desktop |
|---|---|---|---|---|---|
| 1 | Tính năng tắt mặc định, route trả lỗi khi chưa bật | Có: `TestE2EEFeatureDisabledByDefault`, `TestMLSRelayEndpointsDisabledByDefault`, `TestE2EERevocationFeatureDisabled`, `TestE2EEClaimValidationAndFeatureFlag` | Có: `E2EEPilotGate.test.tsx` | N/A | N/A |
| 2 | Đăng ký thiết bị có chứng minh khóa, từ chối dữ liệu sai | Có: `TestE2EERegistrationProof`, `TestE2EERegistrationRejectsInvalidFields` | Thiếu | N/A | N/A |
| 3 | Danh bạ thiết bị theo tài khoản | Có: `TestE2EEDeviceDirectoryIntegration` | Thiếu | N/A | N/A |
| 4 | KeyPackage: kiểm tra chứng minh, nhận và trao đổi | Có: `TestE2EEKeyPackageProofAndValidation`, `TestE2EEKeyPackageExchangeIntegration` | Thiếu | N/A | N/A |
| 5 | Thu hồi thiết bị gắn với phiên và chủ tài khoản | Có: `TestE2EERevocationProofBoundToDeviceSessionAndOwner` | Thiếu | N/A | N/A |
| 6 | Chuyển tiếp bản ghi MLS giữa 3 tài khoản | Có: `TestMLSRelayThreeAccountsIntegration`, `TestMLSTransportProofAndValidation` | Thiếu | N/A | N/A |
| 7 | Không bao giờ gửi bản rõ vào phòng đã mã hóa | N/A | Có: `useMessageSender.test.ts`, `useOutboxDelivery.test.ts`, `sendSharedPostLink.test.ts` | Có một phần: trả lời story kiểm tra trạng thái mã hóa trước khi lưu (`story_reply_reference_test.dart`, `story_reply_expiry_integration_test.dart`) | N/A |
| 8 | Không rõ trạng thái mã hóa thì không gửi | N/A | Có: "fails closed if encryption status is unknown" | Có một phần, như mục 7 | N/A |
| 9 | Đổi tài khoản giữa lúc kiểm tra mã hóa | N/A | Có: "ignores stale encryption approval after A → B → A" | Thiếu | N/A |
| 10 | Mã hóa tệp đính kèm: từ chối bản bị sửa, cắt, khóa lạ; mỗi tệp một khóa | N/A | Có: `attachmentCrypto.test.ts` | N/A | N/A |
| 11 | Gọi điện: chỉ nhận khóa P-256, giới hạn envelope, mã thế hệ khóa | Có: `TestE2EEPublicKeyValidationOnlyAcceptsP256`, `TestEncryptedEnvelopeBounds`, `TestKeyGenerationIdentifierIsConstrained` | Thiếu | N/A | N/A |
| 12 | Chỉ người đã vào cuộc gọi mới nhận khóa media | Thiếu test riêng; mã `joinedCallUserIDs` chỉ lấy người đã vào và chưa rời | Thiếu | N/A | N/A |
| 13 | Nhóm: đổi thành viên và đổi khóa (rekey) | Thiếu | Thiếu | N/A | N/A |
| 14 | Nhiều thiết bị trên một tài khoản | Thiếu | Thiếu | N/A | N/A |
| 15 | KeyPackage hết hạn và bổ sung | Thiếu | Thiếu | N/A | N/A |
| 16 | Khôi phục tài khoản hoặc mất thiết bị | Thiếu | Thiếu | N/A | N/A |
| 17 | Client lẫn nhau (có và không có E2EE) và chống hạ cấp | Thiếu | Thiếu | Thiếu | Thiếu |
| 18 | Hiển thị cho người dùng biết hội thoại có mã hóa hay không | N/A | Có: banner trong `E2EEPilotGate` | Có nhãn trong `chat_information_sheet.dart`, chưa có test | Thiếu |

## Việc cần làm tiếp

1. Mục 13–16 là các khoảng trống mà tài liệu trạng thái đã ghi. Cần viết thành kịch bản test trước khi mở pilot rộng hơn.
2. Mục 17 cần quyết định sản phẩm: client cũ hay Flutter gặp phòng đã mã hóa thì hiện gì và được làm gì. Đây là quyết định của chủ dự án.
3. Mục 12 nên có test riêng: người đã rời hoặc từ chối cuộc gọi không được nhận khóa mới.
4. Flutter chưa có E2EE cho chat. Bảng này không coi đó là lỗi, vì pilot chỉ trên Web.
5. Cần một đợt review mật mã độc lập (thuộc tính 8 trong tài liệu trạng thái) trước khi bật mặc định.

Các test backend ở trên chạy trong `node scripts/ci/go-integration.mjs`, test Web chạy trong `vitest run`. Cả hai đều pass ở lần chạy ngày 20/12.
