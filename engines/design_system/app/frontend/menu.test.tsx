import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";

import { i18nName } from "./internal/test_i18n";
import { Menu } from "./menu";

const MENU_LABEL = i18nName("menu.actions");
const EDIT_LABEL = i18nName("menu.edit");

describe("Menu", () => {
  it("names the popup with the trigger's label", async () => {
    render(
      <Menu
        testId="actions"
        label={MENU_LABEL}
        items={[
          { id: "edit", label: EDIT_LABEL },
          { id: "delete", label: "Delete" },
        ]}
        onAction={vi.fn()}
      />,
    );

    await userEvent.click(screen.getByTestId("actions"));

    const menu = await screen.findByRole("menu", { name: i18nName("menu.actions") });
    expect(menu).toBeVisible();
    expect(menu).toHaveAttribute("aria-label", MENU_LABEL);
    expect(screen.getByRole("menuitem", { name: i18nName("menu.edit") })).toBeVisible();
  });
});
