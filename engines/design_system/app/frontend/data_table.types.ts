import type { ColumnDef } from "@tanstack/react-table";

import { rowSortingFeature, tableFeatures } from "@tanstack/react-table";

export const dataTableFeatures = tableFeatures({ rowSortingFeature });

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
