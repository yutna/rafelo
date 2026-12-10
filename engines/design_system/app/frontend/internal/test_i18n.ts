import { catalogs } from "@design_system/locales/catalogs.generated";

// TS-04: design-system component tests pass a label to the component and query
// it back by that accessible name. The table keeps the copy in one place so the
// query cannot drift from the prop.
const EN = {
  "data_table.caption": "Orders",
  "data_table.name": "Name",
  "data_table.total": "Total",
  "menu.actions": "Actions",
  "menu.edit": "Edit",
  "pagination.label": "Orders pages",
  "chart.empty": "",
} as const;

type TestNameKey = keyof typeof EN;

const TH: Partial<Record<TestNameKey, string>> = {};

export function i18nName(key: TestNameKey, locale: "en" | "th" = "en"): string {
  return (locale === "th" ? TH[key] : undefined) ?? EN[key];
}

// The engine's specs ship to adopters, whose configured locale list is their
// own, so a built-in label is read from the generated catalog map until the
// key when the app does not configure that locale (CT-08, TS-01).
export function catalogText(locale: string, key: string): string {
  const value = key.split(".").reduce<unknown>((node, part) => {
    if (node && typeof node === "object" && part in node) {
      return (node as Record<string, unknown>)[part];
    }
    return undefined;
  }, catalogs[locale]);

  return typeof value === "string" ? value : key;
}
