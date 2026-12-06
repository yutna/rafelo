import "@testing-library/jest-dom/vitest";
import { I18nProvider } from "@design_system/i18n_provider";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

const inertia = vi.hoisted(() => ({
  errors: {} as Record<string, string>,
  patch: vi.fn(),
  processing: false,
  setData: vi.fn(),
}));

vi.mock("@inertiajs/react", async () => {
  const { useUiState } = await import("@core/lib/use_ui_state");

  return {
    Link: ({ href, children }: { href: string; children: React.ReactNode }) => (
      <a href={href}>{children}</a>
    ),
    useForm: (data: Record<string, string>) => {
      const [state, updateErrors] = useUiState({ errors: {} as Record<string, string> });

      return {
        data,
        errors: state.errors,
        processing: inertia.processing,
        setData: inertia.setData,
        transform: () => undefined,
        patch: (_url: string, options?: { onError?: (errors: Record<string, string>) => void }) => {
          inertia.patch(_url, options);
          updateErrors({ errors: { ...inertia.errors } });
          options?.onError?.(inertia.errors);
        },
      };
    },
  };
});

import { OrdersEditScreen } from "./edit_screen";

const order = {
  id: "order-1",
  number: "O-1",
  customerName: "Ada",
  status: "paid",
  version: 2,
};

function renderScreen(errors: Record<string, string> = {}) {
  render(
    <I18nProvider locale="en" timeZone="UTC">
      <OrdersEditScreen
        order={order}
        updateHref="/en/example_orders/orders/order-1"
        showHref="/en/example_orders/orders/order-1"
        meta={{ formToken: "token" }}
        errors={errors}
      />
    </I18nProvider>,
  );
}

function submit() {
  fireEvent.submit(screen.getByTestId("example_orders.orders.edit.submit").closest("form")!);
}

describe("OrdersEditScreen", () => {
  beforeEach(() => {
    inertia.errors = {};
    inertia.patch.mockClear();
    inertia.setData.mockClear();
  });

  it("patches the edit and focuses the base error from form.errors", async () => {
    renderScreen();
    inertia.errors = { base: "The order changed since you opened it." };

    expect(screen.queryByTestId("example_orders.orders.form.base-error")).not.toBeInTheDocument();
    submit();

    expect(inertia.patch).toHaveBeenCalledWith(
      "/en/example_orders/orders/order-1",
      expect.objectContaining({ onError: expect.any(Function) }),
    );
    await waitFor(() =>
      expect(screen.getByTestId("example_orders.orders.form.base-error")).toHaveFocus(),
    );
    expect(screen.getByTestId("example_orders.orders.form.base-error")).toHaveTextContent(
      "The order changed since you opened it.",
    );
  });

  it("focuses the first invalid field from form.errors", async () => {
    renderScreen();
    inertia.errors = { customerName: "can't be blank" };

    expect(
      screen.queryByTestId("example_orders.orders.form.customer.error"),
    ).not.toBeInTheDocument();
    submit();

    await waitFor(() =>
      expect(screen.getByTestId("example_orders.orders.form.customer")).toHaveFocus(),
    );
    expect(screen.getByTestId("example_orders.orders.form.customer.error")).toHaveTextContent(
      "can't be blank",
    );
  });
});
