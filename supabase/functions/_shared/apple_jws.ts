/**
 * Cryptographic verification of Apple-signed data (Phase B4-02).
 *
 * Every Apple JWS this backend acts on — the outer App Store Server
 * Notification V2 `signedPayload`, its nested `signedTransactionInfo` /
 * `signedRenewalInfo`, and the signed transaction/renewal data returned by
 * the App Store Server API — is verified here with Apple's official App
 * Store Server Library (`SignedDataVerifier`, pinned): JWS signature, the
 * `x5c` certificate chain (leaf/intermediate Apple OIDs, validity, OCSP
 * revocation with online checks), and the bundle/environment/app identity
 * claims. TLS to Apple remains a transport boundary, but no claim is
 * trusted on TLS alone any more, and nothing in an unverified webhook body
 * may influence ownership, entitlement, chronology, or deduplication.
 *
 * The trust anchor is the Apple Root CA - G3 certificate embedded below
 * (DER, base64), downloaded from https://www.apple.com/certificateauthority/
 * SHA-256 fingerprint:
 * 63:34:3A:BF:B8:9A:6A:03:EB:B5:7E:9B:3F:5F:A7:BE:7C:4F:5C:75:6F:30:17:B3:
 * A8:C4:88:C3:65:3E:91:79. It is a public root certificate, not a secret.
 * Certificate rotation is handled by the chain Apple sends in `x5c`; only
 * the root is pinned here, and a future Apple root would be added as an
 * additional auditable anchor, never trusted from the request.
 *
 * B4-02: verify chữ ký JWS + chuỗi chứng chỉ tới Apple Root CA G3 bằng
 * thư viện chính thức của Apple (ghim phiên bản). Payload webhook chưa
 * verify không được ảnh hưởng ownership/entitlement/chronology/dedupe.
 */
import {
  Environment,
  SignedDataVerifier,
  VerificationException,
  VerificationStatus,
} from "npm:@apple/app-store-server-library@3.1.0";

/** The one Apple environment this backend accepts (see apple.ts). */
export type AppleEnv = "production" | "sandbox";

/** Missing/invalid Apple configuration; handlers fail closed. */
export class AppleConfigurationError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "AppleConfigurationError";
  }
}

const APPLE_ROOT_CA_G3_DER_BASE64 =
  "MIICQzCCAcmgAwIBAgIILcX8iNLFS5UwCgYIKoZIzj0EAwMwZzEbMBkGA1UEAwwSQXBwbGUgUm9v" +
  "dCBDQSAtIEczMSYwJAYDVQQLDB1BcHBsZSBDZXJ0aWZpY2F0aW9uIEF1dGhvcml0eTETMBEGA1UE" +
  "CgwKQXBwbGUgSW5jLjELMAkGA1UEBhMCVVMwHhcNMTQwNDMwMTgxOTA2WhcNMzkwNDMwMTgxOTA2" +
  "WjBnMRswGQYDVQQDDBJBcHBsZSBSb290IENBIC0gRzMxJjAkBgNVBAsMHUFwcGxlIENlcnRpZmlj" +
  "YXRpb24gQXV0aG9yaXR5MRMwEQYDVQQKDApBcHBsZSBJbmMuMQswCQYDVQQGEwJVUzB2MBAGByqG" +
  "SM49AgEGBSuBBAAiA2IABJjpLz1AcqTtkyJygRMc3RCV8cWjTnHcFBbZDuWmBSp3ZHtfTjjTuxxE" +
  "tX/1H7YyYl3J6YRbTzBPEVoA/VhYDKX1DyxNB0cTddqXl5dvMVztK517IDvYuVTZXpmkOlEKMaNC" +
  "MEAwHQYDVR0OBBYEFLuw3qFYM4iapIqZ3r6966/ayySrMA8GA1UdEwEB/wQFMAMBAf8wDgYDVR0P" +
  "AQH/BAQDAgEGMAoGCCqGSM49BAMDA2gAMGUCMQCD6cHEFl4aXTQY2e3v9GwOAEZLuN+yRhHFD/3m" +
  "eoyhpmvOwgPUnPWTxnS4at+qIxUCMG1mihDK1A3UT82NQz60imOlM27jbdoXt2QfyFMm+YhidDkL" +
  "F1vLUagM6BgD56KyKA==";

function derFromBase64(b64: string): Uint8Array {
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

/**
 * A signed payload failed cryptographic or identity verification.
 * `retryable` distinguishes a transient revocation-check failure (Apple
 * should resend / the client should retry) from a permanent rejection
 * (forged, wrong bundle/environment/app): neither may mutate state.
 */
export class AppleJwsVerificationError extends Error {
  readonly retryable: boolean;
  readonly reason: string;
  constructor(reason: string, retryable: boolean) {
    super(`Apple JWS verification failed: ${reason}`);
    this.name = "AppleJwsVerificationError";
    this.reason = reason;
    this.retryable = retryable;
  }
}

/**
 * The configured Apple app identifier. Required in Production (Apple's
 * verifier refuses Production notifications without it); optional in
 * Sandbox. Missing/invalid configuration fails closed — never invented.
 */
export function configuredAppAppleId(env: AppleEnv): number | undefined {
  const raw = Deno.env.get("APPLE_APP_ID")?.trim();
  if (!raw) {
    if (env === "production") {
      throw new AppleConfigurationError("APPLE_APP_ID not configured");
    }
    return undefined;
  }
  const value = /^[0-9]+$/.test(raw) ? Number(raw) : Number.NaN;
  if (!Number.isSafeInteger(value) || value <= 0) {
    throw new AppleConfigurationError(
      "APPLE_APP_ID must be a positive integer",
    );
  }
  return value;
}

export interface VerifiedNotification {
  notificationType?: string;
  subtype?: string;
  notificationUUID?: string;
  signedDate?: number;
  data?: {
    bundleId?: string;
    environment?: string;
    appAppleId?: number;
    signedTransactionInfo?: string;
    signedRenewalInfo?: string;
    status?: number;
  };
}

/**
 * A verifier bound to exactly one environment/bundle/app identity.
 * `rootCertificates` exists so tests can verify locally generated chains
 * against a test root; production callers never pass it, and no
 * environment variable can substitute the trust anchor.
 */
export class AppleJwsVerifier {
  readonly #verifier: SignedDataVerifier;

  constructor(
    env: AppleEnv,
    bundleId: string,
    appAppleId: number | undefined,
    rootCertificates?: Uint8Array[],
    onlineChecks = true,
  ) {
    this.#verifier = new SignedDataVerifier(
      (rootCertificates ??
        [derFromBase64(APPLE_ROOT_CA_G3_DER_BASE64)]) as never,
      // Online checks: OCSP revocation + validity at current date.
      // Tests with a local CA disable this (no OCSP responder exists);
      // production callers never pass false.
      onlineChecks,
      env === "production" ? Environment.PRODUCTION : Environment.SANDBOX,
      bundleId,
      appAppleId,
    );
  }

  async #verify<T>(kind: string, run: () => Promise<T>): Promise<T> {
    try {
      return await run();
    } catch (e) {
      if (e instanceof VerificationException) {
        const retryable =
          e.status === VerificationStatus.RETRYABLE_VERIFICATION_FAILURE;
        throw new AppleJwsVerificationError(
          `${kind}:${VerificationStatus[e.status]}`,
          retryable,
        );
      }
      throw new AppleJwsVerificationError(`${kind}:FAILURE`, false);
    }
  }

  verifyNotification(signedPayload: string): Promise<VerifiedNotification> {
    return this.#verify(
      "notification",
      () =>
        this.#verifier.verifyAndDecodeNotification(signedPayload) as Promise<
          VerifiedNotification
        >,
    );
  }

  verifyTransaction<T>(signedTransactionInfo: string): Promise<T> {
    return this.#verify(
      "transaction",
      () =>
        this.#verifier.verifyAndDecodeTransaction(
          signedTransactionInfo,
        ) as Promise<T>,
    );
  }

  verifyRenewalInfo<T>(signedRenewalInfo: string): Promise<T> {
    return this.#verify(
      "renewal",
      () =>
        this.#verifier.verifyAndDecodeRenewalInfo(signedRenewalInfo) as Promise<
          T
        >,
    );
  }
}

/** The production verifier for the one configured environment/bundle. */
export function appleJwsVerifier(
  env: AppleEnv,
  bundleId: string,
): AppleJwsVerifier {
  return new AppleJwsVerifier(env, bundleId, configuredAppAppleId(env));
}

/** SHA-256 hex of a verified signed payload, for dedupe conflict detection. */
export async function signedPayloadHash(
  signedPayload: string,
): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(signedPayload),
  );
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}
