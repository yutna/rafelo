import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";

import { catalogText, i18nName } from "./internal/test_i18n";
import { Pagination } from "./pagination";

function pageStatus(page: number, pages: number): string {
  return catalogText("en", "pagination.page_of")
    .replaceAll("{{page}}", String(page))
    .replaceAll("{{pages}}", String(pages));
}

describe("Pagination", () => {
  it("renders the label and the offset status from the first render", () => {
    const label = i18nName("pagination.label");
    render(
      <Pagination
        testId="orders.pagination"
        label={label}
        previousLabel="Previous"
        nextLabel="Next"
        page={2}
        perPage={10}
        total={50}
        onPageChange={() => {}}
      />,
    );

    expect(screen.getByRole("navigation", { name: i18nName("pagination.label") })).toBeVisible();
    expect(screen.getByTestId("orders.pagination.status")).toHaveTextContent(pageStatus(2, 5));
  });

  it("changes page and keeps focus at a boundary", async () => {
    const onPageChange = vi.fn();
    const { rerender } = render(
      <Pagination
        testId="orders.pagination"
        label="Orders pages"
        previousLabel="Previous"
        nextLabel="Next"
        page={2}
        perPage={10}
        total={50}
        onPageChange={onPageChange}
      />,
    );

    await userEvent.click(screen.getByTestId("orders.pagination.next"));
    expect(onPageChange).toHaveBeenLastCalledWith(3);

    rerender(
      <Pagination
        testId="orders.pagination"
        label="Orders pages"
        previousLabel="Previous"
        nextLabel="Next"
        page={3}
        perPage={10}
        total={50}
        onPageChange={onPageChange}
      />,
    );
    expect(screen.getByTestId("orders.pagination.status")).toHaveTextContent(pageStatus(3, 5));

    rerender(
      <Pagination
        testId="orders.pagination"
        label="Orders pages"
        previousLabel="Previous"
        nextLabel="Next"
        page={5}
        perPage={10}
        total={50}
        onPageChange={onPageChange}
      />,
    );
    const next = screen.getByTestId("orders.pagination.next");
    await userEvent.click(next);

    expect(next).toHaveAttribute("aria-disabled", "true");
    expect(next).toHaveFocus();
    expect(onPageChange).toHaveBeenCalledTimes(1);
  });

  it("renders the cursor kind with its status and hrefs", async () => {
    const onNavigate = vi.fn();
    const { rerender } = render(
      <Pagination
        kind="cursor"
        testId="orders.pagination"
        label="Orders pages"
        previousLabel="Previous"
        nextLabel="Next"
        previousHref={null}
        nextHref="/en/orders?cursor=2"
        onNavigate={onNavigate}
        status="Next page"
      />,
    );

    expect(screen.getByTestId("orders.pagination.status")).toHaveTextContent("Next page");
    expect(screen.getByTestId("orders.pagination.previous")).toHaveAttribute(
      "aria-disabled",
      "true",
    );

    await userEvent.click(screen.getByTestId("orders.pagination.next"));
    expect(onNavigate).toHaveBeenCalledWith("/en/orders?cursor=2");

    rerender(
      <Pagination
        kind="cursor"
        testId="orders.pagination"
        label="Orders pages"
        previousLabel="Previous"
        nextLabel="Next"
        previousHref="/en/orders"
        nextHref="/en/orders?cursor=3"
        onNavigate={onNavigate}
        status="Previous page"
      />,
    );
    expect(screen.getByTestId("orders.pagination.status")).toHaveTextContent("Previous page");
  });
});
