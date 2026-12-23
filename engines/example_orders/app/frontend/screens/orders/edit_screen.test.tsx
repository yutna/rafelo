import "@testing-library/jest-dom/vitest";
import { I18nProvider } from "@design_system/i18n_provider";
import { render, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

const inertia = vi.hoisted(() => ({
  patch: vi.fn(),
  processing: false,
  setData: vi.fn(),
}));

vi.mock("@inertiajs/react", () => ({
  Link: ({ href, children }: { href: string; children: React.ReactNode }) => (
    <a href={href}>{children}</a>
  ),
  useForm: (data: Record<string, string>) => ({
    data,
    errors: {},
    processing: inertia.processing,
    setData: inertia.setData,
    transform: () => undefined,
    // Never invoke the synchronous onError callback: focus must come only
    // from the rendered server 303 errors prop (FE-13, #2000).
    patch: (_url: string, options?: { onError?: (errors: Record<string, string>) => void }) => {
      inertia.patch(_url, options);
    },
  }),
}));

import { OrdersEditScreen } from "./edit_screen";

const order = {
  id: "order-1",
  number: "O-1",
  customerName: "Ada",
  status: "paid",
  version: 2,
};

function screenElement(errors: Record<string, string>) {
  return (
    <I18nProvider locale="en" timeZone="UTC">
      <OrdersEditScreen
        order={order}
        updateHref="/en/example_orders/orders/order-1"
        showHref="/en/example_orders/orders/order-1"
        meta={{ formToken: "token" }}
        errors={errors}
      />
    </I18nProvider>
  );
}

function renderScreen(errors: Record<string, string> = {}) {
  return render(screenElement(errors));
}

function submit() {
  screen.getByTestId("example_orders.orders.edit.submit").closest("form")!.requestSubmit();
}

describe("OrdersEditScreen", () => {
  beforeEach(() => {
    inertia.patch.mockClear();
    inertia.setData.mockClear();
  });

  it("patches the edit and focuses the base error from the server 303", async () => {
    const view = renderScreen();

    expect(screen.queryByTestId("example_orders.orders.form.base-error")).not.toBeInTheDocument();
    submit();

    expect(inertia.patch).toHaveBeenCalledWith(
      "/en/example_orders/orders/order-1",
      expect.objectContaining({ onError: expect.any(Function) }),
    );
    expect(screen.queryByTestId("example_orders.orders.form.base-error")).not.toBeInTheDocument();
    view.rerender(screenElement({ base: "The order changed since you opened it." }));
    await waitFor(() =>
      expect(screen.getByTestId("example_orders.orders.form.base-error")).toHaveFocus(),
    );
    expect(screen.getByTestId("example_orders.orders.form.base-error")).toHaveTextContent(
      "The order changed since you opened it.",
    );
  });

  it("focuses the first invalid field from the server 303", async () => {
    const view = renderScreen();

    expect(
      screen.queryByTestId("example_orders.orders.form.customer.error"),
    ).not.toBeInTheDocument();
    submit();
    expect(
      screen.queryByTestId("example_orders.orders.form.customer.error"),
    ).not.toBeInTheDocument();

    view.rerender(screenElement({ customerName: "can't be blank" }));
    await waitFor(() =>
      expect(screen.getByTestId("example_orders.orders.form.customer")).toHaveFocus(),
    );
    expect(screen.getByTestId("example_orders.orders.form.customer.error")).toHaveTextContent(
      "can't be blank",
    );
  });
});
