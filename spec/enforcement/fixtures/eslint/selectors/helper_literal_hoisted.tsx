import { screen } from "@testing-library/react";

const copy = () => "Save";
const name = copy();

export function check() {
  return screen.getByRole("button", { name });
}
