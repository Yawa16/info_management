"use client";

import { useActionState } from "react";
import ConfirmationDialog from "@/components/ConfirmationDialog";
import {
  approvePendingUser,
  rejectPendingUser,
  initialApprovalState,
} from "@/lib/actions/users";

export default function ApproveUserForm({
  userId,
  name,
  email,
}: {
  userId: string;
  name: string;
  email: string;
}) {
  const [state, action, isPending] = useActionState(
    approvePendingUser,
    initialApprovalState,
  );
  const [rejectState, rejectAction, isRejectPending] = useActionState(
    rejectPendingUser,
    initialApprovalState,
  );

  return (
    <div className="approval-actions">
      <form action={action}>
        <input type="hidden" name="userId" value={userId} />
        <ConfirmationDialog
          title="Approve access request?"
          confirmLabel={isPending ? "Approving…" : "Approve"}
          description={
            <>
              Approve <strong>{name}</strong> ({email})? They will be able to sign in
              to Hope.
            </>
          }
        >
          {(close) => (
            <button
              className="button button-dark"
              type="submit"
              disabled={isPending}
              onClick={() => close()}
            >
              {isPending ? "Approving…" : "Approve"}
            </button>
          )}
        </ConfirmationDialog>
      </form>
      <form action={rejectAction}>
        <input type="hidden" name="userId" value={userId} />
        <ConfirmationDialog
          title="Reject access request?"
          confirmLabel={isRejectPending ? "Rejecting…" : "Reject"}
          danger
          description={
            <>
              Reject <strong>{name}</strong> ({email})? This request and account
              will be removed.
            </>
          }
        >
          {(close) => (
            <button
              className="button button-danger"
              type="submit"
              disabled={isRejectPending}
              onClick={() => close()}
            >
              {isRejectPending ? "Rejecting…" : "Reject"}
            </button>
          )}
        </ConfirmationDialog>
      </form>
      {state.message && (
        <p
          role={state.status === "error" ? "alert" : "status"}
          aria-live="polite"
        >
          {state.message}
        </p>
      )}
      {rejectState.message && (
        <p
          role={rejectState.status === "error" ? "alert" : "status"}
          aria-live="polite"
        >
          {rejectState.message}
        </p>
      )}
    </div>
  );
}
