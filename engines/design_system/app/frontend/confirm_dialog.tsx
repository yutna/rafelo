import { Button } from "./button";
import { Dialog } from "./dialog";

type ConfirmDialogProps = {
  testId: string;
  title: string;
  message: string;
  confirmLabel: string;
  cancelLabel: string;
  open: boolean;
  onConfirm: () => void;
  onCancel: () => void;
  destructive?: boolean;
  isPending?: boolean;
};

export function ConfirmDialog({
  testId,
  title,
  message,
  confirmLabel,
  cancelLabel,
  open,
  onConfirm,
  onCancel,
  destructive = false,
  isPending = false,
}: ConfirmDialogProps) {
  const cancel = () => {
    if (!isPending) onCancel();
  };

  return (
    <Dialog
      testId={testId}
      title={title}
      open={open}
      onClose={cancel}
      closeLabel={cancelLabel}
      showClose={false}
    >
      <p>{message}</p>
      <div className="mt-6 flex justify-end gap-2">
        <Button
          testId={`${testId}.cancel`}
          variant="secondary"
          onPress={cancel}
          isDisabled={isPending}
        >
          {cancelLabel}
        </Button>
        <Button
          testId={`${testId}.confirm`}
          variant={destructive ? "danger" : "primary"}
          onPress={onConfirm}
          isPending={isPending}
        >
          {confirmLabel}
        </Button>
      </div>
    </Dialog>
  );
}
