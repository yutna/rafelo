import { screen } from "@testing-library/react";

import { i18nName } from "@/lib/test_i18n";

export function check() {
  return screen.getByRole("button", { nested: { name: i18nName("page_heading.title") } });
}
