import { render, screen } from "@testing-library/react";
import { useLocale } from "react-aria-components";
import { describe, expect, it } from "vitest";

import { ComboBox } from "./combobox";
import { I18nProvider } from "./i18n_provider";
import { catalogs } from "./internal/catalogs.generated";
import { catalogText } from "./internal/test_i18n";
import { Select } from "./select";

const ITEMS = [{ id: "open", label: "Open" }];
const COMBO_LABEL = "สถานะ";
const SELECT_LABEL = "สถานะ";
const SUGGESTIONS_KEY = "combobox.show_suggestions";
const PLACEHOLDER_KEY = "select.placeholder";

// The engine's specs ship to adopters, whose config/locales.yml is their own:
// every expectation below derives from the generated map, and no real locale
// code is assumed to be unconfigured (CT-08, TS-01). `catalogText` mirrors the
// provider's exact -> base -> key lookup.
const CONFIGURED_LOCALES = Object.keys(catalogs);
const SECOND_LOCALE = CONFIGURED_LOCALES.find((locale) => locale !== "en") ?? "en";
const BASE_LOCALE = CONFIGURED_LOCALES.find((locale) => !locale.includes("-"));
const REGIONAL_LOCALE = BASE_LOCALE ? `${BASE_LOCALE}-ZZ` : CONFIGURED_LOCALES[0];
const UNCONFIGURED_LOCALE =
  ["zz", "zz-ZZ", "und", "und-ZZ", "xx-YY"].find((locale) => !(locale in catalogs)) ?? "qaa";

function AriaLocaleProbe() {
  const { locale } = useLocale();
  return <span data-testid="aria.locale">{locale}</span>;
}

describe("I18nProvider", () => {
  it("sets React Aria's locale to the Buddhist calendar for Thai", () => {
    render(
      <I18nProvider locale="th" timeZone="Asia/Bangkok">
        <AriaLocaleProbe />
      </I18nProvider>,
    );

    expect(screen.getByTestId("aria.locale")).toHaveTextContent("th-TH-u-ca-buddhist");
  });

  it("sets React Aria's locale to the Gregorian calendar for English", () => {
    render(
      <I18nProvider locale="en" timeZone="UTC">
        <AriaLocaleProbe />
      </I18nProvider>,
    );

    expect(screen.getByTestId("aria.locale")).toHaveTextContent("en-u-ca-gregory");
  });

  it("localizes the widgets' built-in labels from the generated catalog without a global i18next init", async () => {
    render(
      <I18nProvider locale={SECOND_LOCALE} timeZone="Asia/Bangkok">
        <ComboBox testId="combo" label={COMBO_LABEL} items={ITEMS} />
        <Select testId="select" label={SELECT_LABEL} items={ITEMS} />
      </I18nProvider>,
    );

    expect(await screen.findByTestId("combo.toggle")).toHaveAttribute(
      "aria-label",
      catalogText(SECOND_LOCALE, SUGGESTIONS_KEY),
    );
    expect(screen.getByTestId("select")).toHaveTextContent(
      catalogText(SECOND_LOCALE, PLACEHOLDER_KEY),
    );
  });

  it("reads a regional locale through its base catalog when the base is configured", async () => {
    render(
      <I18nProvider locale={REGIONAL_LOCALE} timeZone="UTC">
        <ComboBox testId="combo" label={COMBO_LABEL} items={ITEMS} />
      </I18nProvider>,
    );

    expect(await screen.findByTestId("combo.toggle")).toHaveAttribute(
      "aria-label",
      catalogText(REGIONAL_LOCALE, SUGGESTIONS_KEY),
    );
  });

  it("shows the key, not another language, for a locale the app does not configure", async () => {
    render(
      <I18nProvider locale={UNCONFIGURED_LOCALE} timeZone="UTC">
        <ComboBox testId="combo" label={COMBO_LABEL} items={ITEMS} />
      </I18nProvider>,
    );

    expect(await screen.findByTestId("combo.toggle")).toHaveAttribute(
      "aria-label",
      SUGGESTIONS_KEY,
    );
  });
});
