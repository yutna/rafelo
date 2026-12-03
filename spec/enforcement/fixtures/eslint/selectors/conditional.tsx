import { screen } from "@testing-library/react";

import { i18nName } from "@/lib/test_i18n";

const flag = true;

export function check() {
  return screen.getByRole("button", {
    name: flag ? i18nName("page_heading.title") : i18nName("layout.orders"),
  });
}
