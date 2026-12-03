// TS-04: test names come from a string table keyed by a stable name, not from
// copy scattered through the assertions. The component tests pass the resolved
// value as their prop, so the English and Thai names stay one edit apart.
const EN = {
  "page_heading.title": "Rafelo",
  "layout.orders": "Orders",
  "page_boundary.record": "Invoice 2",
  "signin.title": "Sign in",
} as const;

type TestNameKey = keyof typeof EN;

const TH: Partial<Record<TestNameKey, string>> = {
  "signin.title": "เข้าสู่ระบบ",
};

export function i18nName(key: TestNameKey, locale: "en" | "th" = "en"): string {
  return (locale === "th" ? TH[key] : undefined) ?? EN[key];
}
