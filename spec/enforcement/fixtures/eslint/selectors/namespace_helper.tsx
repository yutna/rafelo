import { screen } from "@testing-library/react";

import * as testI18n from "@/lib/test_i18n";

export function check() {
  return screen.getByRole("button", { name: testI18n.i18nName("page_heading.title") });
}
