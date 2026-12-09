import { render, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";

const echarts = vi.hoisted(() => {
  const instance = {
    on: vi.fn(),
    off: vi.fn(),
    setOption: vi.fn(),
    resize: vi.fn(),
    dispose: vi.fn(),
  };
  return {
    instance,
    init: vi.fn(() => instance),
    use: vi.fn(),
  };
});

vi.mock("echarts/core", () => ({ init: echarts.init, use: echarts.use }));
vi.mock("echarts/charts", () => ({ BarChart: {}, LineChart: {}, PieChart: {} }));
vi.mock("echarts/components", () => ({
  AriaComponent: {},
  GridComponent: {},
  LegendComponent: {},
  TooltipComponent: {},
}));
vi.mock("echarts/renderers", () => ({ CanvasRenderer: {} }));
vi.mock("./button", () => ({
  Button: () => {
    // A suspended chunk keeps the Suspense fallback on screen.
    throw new Promise(() => {});
  },
}));

import type { ChartLabels, ChartSeries } from "./chart.types";

import ChartImpl from "./chart_impl";

const labels: ChartLabels = {
  empty: "No data to chart",
  error: "The chart could not be displayed",
  showTable: "Show as table",
  hideTable: "Hide table",
  tableCaption: "Chart data",
  series: "Series",
  label: "Label",
  date: "Date",
  value: "Value",
};

const series: ChartSeries[] = [
  {
    name: "Orders",
    type: "pie",
    data: [{ label: "Open", value: 1200 }],
  },
];

class ResizeObserverMock {
  observe = vi.fn();
  disconnect = vi.fn();
}

vi.stubGlobal("ResizeObserver", ResizeObserverMock);

const themeTokens: Record<string, string> = {
  "--color-primary": "#4f39f6",
  "--color-primary-hover": "#4338ca",
  "--color-danger": "#be123c",
  "--color-success": "#059669",
  "--color-muted-foreground": "#475569",
  "--color-surface": "#ffffff",
};
vi.stubGlobal("getComputedStyle", () => ({
  getPropertyValue: (token: string) => themeTokens[token] ?? "",
}));

describe("ChartImpl table toggle fallback", () => {
  it("keeps the chart and shows the skeleton while the toggle chunk loads", async () => {
    render(
      <ChartImpl
        testId="orders.chart"
        ariaLabel="Orders by status"
        option={{ series }}
        locale="en"
        timeZone="UTC"
        labels={labels}
      />,
    );

    expect(await screen.findByTestId("orders.chart.table.toggle.loading")).toBeVisible();
    expect(screen.getByTestId("orders.chart")).toBeVisible();
    expect(screen.queryByTestId("orders.chart.table.toggle")).not.toBeInTheDocument();
  });
});
