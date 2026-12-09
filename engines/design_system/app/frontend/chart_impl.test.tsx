import { act, render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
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
const observer = vi.hoisted(() => ({ observe: vi.fn(), disconnect: vi.fn() }));

vi.mock("echarts/core", () => ({ init: echarts.init, use: echarts.use }));
vi.mock("echarts/charts", () => ({ BarChart: {}, LineChart: {}, PieChart: {} }));
vi.mock("echarts/components", () => ({
  AriaComponent: {},
  GridComponent: {},
  LegendComponent: {},
  TooltipComponent: {},
}));
vi.mock("echarts/renderers", () => ({ CanvasRenderer: {} }));

import { AriaComponent } from "echarts/components";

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

class ResizeObserverMock {
  observe = observer.observe;
  disconnect = observer.disconnect;
}

vi.stubGlobal("ResizeObserver", ResizeObserverMock);

// chartTheme is strict in test/dev: a missing @theme token must fail instead of
// silently using a hard-coded colour. jsdom has no stylesheet, so the chart
// tests supply the six tokens the theme reads.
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

const series: ChartSeries[] = [
  {
    name: "Orders",
    type: "pie",
    data: [
      { label: "Open", value: 1200 },
      { label: "Paid", value: 300 },
    ],
  },
];

function renderChart(next: ChartSeries[] = series) {
  return render(
    <ChartImpl
      testId="orders.chart"
      ariaLabel="Orders by status"
      option={{ series: next }}
      locale="en"
      timeZone="UTC"
      labels={labels}
    />,
  );
}

describe("ChartImpl", () => {
  it("initialises once, sets the option with notMerge, and disposes on unmount", () => {
    const { rerender, unmount } = renderChart();

    expect(echarts.init).toHaveBeenCalledTimes(1);
    expect(observer.observe).toHaveBeenCalledWith(screen.getByTestId("orders.chart"));
    expect(echarts.instance.setOption).toHaveBeenLastCalledWith(
      expect.objectContaining({ aria: expect.objectContaining({ enabled: true }) }),
      { notMerge: true },
    );

    rerender(
      <ChartImpl
        testId="orders.chart"
        ariaLabel="Orders by status"
        option={{ series: [{ ...series[0]!, data: [{ label: "Paid", value: 900 }] }] }}
        locale="en"
        timeZone="UTC"
        labels={labels}
      />,
    );

    expect(echarts.init).toHaveBeenCalledTimes(1);
    expect(echarts.instance.setOption).toHaveBeenCalledTimes(2);
    expect(echarts.instance.setOption).toHaveBeenLastCalledWith(expect.anything(), {
      notMerge: true,
    });

    unmount();

    expect(observer.disconnect).toHaveBeenCalledTimes(1);
    expect(echarts.instance.dispose).toHaveBeenCalledTimes(1);
  });

  it("registers the ARIA component with ECharts", async () => {
    vi.resetModules();
    await import("./chart_impl");

    expect(echarts.use).toHaveBeenCalledWith(expect.arrayContaining([AriaComponent]));
  });

  it("renders the empty state without setting an option", () => {
    echarts.instance.setOption.mockClear();
    renderChart([]);

    expect(screen.getByTestId("orders.chart.empty")).toHaveTextContent("No data to chart");
    expect(echarts.instance.setOption).not.toHaveBeenCalled();
  });

  it("renders the error state when ECharts cannot initialise", async () => {
    echarts.init.mockImplementationOnce(() => {
      throw new Error("boom");
    });
    renderChart();

    expect(await screen.findByTestId("orders.chart.error")).toHaveTextContent(
      "The chart could not be displayed",
    );
  });

  it("keeps the data table reachable when the chart fails", async () => {
    echarts.init.mockImplementationOnce(() => {
      throw new Error("boom");
    });
    renderChart();

    expect(await screen.findByTestId("orders.chart.error")).toBeVisible();
    await userEvent.click(await screen.findByTestId("orders.chart.table.toggle"));

    expect(await screen.findByTestId("orders.chart.table")).toHaveTextContent("Open");
  });

  it("retries when a new series arrives after a failure", async () => {
    echarts.init.mockImplementationOnce(() => {
      throw new Error("boom");
    });
    const { rerender } = renderChart();

    expect(await screen.findByTestId("orders.chart.error")).toBeVisible();
    echarts.instance.setOption.mockClear();

    rerender(
      <ChartImpl
        testId="orders.chart"
        ariaLabel="Orders by status"
        option={{ series: [{ ...series[0]!, data: [{ label: "Paid", value: 900 }] }] }}
        locale="en"
        timeZone="UTC"
        labels={labels}
      />,
    );

    await waitFor(() => {
      expect(screen.queryByTestId("orders.chart.error")).not.toBeInTheDocument();
    });
    expect(echarts.init).toHaveBeenCalledTimes(2);
    expect(echarts.instance.setOption).toHaveBeenCalled();
  });

  it("keeps a chart that retries successfully before the failure timer fires", async () => {
    echarts.instance.setOption.mockClear();
    echarts.instance.setOption.mockImplementationOnce(() => {
      throw new Error("boom");
    });
    const { rerender } = renderChart();

    rerender(
      <ChartImpl
        testId="orders.chart"
        ariaLabel="Orders by status"
        option={{ series: [{ ...series[0]!, data: [{ label: "Paid", value: 900 }] }] }}
        locale="en"
        timeZone="UTC"
        labels={labels}
      />,
    );

    await waitFor(() => {
      expect(echarts.instance.setOption).toHaveBeenCalledTimes(2);
    });
    await act(async () => {
      await new Promise((resolve) => setTimeout(resolve, 0));
    });

    expect(screen.queryByTestId("orders.chart.error")).not.toBeInTheDocument();
  });

  it("offers the data as a table with formatted values", async () => {
    renderChart();

    const toggle = await screen.findByTestId("orders.chart.table.toggle");
    expect(toggle).toHaveTextContent("Show as table");
    expect(toggle).toHaveAttribute("aria-controls", "orders.chart.table");
    expect(toggle).toHaveAttribute("aria-expanded", "false");
    expect(toggle).toHaveClass("rounded-card");
    expect(screen.queryByTestId("orders.chart.table")).not.toBeInTheDocument();

    await userEvent.click(toggle);

    const table = await screen.findByTestId("orders.chart.table");
    expect(toggle).toHaveTextContent("Hide table");
    expect(toggle).toHaveAttribute("aria-expanded", "true");
    expect(table).toHaveAttribute("id", "orders.chart.table");
    expect(screen.getByTestId("orders.chart.table.cell.0.series")).toHaveTextContent("Orders");
    expect(screen.getByTestId("orders.chart.table.cell.0.label")).toHaveTextContent("Open");
    expect(screen.getByTestId("orders.chart.table.cell.0.value")).toHaveTextContent("1,200");
    expect(screen.getByTestId("orders.chart.table.cell.1.series")).toHaveTextContent("Orders");
    expect(screen.getByTestId("orders.chart.table.cell.1.label")).toHaveTextContent("Paid");
    expect(screen.getByTestId("orders.chart.table.cell.1.value")).toHaveTextContent("300");
    expect(screen.getByTestId("orders.chart.table.cell.0.date")).toBeEmptyDOMElement();
    expect(screen.getByTestId("orders.chart.table.cell.1.date")).toBeEmptyDOMElement();
  });

  it("formats the hovered point for the live tooltip", () => {
    renderChart();

    const handler = echarts.instance.on.mock.calls.find(([event]) => event === "mouseover")?.[1] as
      ((params: { seriesName: string; name: string; value: number }) => void) | undefined;
    expect(handler).toBeDefined();

    act(() => {
      handler?.({ seriesName: "Orders", name: "Open", value: 1200 });
    });

    expect(screen.getByTestId("orders.chart.tooltip")).toHaveTextContent("Open: 1,200");
  });

  it("passes the translated description into the aria option", () => {
    renderChart();

    expect(echarts.instance.setOption).toHaveBeenLastCalledWith(
      expect.objectContaining({
        aria: { enabled: true, label: { description: "Orders by status" } },
      }),
      { notMerge: true },
    );
  });

  it("keeps the missing theme token message in the development error", async () => {
    const consoleError = vi.spyOn(console, "error").mockImplementation(() => {});
    const computedStyle = vi
      .spyOn(globalThis, "getComputedStyle")
      .mockReturnValue({ getPropertyValue: () => "" } as unknown as CSSStyleDeclaration);

    try {
      renderChart();

      await waitFor(() => {
        expect(
          consoleError.mock.calls.some(
            ([value]) =>
              value instanceof Error && value.message.includes("Missing chart theme token"),
          ),
        ).toBe(true);
      });
    } finally {
      computedStyle.mockRestore();
      consoleError.mockRestore();
    }
  });
});
