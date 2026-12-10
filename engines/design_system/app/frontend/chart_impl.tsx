import { PieChart } from "echarts/charts";
import { AriaComponent } from "echarts/components";
import * as echarts from "echarts/core";
import { CanvasRenderer } from "echarts/renderers";
import { lazy, Suspense, useEffect, useRef, useState } from "react";

import type { ChartImplProps } from "./chart.types";

import { chartTheme } from "./chart_color";
import { buildChartOption, chartHoverText, chartTableRows } from "./chart_option";

echarts.use([PieChart, AriaComponent, CanvasRenderer]);

const TableToggle = lazy(() => import("./button").then((module) => ({ default: module.Button })));

// FE-16: the toggle's Button chunk loads beside the chart; a skeleton keeps
// its place, and a failed chunk leaves the chart and table reachable instead
// of replacing the page through the outer boundary.
function ToggleSkeleton({ testId }: { testId: string }) {
  return (
    <div
      data-testid={`${testId}.loading`}
      aria-hidden="true"
      className="mt-2 h-10 w-32 animate-pulse rounded-card bg-slate-100"
    />
  );
}

export default function ChartImpl({
  testId,
  ariaLabel,
  description,
  option,
  locale,
  timeZone,
  labels,
}: ChartImplProps) {
  const series = option.series;
  const ref = useRef<HTMLDivElement>(null);
  const chartRef = useRef<ReturnType<typeof echarts.init> | null>(null);
  const contextRef = useRef({ series, locale, timeZone });
  const [failed, setFailed] = useState(false);
  const failedRef = useRef(false);
  const [attempt, setAttempt] = useState(0);
  const attemptRef = useRef(attempt);
  const [showTable, setShowTable] = useState(false);
  const [hover, setHover] = useState("");
  const empty = series.length === 0 || series.every((entry) => entry.data.length === 0);

  useEffect(() => {
    failedRef.current = failed;
  }, [failed]);

  useEffect(() => {
    attemptRef.current = attempt;
  }, [attempt]);

  // FE-08: a new series is a retry. A failure belongs to the data that caused
  // it, not to the component for the rest of its life; the wrapper never
  // re-inits on any other change.
  useEffect(() => {
    if (!failedRef.current) return;

    failedRef.current = false;
    setFailed(false);
    setAttempt((value) => value + 1);
  }, [series]);

  useEffect(() => {
    if (!ref.current) return;
    let failureTimer: ReturnType<typeof setTimeout> | null = null;
    let chart: ReturnType<typeof echarts.init> | null = null;
    let observer: ResizeObserver | null = null;

    try {
      const instance = echarts.init(
        ref.current,
        chartTheme(getComputedStyle(ref.current), { strict: import.meta.env.DEV }),
      );
      chart = instance;
      chartRef.current = instance;
      instance.on("mouseover", (params) => {
        setHover(chartHoverText(contextRef.current.series, params, contextRef.current));
      });
      instance.on("mouseout", () => setHover(""));
      observer =
        typeof ResizeObserver === "undefined"
          ? null
          : new ResizeObserver(() => {
              instance.resize();
            });
      observer?.observe(ref.current);
    } catch (error) {
      if (import.meta.env.DEV) console.error(error);
      failureTimer = setTimeout(() => {
        failureTimer = null;
        if (attemptRef.current === attempt) setFailed(true);
      }, 0);
    }

    return () => {
      if (failureTimer) clearTimeout(failureTimer);
      observer?.disconnect();
      chart?.dispose();
      chartRef.current = null;
    };
  }, [attempt]);

  useEffect(() => {
    contextRef.current = { series, locale, timeZone };
  }, [locale, series, timeZone]);

  useEffect(() => {
    const chart = chartRef.current;
    if (!chart || empty) return;
    let failureTimer: ReturnType<typeof setTimeout> | null = null;

    try {
      chart.setOption(
        buildChartOption(series, {
          locale,
          timeZone,
          description: description ?? ariaLabel,
        }),
        { notMerge: true },
      );
    } catch (error) {
      if (import.meta.env.DEV) console.error(error);
      failureTimer = setTimeout(() => {
        failureTimer = null;
        if (attemptRef.current === attempt) setFailed(true);
      }, 0);
    }

    return () => {
      if (failureTimer) clearTimeout(failureTimer);
    };
  }, [ariaLabel, attempt, description, empty, locale, series, timeZone]);

  const rows = chartTableRows(series, { locale, timeZone });

  return (
    <div data-testid={`${testId}.container`}>
      <div ref={ref} data-testid={testId} hidden={empty || failed} className="h-64 w-full" />
      {hover ? (
        <p role="status" data-testid={`${testId}.tooltip`} className="text-sm text-slate-600">
          {hover}
        </p>
      ) : null}
      {empty ? (
        <p role="status" data-testid={`${testId}.empty`} className="text-sm text-slate-600">
          {labels.empty}
        </p>
      ) : null}
      {failed ? (
        <p role="alert" data-testid={`${testId}.error`} className="text-sm text-red-700">
          {labels.error}
        </p>
      ) : null}
      {empty ? null : (
        <>
          <Suspense fallback={<ToggleSkeleton testId={`${testId}.table.toggle`} />}>
            <TableToggle
              testId={`${testId}.table.toggle`}
              variant="secondary"
              className="mt-2"
              aria-controls={`${testId}.table`}
              aria-expanded={showTable}
              onPress={() => setShowTable((shown) => !shown)}
            >
              {showTable ? labels.hideTable : labels.showTable}
            </TableToggle>
          </Suspense>
          {showTable ? (
            <table
              id={`${testId}.table`}
              data-testid={`${testId}.table`}
              className="mt-2 w-full text-left text-sm"
            >
              <caption className="sr-only">{labels.tableCaption}</caption>
              <thead>
                <tr>
                  <th scope="col">{labels.series}</th>
                  <th scope="col">{labels.label}</th>
                  <th scope="col">{labels.date}</th>
                  <th scope="col">{labels.value}</th>
                </tr>
              </thead>
              <tbody>
                {rows.map((row, index) => (
                  <tr key={`${row.series}-${row.label}-${index}`}>
                    <td data-testid={`${testId}.table.cell.${index}.series`}>{row.series}</td>
                    <td data-testid={`${testId}.table.cell.${index}.label`}>{row.label}</td>
                    <td data-testid={`${testId}.table.cell.${index}.date`}>{row.date}</td>
                    <td data-testid={`${testId}.table.cell.${index}.value`}>{row.value}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          ) : null}
        </>
      )}
    </div>
  );
}
