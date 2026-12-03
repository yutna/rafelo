import { screen } from "@testing-library/react";

function i18nName(key: string) {
  return key;
}

export function check() {
  return screen.getByRole("button", { name: i18nName("page_heading.title") });
}
