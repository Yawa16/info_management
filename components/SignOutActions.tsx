"use client";

import ConfirmationDialog from "@/components/ConfirmationDialog";
import { signOutOtherSessions, signOutUser } from "@/lib/actions/auth";

export default function SignOutActions() {
  return (
    <div className="session-actions">
      <form action={signOutOtherSessions}>
        <ConfirmationDialog
          title="Sign out other sessions?"
          confirmLabel="Sign out other sessions"
          description={
            <>
              This will sign out all other devices and browsers using this account.
              Your current session will stay signed in.
            </>
          }
        >
          {(close) => (
            <button
              className="button button-danger"
              type="submit"
              onClick={() => close()}
            >
              Sign out other sessions
            </button>
          )}
        </ConfirmationDialog>
      </form>
      <form action={signOutUser}>
        <ConfirmationDialog
          title="Sign out?"
          confirmLabel="Sign out"
          description={
            <>
              Sign out of Hope on this device? You will need to sign in again to
              continue.
            </>
          }
        >
          {(close) => (
            <button
              className="button button-danger"
              type="submit"
              onClick={() => close()}
            >
              Sign out
            </button>
          )}
        </ConfirmationDialog>
      </form>
    </div>
  );
}
