import { screen } from "@testing-library/react";

export function check() {
  return screen.getByRole("button", { "name": "Save" });
}
