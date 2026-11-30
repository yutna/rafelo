import type { ColumnDef } from "@tanstack/react-table";

import { dataTableFeatures } from "./data_table.features";

// Additive rollout (ARCH-05, CT-12): the registry moved to
// data_table.features.ts in v0.55.0; keep the old import path for one release.
export { dataTableFeatures };

export type DataTableRow = { id: string };

export type DataTableColumn<T extends DataTableRow = DataTableRow> = ColumnDef<
  typeof dataTableFeatures,
  T
>;

export type DataTableSort = { columnId: string; direction: "asc" | "desc" } | null;

export type DataTableProps<T extends DataTableRow> = {
  testId: string;
  // Additive rollout (ARCH-05): optional in v0.53.0 so an existing call still
  // compiles; the next release makes it required.
  caption?: string;
  data: T[];
  columns: DataTableColumn<T>[];
  emptyLabel: string;
  sort: DataTableSort;
  onSortChange: (sort: DataTableSort) => void;
};
