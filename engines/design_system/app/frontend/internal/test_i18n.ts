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
