import { screen } from "@testing-library/react";
import { expect } from "vitest";

import { i18nName } from "@/lib/test_i18n";

export function check() {
  expect(
    screen.getByRole("heading", { level: 1, name: i18nName("page_heading.title") }),
  ).toBeTruthy();
  expect(
    screen.getByRole("heading", {
      level: 1,
      name: i18nName("page_heading.title"),
      exact: false,
    }),
  ).toBeTruthy();
  expect(screen.getByTestId("page.heading")).toBeTruthy();
}
