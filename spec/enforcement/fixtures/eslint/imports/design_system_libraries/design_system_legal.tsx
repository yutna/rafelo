import { tableFeatures } from "@tanstack/table-core";

export const features = tableFeatures;

export async function load() {
  return Promise.all([import("react-aria-components"), import(`echarts`)]);
}
