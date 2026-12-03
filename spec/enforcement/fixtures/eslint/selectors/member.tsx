import { screen } from "@testing-library/react";

const copy = { save: "Save" };

export function check() {
  return screen.getByRole("button", { name: copy.save });
}
