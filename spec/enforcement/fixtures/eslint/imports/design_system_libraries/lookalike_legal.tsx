export async function load() {
  return Promise.all([
    import("react-aria-components-extra"),
    import("@tanstack/react-table-core"),
    import("tailwind-variants-extra"),
  ]);
}
