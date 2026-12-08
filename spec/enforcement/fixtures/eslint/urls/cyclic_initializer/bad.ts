var a = b || "/a";
var b = a || "/b";

export function load(id: string): string {
  return a.replace(`/orders/${id}`, "");
}
