export function load(items: string[]): void {
  void fetch(items.map((item) => `/home/${item}`));
  void fetch(
    items.map(function (item) {
      return `/home/${item}`;
    }),
  );
}
