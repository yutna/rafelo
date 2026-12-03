import { screen } from "@testing-library/react";

import { i18nName as label } from "@/lib/test_i18n";

export function check() {
  return screen.getByRole("button", { name: label("page_heading.title") });
}
