import { createEvent, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

const inertia = vi.hoisted(() => ({
  errors: {} as Record<string, string>,
  post: vi.fn(),
  setData: vi.fn(),
  processing: false,
  callOnError: false,
}));

vi.mock("@inertiajs/react", async () => {
  const { useUiState } = await import("@core/lib/use_ui_state");

  return {
    Head: () => null,
    useForm: () => {
      const [state, updateErrors] = useUiState({ errors: {} as Record<string, string> });

      return {
        data: { email: "", password: "" },
        setData: inertia.setData,
        post: (url: string, options?: { onError?: (errors: Record<string, string>) => void }) => {
          inertia.post(url);
          updateErrors({ errors: { ...inertia.errors } });
          if (inertia.callOnError) options?.onError?.(inertia.errors);
        },
        processing: inertia.processing,
        errors: state.errors,
      };
    },
  };
});

import SignIn from "./new";

const props = {
  auth: { viewer: null },
  trace: { requestId: "request-1", traceId: "trace-1" },
  app: {
    name: "Rafelo",
    locale: "en",
    locales: ["en", "th"],
    localeHrefs: [
      { locale: "en", href: "/en/sign_in" },
      { locale: "th", href: "/th/sign_in" },
    ],
    homeHref: "/en",
    signInHref: "/en/sign_in",
    timeZone: "Asia/Bangkok",
  },
  nav: [],
  errors: {},
  data: { error: null, formHref: "/en/sign_in" },
  meta: {},
  query: {},
  pagination: null,
  can: {},
};

describe("SignIn page", () => {
  beforeEach(() => {
    inertia.errors = {};
    inertia.processing = false;
    inertia.callOnError = false;
    inertia.post.mockClear();
    inertia.setData.mockClear();
  });

  it("submits through Inertia to the URL from props", () => {
    render(<SignIn {...props} />);

    fireEvent.submit(screen.getByTestId("signin.submit").closest("form") as HTMLFormElement);

    expect(inertia.post).toHaveBeenCalledWith("/en/sign_in");
  });

  it("does not submit again while the form is processing", () => {
    inertia.processing = true;
    render(<SignIn {...props} />);

    fireEvent.submit(screen.getByTestId("signin.submit").closest("form") as HTMLFormElement);

    expect(inertia.post).not.toHaveBeenCalled();
  });

  it("focuses the server error summary from form.errors after a failed submit", async () => {
    inertia.callOnError = false;
    render(<SignIn {...props} />);
    inertia.errors = { base: "Wrong email or password" };

    fireEvent.submit(screen.getByTestId("signin.submit").closest("form") as HTMLFormElement);

    await waitFor(() => expect(screen.getByTestId("signin.error")).toHaveFocus());
    expect(screen.getByTestId("signin.error")).toHaveTextContent("Wrong email or password");
  });

  it("renders a flash error from errors.base after a redirect", () => {
    render(<SignIn {...props} errors={{ base: "Email or password is incorrect." }} />);

    expect(screen.getByTestId("signin.error")).toHaveTextContent("Email or password is incorrect.");
  });

  it("renders and focuses a submitted form field error", async () => {
    inertia.callOnError = false;
    render(<SignIn {...props} />);
    inertia.errors = { email: "can't be blank" };

    expect(screen.queryByTestId("signin.email.error")).not.toBeInTheDocument();
    fireEvent.submit(screen.getByTestId("signin.submit").closest("form") as HTMLFormElement);

    await waitFor(() => expect(screen.getByTestId("signin.email")).toHaveFocus());
    expect(screen.getByTestId("signin.email.error")).toHaveTextContent("can't be blank");
  });

  it("refocuses the summary when the same server error repeats", async () => {
    inertia.callOnError = false;
    render(<SignIn {...props} />);
    inertia.errors = { base: "Wrong email or password" };

    fireEvent.submit(screen.getByTestId("signin.submit").closest("form") as HTMLFormElement);
    await waitFor(() => expect(screen.getByTestId("signin.error")).toHaveFocus());

    screen.getByTestId("signin.submit").focus();
    fireEvent.submit(screen.getByTestId("signin.submit").closest("form") as HTMLFormElement);

    await waitFor(() => expect(screen.getByTestId("signin.error")).toHaveFocus());
  });

  it("prevents the native submit so credentials never reach the query string", () => {
    render(<SignIn {...props} />);

    const form = screen.getByTestId("signin.submit").closest("form") as HTMLFormElement;
    const event = createEvent.submit(form);
    fireEvent(form, event);

    expect(event.defaultPrevented).toBe(true);
  });
});
