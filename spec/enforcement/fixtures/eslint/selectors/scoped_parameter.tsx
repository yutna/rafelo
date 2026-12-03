import { screen } from "@testing-library/react";

const name = "Save";

export const copy = name;

export function check(name: string) {
  return screen.getByRole("button", { name });
}
