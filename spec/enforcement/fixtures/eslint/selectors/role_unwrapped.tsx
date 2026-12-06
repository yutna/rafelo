import { screen } from "@testing-library/react";

export function check() {
  (screen.getByRole)("main");
  screen.getByRole!("main");
  screen["getByRole"]("main");
}
