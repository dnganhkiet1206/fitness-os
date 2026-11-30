/**
 * Re-authentication before account deletion (SEC-06): the token must carry a strong sign-in
 * (password / OAuth / SSO) within the last 10 minutes; email links and token refresh do not count.
 *
 * Đăng nhập lại trước khi xoá tài khoản (Master Audit 28/11, SEC-06).
 *
 * ── lỗ nó bịt ──
 *
 * Một link đặt lại mật khẩu (email bị lộ, hộp thư dùng chung, link chuyển tiếp)
 * mở phiên đầy đủ ngay khi bấm, và trước đây phiên ấy xoá được tài khoản —
 * không hỏi lại gì. Một link là đủ để mất vĩnh viễn tài khoản và dữ liệu.
 *
 * ── luật ──
 *
 * Token phải có trong `amr` một lần đăng nhập MẠNH (mật khẩu, Apple/Google —
 * GoTrue ghi cả đường id-token lẫn OAuth là `oauth` —, hay SSO) diễn ra trong
 * `REAUTH_WINDOW_SECONDS` vừa qua. Link email (`recovery`, `magiclink`, `otp`,
 * `invite`, `email/signup`, `email_change`) không tính: đó chính là đường của
 * kẻ cầm link. `token_refresh` không tính: làm mới không chứng minh được ai
 * đang cầm máy.
 *
 * `amr` nằm trong token GoTrue đã ký và `requireUser` đã kiểm, nên đọc thẳng
 * được. Thiếu, sai dạng, hay giờ ở tương lai quá xa → coi như chưa đăng nhập
 * lại (đóng thì an toàn hơn mở).
 *
 * Production 28/11 (đọc `auth.mfa_amr_claims`): chỉ có `password` và `oauth`.
 */

export const REAUTH_WINDOW_SECONDS = 10 * 60;
/** Lệch đồng hồ cho phép giữa GoTrue và runtime của function. */
const CLOCK_SKEW_SECONDS = 60;

const STRONG = new Set(["password", "oauth", "sso/saml"]);

export function recentStrongSignIn(
  claims: Record<string, unknown>,
  nowSeconds: number,
  windowSeconds = REAUTH_WINDOW_SECONDS,
): boolean {
  const amr = claims.amr;
  if (!Array.isArray(amr)) return false;
  return amr.some((entry) => {
    if (!entry || typeof entry !== "object") return false;
    const { method, timestamp } = entry as { method?: unknown; timestamp?: unknown };
    if (typeof method !== "string" || !STRONG.has(method)) return false;
    if (typeof timestamp !== "number" || !Number.isFinite(timestamp)) return false;
    const age = nowSeconds - timestamp;
    return age <= windowSeconds && age >= -CLOCK_SKEW_SECONDS;
  });
}
