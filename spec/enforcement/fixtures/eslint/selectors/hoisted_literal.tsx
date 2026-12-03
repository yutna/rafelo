import { screen } from "@testing-library/react";

export function check() {
  const name = "Save";
  screen.getByRole("button", { name });
}
