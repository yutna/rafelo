import { render, screen } from "@testing-library/react";
import { useLocale } from "react-aria-components";
import { describe, expect, it } from "vitest";

import { ComboBox } from "./combobox";
import { I18nProvider } from "./i18n_provider";
import { Select } from "./select";

const ITEMS = [{ id: "open", label: "Open" }];
const COMBO_LABEL = "สถานะ";
const SELECT_LABEL = "สถานะ";
const SHOW_SUGGESTIONS = "แสดงคำแนะนำ";
const SHOW_SUGGESTIONS_NAME = new RegExp(SHOW_SUGGESTIONS);
const SELECT_PLACEHOLDER = "เลือกข้อมูล";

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

  it("localizes the widgets' built-in labels for Thai without a global i18next init", async () => {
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
