import { render, screen } from "@testing-library/react";
import { useLocale } from "react-aria-components";
import { describe, expect, it } from "vitest";

import { ComboBox } from "./combobox";
import { I18nProvider } from "./i18n_provider";
import { catalogs } from "./internal/catalogs.generated";
import { Select } from "./select";

const ITEMS = [{ id: "open", label: "Open" }];
const COMBO_LABEL = "สถานะ";
const SELECT_LABEL = "สถานะ";

// The engine's specs ship to adopters, whose config/locales.yml is their own:
// read the generated map instead of hardcoding a locale the app may have
// dropped (CT-08, TS-01). A key the map does not hold comes back verbatim.
const CONFIGURED_LOCALES = Object.keys(catalogs);
const SECOND_LOCALE = CONFIGURED_LOCALES.find((locale) => locale !== "en") ?? "en";

function catalogText(locale: string, key: string): string {
  const value = key.split(".").reduce<unknown>((node, part) => {
    if (node && typeof node === "object" && part in node) {
      return (node as Record<string, unknown>)[part];
    }
    return undefined;
  }, catalogs[locale]);

  return typeof value === "string" ? value : key;
}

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

    expect(await screen.findByTestId("combo.toggle")).toHaveAccessibleName(
      new RegExp(catalogText(SECOND_LOCALE, "combobox.show_suggestions")),
    );
    expect(screen.getByTestId("select")).toHaveTextContent(
      catalogText(SECOND_LOCALE, "select.placeholder"),
    );
  });

  it("reads a regional locale's built-in labels through its base catalog", async () => {
    render(
      <I18nProvider locale="en-GB" timeZone="UTC">
        <ComboBox testId="combo" label={COMBO_LABEL} items={ITEMS} />
      </I18nProvider>,
    );

    expect(await screen.findByTestId("combo.toggle")).toHaveAccessibleName(
      new RegExp(catalogText("en", "combobox.show_suggestions")),
    );
  });

  it("shows the key, not another language, for a locale the app does not configure", async () => {
    render(
      <I18nProvider locale="fr" timeZone="UTC">
        <ComboBox testId="combo" label={COMBO_LABEL} items={ITEMS} />
      </I18nProvider>,
    );

    expect(await screen.findByTestId("combo.toggle")).toHaveAccessibleName(
      /combobox\.show_suggestions/,
    );
  });
});
