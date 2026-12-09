"use client";

import { useEffect, useId, useRef, useState, type ReactNode } from "react";

type ConfirmationDialogProps = {
  title: string;
  description: ReactNode;
  confirmLabel: string;
  cancelLabel?: string;
  danger?: boolean;
  children: (close: () => void) => ReactNode;
};

export default function ConfirmationDialog({
  title,
  description,
  confirmLabel,
  cancelLabel = "Cancel",
  danger = false,
  children,
}: ConfirmationDialogProps) {
  const dialogRef = useRef<HTMLDialogElement>(null);
  const cancelRef = useRef<HTMLButtonElement>(null);
  const openerRef = useRef<HTMLButtonElement>(null);
  const [open, setOpen] = useState(false);
  const titleId = useId();
  const descriptionId = useId();

  useEffect(() => {
    const dialog = dialogRef.current;
    if (!dialog) return;

    if (open) {
      if (!dialog.open) dialog.showModal();
      cancelRef.current?.focus();
    } else if (dialog.open) {
      dialog.close();
      openerRef.current?.focus();
    }
  }, [open]);

  function close() {
    setOpen(false);
  }

  return (
    <>
      <button
        ref={openerRef}
        className={danger ? "button button-danger" : "button button-dark"}
        type="button"
        onClick={() => setOpen(true)}
      >
        {confirmLabel}
      </button>
      <dialog
        ref={dialogRef}
        className="confirmation-dialog"
        aria-labelledby={titleId}
        aria-describedby={descriptionId}
        onCancel={(event) => {
          event.preventDefault();
          close();
        }}
      >
        <div className="confirmation-dialog-content">
          <h2 id={titleId}>{title}</h2>
          <div id={descriptionId} className="confirmation-description">
            {description}
          </div>
          <div className="confirmation-actions">
            <button
              ref={cancelRef}
              className="button button-secondary"
              type="button"
              onClick={close}
            >
              {cancelLabel}
            </button>
            {children(close)}
          </div>
        </div>
      </dialog>
    </>
  );
}
