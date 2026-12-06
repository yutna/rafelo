import { screen } from "@testing-library/react";

const NAME = "Save";

export function check() {
  return screen.getByRole("button", { name: NAME });
}
