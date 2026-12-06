import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";

import type { DataTableColumn, DataTableSort } from "./data_table.types";

import { DataTable } from "./data_table";
import { i18nName } from "./internal/test_i18n";

type Row = { id: string; name: string; total: string };

const CAPTION = i18nName("data_table.caption");
const NAME_HEADER = i18nName("data_table.name");
const TOTAL_HEADER = i18nName("data_table.total");

const columns: DataTableColumn<Row>[] = [
  { accessorKey: "name", header: NAME_HEADER },
  { accessorKey: "total", header: TOTAL_HEADER },
];

const ada: Row = { id: "ada", name: "Ada", total: "1,200" };
const grace: Row = { id: "grace", name: "Grace", total: "900" };

function renderTable(
  data: Row[] = [ada, grace],
  sort: DataTableSort = null,
  onSortChange = vi.fn(),
) {
  return render(
    <DataTable
      testId="orders-table"
      caption={CAPTION}
      data={data}
      columns={columns}
      emptyLabel="No orders"
      sort={sort}
      onSortChange={onSortChange}
    />,
  );
}

describe("DataTable", () => {
  it("renders the rows and columns through TanStack Table v9", async () => {
    renderTable();

    const table = await screen.findByTestId("orders-table");

    expect(screen.getByRole("table", { name: i18nName("data_table.caption") })).toBe(table);
    expect(
      within(table)
        .getAllByTestId(/^orders-table\.sort\./)
        .map((header) => header.textContent),
    ).toEqual([NAME_HEADER, TOTAL_HEADER]);
    const nameHeader = within(table).getByRole("columnheader", {
      name: i18nName("data_table.name"),
    });
    expect(nameHeader).toBeVisible();
    expect(nameHeader).toHaveAttribute("scope", "col");
    expect(
      within(table).getByRole("columnheader", { name: i18nName("data_table.total") }),
    ).toHaveAttribute("scope", "col");
    expect(screen.getByTestId("orders-table.sort.name")).toHaveClass("justify-center");
    for (const [row, values] of [
      ["ada", ["Ada", "1,200"]],
      ["grace", ["Grace", "900"]],
    ] as const) {
      expect(
        within(screen.getByTestId(`orders-table.row.${row}`))
          .getAllByTestId(new RegExp(`^orders-table\\.cell\\.${row}\\.`))
          .map((cell) => cell.textContent),
      ).toEqual(values);
      values.forEach((value, index) => {
        expect(
          screen.getByTestId(`orders-table.cell.${row}.${index === 0 ? "name" : "total"}`),
        ).toHaveTextContent(value);
      });
    }
  });

  it("renders without a caption during the additive rollout", async () => {
    render(
      <DataTable
        testId="orders-table"
        data={[ada]}
        columns={columns}
        emptyLabel="No orders"
        sort={null}
        onSortChange={vi.fn()}
      />,
    );

    const table = await screen.findByTestId("orders-table");
    expect(table).toBeVisible();
    expect(table).not.toHaveAccessibleName();
  });

  it("keeps each row test id with its record after a reorder", async () => {
    const { rerender } = renderTable([ada, grace]);

    expect(await screen.findByTestId("orders-table.row.ada")).toHaveTextContent("Ada");
    expect(screen.getByTestId("orders-table.row.grace")).toHaveTextContent("Grace");

    rerender(
      <DataTable
        testId="orders-table"
        caption={CAPTION}
        data={[grace, ada]}
        columns={columns}
        emptyLabel="No orders"
        sort={null}
        onSortChange={() => {}}
      />,
    );

    expect(screen.getByTestId("orders-table.row.ada")).toHaveTextContent("Ada");
    expect(screen.getByTestId("orders-table.row.grace")).toHaveTextContent("Grace");
  });

  it("renders the empty state with its own test id", async () => {
    renderTable([]);

    expect(await screen.findByTestId("orders-table.empty")).toHaveTextContent("No orders");
  });

  it("renders aria-sort from the sort prop and reports the next sort", async () => {
    const onSortChange = vi.fn();
    const { rerender } = renderTable(
      [ada, grace],
      { columnId: "name", direction: "asc" },
      onSortChange,
    );

    const nameHeader = within(await screen.findByTestId("orders-table")).getByRole("columnheader", {
      name: i18nName("data_table.name"),
    });
    expect(nameHeader).toHaveAttribute("aria-sort", "ascending");

    await userEvent.click(screen.getByTestId("orders-table.sort.name"));

    expect(onSortChange).toHaveBeenCalledWith({ columnId: "name", direction: "desc" });

    rerender(
      <DataTable
        testId="orders-table"
        caption={CAPTION}
        data={[ada, grace]}
        columns={columns}
        emptyLabel="No orders"
        sort={{ columnId: "name", direction: "desc" }}
        onSortChange={onSortChange}
      />,
    );

    const sortedName = within(screen.getByTestId("orders-table")).getByRole("columnheader", {
      name: i18nName("data_table.name"),
    });
    const sortedTotal = within(screen.getByTestId("orders-table")).getByRole("columnheader", {
      name: i18nName("data_table.total"),
    });
    expect(sortedName).toHaveAttribute("aria-sort", "descending");
    expect(sortedTotal).toHaveAttribute("aria-sort", "none");
  });
});
