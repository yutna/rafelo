import { act, render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";

const reporter = vi.hoisted(() => vi.fn());

vi.mock("./report_client_error", () => ({ reportClientError: reporter }));

import { RootBoundary } from "./root_boundary";

function Broken(): never {
  throw new Error("boom");
}

let shouldThrow = true;

function Switchable() {
  if (shouldThrow) {
    throw new Error("boom");
  }
  return <p data-testid="recovered">Recovered</p>;
}

function navigate(url: string, homeHref: string, type = "visit") {
  act(() => {
    document.dispatchEvent(
      new CustomEvent("inertia:navigate", {
        detail: {
          type,
          page: {
            url,
            props: {
              trace: { requestId: "request-2", traceId: "trace-2" },
              app: {
                name: "Rafelo",
                locale: "th",
                locales: ["en", "th"],
                localeHrefs: [
                  { locale: "en", href: "/en/orders" },
                  { locale: "th", href: "/th/orders" },
                ],
                homeHref,
                signInHref: "/th/sign_in",
                timeZone: "Asia/Bangkok",
              },
            },
          },
        },
      }),
    );
  });
}

describe("RootBoundary", () => {
  afterEach(() => {
    reporter.mockClear();
    shouldThrow = true;
    vi.restoreAllMocks();
  });

  it("renders the shared error state and reports a shell failure", () => {
    vi.spyOn(console, "error").mockImplementation(() => {});

    render(
      <RootBoundary
        pageUrl="/en"
        trace={{ requestId: "request-1", traceId: "trace-1" }}
        homeHref="/en"
      >
        <Broken />
      </RootBoundary>,
    );

    const alert = screen.getByTestId("app.root_error");
    expect(alert).toHaveAttribute("role", "alert");
    expect(alert).toHaveTextContent("request-1");
    const title = screen.getByTestId("app.root_error.title");
    expect(title.tagName).toBe("H1");
    expect(screen.getByTestId("app.root_error.home")).toHaveAttribute("href", "/en");
    expect(reporter).toHaveBeenCalledTimes(1);
  });

  it("resets the boundary when the page URL changes", () => {
    vi.spyOn(console, "error").mockImplementation(() => {});

    const { rerender } = render(
      <RootBoundary pageUrl="/en" homeHref="/en">
        <Broken />
      </RootBoundary>,
    );
    expect(screen.getByTestId("app.root_error")).toBeVisible();

    rerender(
      <RootBoundary pageUrl="/en/orders" homeHref="/en">
        <p data-testid="recovered">Recovered</p>
      </RootBoundary>,
    );

    expect(screen.getByTestId("recovered")).toBeVisible();
    expect(screen.queryByTestId("app.root_error")).not.toBeInTheDocument();
  });

  it("follows a client visit for the home link and trace", () => {
    vi.spyOn(console, "error").mockImplementation(() => {});

    render(
      <RootBoundary
        pageUrl="/en/orders"
        trace={{ requestId: "request-1", traceId: "trace-1" }}
        homeHref="/en"
      >
        <Broken />
      </RootBoundary>,
    );
    expect(screen.getByTestId("app.root_error.home")).toHaveAttribute("href", "/en");

    navigate("/th/orders", "/th");

    const alert = screen.getByTestId("app.root_error");
    expect(screen.getByTestId("app.root_error.home")).toHaveAttribute("href", "/th");
    expect(alert).toHaveTextContent("request-2");
  });

  it("resets the boundary when a client visit changes the URL", () => {
    vi.spyOn(console, "error").mockImplementation(() => {});

    render(
      <RootBoundary pageUrl="/en/orders" homeHref="/en">
        <Switchable />
      </RootBoundary>,
    );
    expect(screen.getByTestId("app.root_error")).toBeVisible();

    shouldThrow = false;
    navigate("/th/orders", "/th");

    expect(screen.getByTestId("recovered")).toBeVisible();
    expect(screen.queryByTestId("app.root_error")).not.toBeInTheDocument();
  });

  it("does not render an unsafe home link", () => {
    vi.spyOn(console, "error").mockImplementation(() => {});

    render(
      <RootBoundary pageUrl="/en" homeHref={"javascript:alert(1)"}>
        <Broken />
      </RootBoundary>,
    );

    expect(screen.queryByTestId("app.root_error.home")).not.toBeInTheDocument();
  });
});
