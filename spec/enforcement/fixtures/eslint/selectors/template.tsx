import { screen } from "@testing-library/react";

const suffix = "!";

export function check() {
  return screen.getByRole("button", { name: `Save${suffix}` });
}
