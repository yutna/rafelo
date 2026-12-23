const name = "@tanstack/table-core";

export async function load() {
  return Promise.all([
    import(name),
    import(`@tanstack/${name}`),
    import("@tanstack/" + "table-core"),
  ]);
}
