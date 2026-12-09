import type { ChartPoint } from "@design_system/chart.types";

export function label(point: ChartPoint): string {
  return point.label.replace(`/orders/${1}`, "");
}
