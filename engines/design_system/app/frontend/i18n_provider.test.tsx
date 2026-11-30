import { render, screen } from "@testing-library/react";
import i18next from "i18next";
import { useLocale } from "react-aria-components";
import { beforeAll, describe, expect, it } from "vitest";

import { ComboBox } from "./combobox";
import { I18nProvider } from "./i18n_provider";
import en from "./locales/en.json";
import th from "./locales/th.json";
import { Select } from "./select";

const ITEMS = [{ id: "open", label: "Open" }];
const COMBO_LABEL = "สถานะ";
const SELECT_LABEL = "สถานะ";
const SHOW_SUGGESTIONS = "แสดงคำแนะนำ";
const SHOW_SUGGESTIONS_NAME = new RegExp(SHOW_SUGGESTIONS);
const SELECT_PLACEHOLDER = "เลือกข้อมูล";

beforeAll(async () => {
  await i18next.init({
    lng: "th",
    fallbackLng: "en",
    ns: ["design_system"],
    defaultNS: "design_system",
    resources: { en: { design_system: en }, th: { design_system: th } },
    interpolation: { escapeValue: false },
  });
});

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

  it("localizes the widgets' built-in labels for Thai", async () => {
    render(
      <I18nProvider locale="th" timeZone="Asia/Bangkok">
        <ComboBox testId="combo" label={COMBO_LABEL} items={ITEMS} />
        <Select testId="select" label={SELECT_LABEL} items={ITEMS} />
      </I18nProvider>,
    );

    expect(await screen.findByTestId("combo.toggle")).toHaveAccessibleName(SHOW_SUGGESTIONS_NAME);
    expect(screen.getByTestId("select")).toHaveTextContent(SELECT_PLACEHOLDER);
  });
});
