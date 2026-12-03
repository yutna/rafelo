import { screen } from "@testing-library/react";
import { expect } from "vitest";

export function check() {
  const name = "Rafelo";
  expect(screen.getByRole("heading", { level: 1, name })).toBeTruthy();
  expect(screen.getByRole("heading", { level: 1, name, exact: false })).toBeTruthy();
  expect(screen.getByTestId("page.heading")).toBeTruthy();
}
