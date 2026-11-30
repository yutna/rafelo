export type ChartSeriesType = "pie" | "bar" | "line";

export type ChartPoint = {
  label: string;
  value: number;
  date?: string;
};

export type ChartSeries = {
  name: string;
  type: ChartSeriesType;
  data: ChartPoint[];
};

export type ChartOption = {
  series: ChartSeries[];
};

export type ChartLabelFormatter = (params: { name: string; value: number }) => string;

export type ChartPieSeriesOption = {
  type: "pie";
  name: string;
  radius: string;
  label: { formatter: ChartLabelFormatter };
  data: { name: string; value: number }[];
};

export type ChartAxisSeriesOption = {
  type: "bar" | "line";
  name: string;
  data: { name: string; value: number }[];
};

export type ChartBuiltOption = {
  aria: { enabled: boolean; label: { description: string } };
  legend?: { show: boolean };
  xAxis?: { type: "category"; data: string[] };
  yAxis?: { type: "value" };
  series: (ChartPieSeriesOption | ChartAxisSeriesOption)[];
};

export type ChartProps = {
  testId: string;
  ariaLabel: string;
  description?: string;
  option: ChartOption;
};

export type ChartTheme = {
  color: string[];
  backgroundColor: string;
  textStyle: { color: string };
};

export type ChartLabels = {
  empty: string;
  error: string;
  showTable: string;
  hideTable: string;
  tableCaption: string;
  series: string;
  label: string;
  date: string;
  value: string;
};

export type ChartImplProps = ChartProps & {
  locale: string;
  timeZone: string;
  labels: ChartLabels;
};
