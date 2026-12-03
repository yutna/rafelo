import { screen } from "@testing-library/react";

import { i18nName } from "@/lib/test_i18n";

screen.getByRole("button", { name: i18nName("page_heading.title") });
screen.getByRole("heading", { name: i18nName("page_heading.title") });
screen.getByTestId("home.heading");
