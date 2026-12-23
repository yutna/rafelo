export async function load() {
  return Promise.all([
    import("react-aria-components"),
    import("@internationalized/date/calendar"),
    import("tailwind-variants"),
    import("tailwind-merge/subpath"),
    import("echarts"),
    import("@tanstack/react-table"),
    import("@tanstack/table-core/features"),
  ]);
}
