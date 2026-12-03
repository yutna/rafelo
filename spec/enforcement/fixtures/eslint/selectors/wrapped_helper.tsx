import { screen } from "@testing-library/react";

import { i18nName } from "@/lib/test_i18n";

export function check() {
  screen.getByRole("button", { name: i18nName("page_heading.title")! });
  return screen.getByRole("button", {
    name: i18nName("page_heading.title") as string,
  });
}
