import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";

import { Dialog } from "./dialog";

const TITLE = "Delete item?";
const CLOSE_LABEL = "Close";

describe("Dialog", () => {
  it("closes through the design-system Button with its focus ring", async () => {
    const onClose = vi.fn();
    render(
      <Dialog testId="dialog" title={TITLE} open onClose={onClose} closeLabel={CLOSE_LABEL}>
        Body
      </Dialog>,
    );

    const close = await screen.findByTestId("dialog.close");
    expect(close).toHaveClass("focus-visible:outline-2");

    await userEvent.click(close);

    expect(onClose).toHaveBeenCalled();
  });
});
