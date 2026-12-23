export async function load() {
  return Promise.all([
    import(`react-aria-components`),
    import(`@tanstack/table-core/features`),
    import(`echarts`),
  ]);
}
