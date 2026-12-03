import { screen } from "@testing-library/react";

const copy = () => "Save";

export function check() {
  return screen.getByRole("button", { name: copy() });
}
