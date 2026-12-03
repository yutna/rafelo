import { screen } from "@testing-library/react";

function i18nName(key: string) {
  return key;
}

screen.getByRole("heading", { name: i18nName("home.heading") });
screen.getByTestId("home.heading");
