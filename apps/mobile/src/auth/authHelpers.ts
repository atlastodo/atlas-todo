import {
  ApiError,
  Keyring,
  apiErrorCode,
  hexToBytes,
  openAccountKeys,
  type AccountKeys,
  type AuthResponse,
  type RootKeyState,
} from "@atlastodo/client-core";
import { type Session } from "./session";

/** A server-side reason a session ended that the user needs to hear about. */
export interface SignOutNotice {
  code: "account_disabled" | "account_scheduled_deletion" | "account_deleted";
  /** Days left to cancel a scheduled deletion. */
  daysRemaining?: number;
}

/** The notice for a refused refresh, or null when the refusal says nothing the user can act on. */
export function signOutNoticeFor(reason: ApiError | undefined): SignOutNotice | null {
  if (!reason || reason.status !== 403) return null;
  const code = apiErrorCode(reason) ?? reason.message;
  if (code === "account_scheduled_deletion") {
    const days = (reason.data as { days_remaining?: unknown } | undefined)?.days_remaining;
    return { code, daysRemaining: typeof days === "number" ? days : undefined };
  }
  if (code === "account_disabled" || code === "account_deleted") return { code };
  return null;
}

/** What a session knows about the account root key, as `ensureRootKey` takes it. */
export function rootStateOf(session: Session): RootKeyState {
  return {
    hasRootKey: session.hasRootKey,
    encryptedRootKey: session.encryptedRootKey,
    appKeys: session.appKeys,
    hasRecoveryRootKey: session.hasRecoveryRootKey,
    recoveryPublicKey: session.recoveryPublicKey,
    recoveryKemPublicKey: session.recoveryKemPublicKey,
  };
}

/**
 * The state after a credential write that carried no root slot: the server dropped the root
 * (see `root_key::drop_for_legacy_write`), and the next sign-in re-creates it.
 */
export const DROPPED_ROOT: RootKeyState = {
  hasRootKey: false,
  appKeys: [],
  hasRecoveryRootKey: false,
};

/** A session with `state` folded in; a root that went away takes its slot with it. */
export function withRootState(session: Session, state: RootKeyState): Session {
  const next: Session = { ...session, ...state };
  if (state.hasRootKey === false) delete next.encryptedRootKey;
  return next;
}

/**
 * The account's keys from a sign-in response: through the root key when the account has one,
 * else the legacy MEK wraps (`openAccountKeys`). Throws when neither opens.
 */
export function openAuthKeys(auth: AuthResponse, mek: Uint8Array): AccountKeys {
  return openAccountKeys({
    userId: auth.user.id,
    mek,
    encryptedRootKey: auth.encrypted_root_key,
    appKeys: auth.app_keys,
    encryptedDek: auth.encrypted_dek,
    encryptedPrivateKey: auth.encrypted_private_key,
  });
}

export function keyringOf(keys: AccountKeys, publicKey: string | undefined): Keyring {
  return new Keyring({ dek: keys.dek, privateKey: keys.privateKey, publicKey });
}

/** The keyring a persisted session's unwrapped keys make, or null when it holds none (locked). */
export function keyringFromSession(session: Session | null): Keyring | null {
  if (!session?.dek) return null;
  try {
    return new Keyring({
      dek: hexToBytes(session.dek),
      privateKey: session.privateKey ? hexToBytes(session.privateKey) : undefined,
      publicKey: session.publicKey,
      signingKey: session.signingKey ? hexToBytes(session.signingKey) : undefined,
    });
  } catch (e) {
    console.warn("[atlas-e2ee] could not restore keyring from session:", e);
    return null;
  }
}
