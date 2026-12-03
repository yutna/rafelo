import { screen } from "@testing-library/react";
import { expect } from "vitest";

function i18nName(key: string) {
  return key;
}

export function check() {
  expect(screen.getByRole("heading", { level: 1, name: i18nName("page.heading") })).toBeTruthy();
  expect(
    screen.getByRole("heading", { level: 1, name: i18nName("page.heading"), exact: false }),
  ).toBeTruthy();
  expect(screen.getByTestId("page.heading")).toBeTruthy();
}
