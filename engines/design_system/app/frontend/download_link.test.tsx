import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { DownloadLink } from "./download_link";

describe("DownloadLink", () => {
  it("renders a plain anchor with its test id and download name", () => {
    render(
      <DownloadLink testId="orders.download" href="/en/orders/exports/1" download="orders.csv">
        Download orders.csv
      </DownloadLink>,
    );

    const link = screen.getByTestId("orders.download");
    expect(link.tagName).toBe("A");
    expect(link).toHaveAttribute("href", "/en/orders/exports/1");
    expect(link).toHaveAttribute("download", "orders.csv");
    expect(link).toHaveClass("text-primary");
  });

  it("omits the download attribute when no filename is given", () => {
    render(
      <DownloadLink testId="orders.download" href="/en/orders/exports/1">
        Download
      </DownloadLink>,
    );

    expect(screen.getByTestId("orders.download")).not.toHaveAttribute("download");
  });

  it("does not render an unsafe URL as a link", () => {
    render(
      <DownloadLink testId="unsafe.download" href={"javascript:alert(1)"}>
        Unsafe
      </DownloadLink>,
    );

    const link = screen.getByTestId("unsafe.download");
    expect(link.tagName).toBe("SPAN");
    expect(link).not.toHaveAttribute("href");
  });
});
