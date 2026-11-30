import type { ChartBuiltOption, ChartPoint, ChartSeries } from "./chart.types";

import { formatDate, formatNumber } from "./formatters";

type FormatContext = {
  locale: string;
  timeZone: string;
  description: string;
};

export function buildChartOption(series: ChartSeries[], context: FormatContext): ChartBuiltOption {
  const axisSeries = series.filter((entry) => entry.type !== "pie");
  const labels = [
    ...new Set(axisSeries.flatMap((entry) => entry.data.map((point) => point.label))),
  ];
  const hasAxis = axisSeries.length > 0;

  return {
    aria: { enabled: true, label: { description: context.description } },
    ...(hasAxis
      ? {
          legend: { show: series.length > 1 },
          xAxis: { type: "category" as const, data: labels },
          yAxis: { type: "value" as const },
        }
      : {}),
    series: series.map((entry) =>
      entry.type === "pie"
        ? {
            type: "pie" as const,
            name: entry.name,
            radius: "60%",
            label: {
              formatter: (params: { name: string; value: number }) =>
                `${params.name}: ${formatNumber(Number(params.value), context.locale)}`,
            },
            data: entry.data.map((point) => ({ name: point.label, value: point.value })),
          }
        : {
            type: entry.type,
            name: entry.name,
            data: entry.data.map((point) => ({ name: point.label, value: point.value })),
          },
    ),
  };
}

export function chartHoverText(
  series: ChartSeries[],
  params: { seriesName?: string; name?: string; value?: unknown; dataIndex?: number },
  context: Pick<FormatContext, "locale" | "timeZone">,
): string {
  const entry = series.find((candidate) => candidate.name === params.seriesName);
  const point =
    entry?.data.find((candidate) => candidate.label === params.name) ??
    (params.dataIndex === undefined ? undefined : entry?.data[params.dataIndex]);
  if (!point) return "";

  const parts = [`${point.label}: ${formatNumber(point.value, context.locale)}`];
  // CT-02/FE-20: a date-only point is a calendar date and formatDate formats it
  // in UTC, so a negative-offset zone cannot shift the day or the Buddhist year
  // across New Year. A timestamp is an instant and uses the app's time zone.
  // The schema accepts both for one release (CT-05/CT-12).
  if (point.date) parts.push(formatDate(point.date, context.locale, context.timeZone));
  return parts.join(" · ");
}

export function chartTableRows(
  series: ChartSeries[],
  context: Pick<FormatContext, "locale" | "timeZone">,
): { series: string; label: string; date: string; value: string }[] {
  return series.flatMap((entry) =>
    entry.data.map((point) => ({
      series: entry.name,
      label: point.label,
      date: point.date ? formatDate(point.date, context.locale, context.timeZone) : "",
      value: formatNumber(point.value, context.locale),
    })),
  );
}

export type { ChartPoint };
