import { screen } from "@testing-library/react";

function i18nName(key: string) {
  return key;
}

const name = "Save";

function expectButton(name: string) {
  screen.getByRole("button", { name });
}

expectButton(i18nName("home.save"));
screen.getByRole("heading", { name: i18nName("home.heading") });
screen.getByTestId("home.heading");
