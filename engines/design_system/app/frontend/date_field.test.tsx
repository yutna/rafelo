import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { afterEach, describe, expect, it, vi } from "vitest";

import { DateField } from "./date_field";
import { focusFirstError } from "./focus_first_error";
import { I18nProvider } from "./i18n_provider";
import { catalogText } from "./internal/test_i18n";

afterEach(() => {
  vi.useRealTimers();
});

// The empty field opens on the current month (clamped to the fixture's
// window); walk to the fixture's month through the calendar's own buttons so
// the test does not depend on today. The walk is bounded by the calendar's min
// and max, which disable the previous/next buttons at the window's edges,
// never by a fixed click count.
async function showCalendarMonth(testId: string, target: string): Promise<void> {
  while (!screen.queryByTestId(target)) {
    const button = screen.getByTestId(`${testId}.calendar.previous`) as HTMLButtonElement;
    if (button.disabled) break;
    await userEvent.click(button);
  }
  while (!screen.queryByTestId(target)) {
    const button = screen.getByTestId(`${testId}.calendar.next`) as HTMLButtonElement;
    if (button.disabled) break;
    await userEvent.click(button);
  }
  await screen.findByTestId(target);
}

describe("DateField", () => {
  it("renders the value in the locale calendar", () => {
    render(
      <I18nProvider locale="th" timeZone="Asia/Bangkok">
        <DateField
          testId="appointment"
          label="Date"
          value="2026-11-11"
          min="2026-01-01"
          max="2026-12-31"
          onChange={() => {}}
        />
      </I18nProvider>,
    );

    expect(screen.getByTestId("appointment.year")).toHaveTextContent("2569");
    expect(screen.getByTestId("appointment.month")).toHaveTextContent("11");
    expect(screen.getByTestId("appointment.day")).toHaveTextContent("11");
  });

  it("keeps the displayed value in sync when the props change", () => {
    const { rerender } = render(
      <I18nProvider locale="en" timeZone="UTC">
        <DateField
          testId="date"
          label="Date"
          value="2026-11-11"
          min="2026-01-01"
          max="2026-12-31"
          onChange={() => {}}
        />
      </I18nProvider>,
    );

    rerender(
      <I18nProvider locale="en" timeZone="UTC">
        <DateField
          testId="date"
          label="Date"
          value="2026-12-25"
          min="2026-01-01"
          max="2026-12-31"
          onChange={() => {}}
        />
      </I18nProvider>,
    );

    expect(screen.getByTestId("date.year")).toHaveTextContent("2026");
    expect(screen.getByTestId("date.month")).toHaveTextContent("12");
    expect(screen.getByTestId("date.day")).toHaveTextContent("25");
  });

  it("submits Gregorian ISO even under the Buddhist calendar", () => {
    const onChange = vi.fn();
    render(
      <form data-testid="date-form">
        <I18nProvider locale="th" timeZone="Asia/Bangkok">
          <DateField
            testId="date"
            label="Date"
            name="date"
            value="2026-11-11"
            min="2026-01-01"
            max="2026-12-31"
            onChange={onChange}
          />
        </I18nProvider>
      </form>,
    );

    const form = screen.getByTestId("date-form") as HTMLFormElement;
    expect((form.elements.namedItem("date") as HTMLInputElement).value).toBe("2026-11-11");
  });

  it("keeps two fields on one page apart", () => {
    render(
      <I18nProvider locale="en" timeZone="UTC">
        <DateField
          testId="start"
          label="Start"
          value="2026-11-11"
          min="2026-01-01"
          max="2026-12-31"
          onChange={() => {}}
        />
        <DateField
          testId="end"
          label="End"
          value="2026-11-12"
          min="2026-01-01"
          max="2026-12-31"
          onChange={() => {}}
        />
      </I18nProvider>,
    );

    expect(screen.getByTestId("start.day")).toHaveTextContent("11");
    expect(screen.getByTestId("end.day")).toHaveTextContent("12");
  });

  it("edits one of two fields without changing the other", async () => {
    const startChange = vi.fn();
    const endChange = vi.fn();
    render(
      <I18nProvider locale="en" timeZone="UTC">
        <DateField
          testId="start"
          label="Start"
          value="2026-11-11"
          min="2026-01-01"
          max="2026-12-31"
          onChange={startChange}
        />
        <DateField
          testId="end"
          label="End"
          value="2026-11-12"
          min="2026-01-01"
          max="2026-12-31"
          onChange={endChange}
        />
      </I18nProvider>,
    );

    await typeDate("start", { year: "2026", month: "12", day: "25" });
    await userEvent.click(document.body);

    await waitFor(() => expect(startChange).toHaveBeenCalledWith("2026-12-25"));
    expect(endChange).not.toHaveBeenCalled();
    expect(screen.getByTestId("start.day")).toHaveTextContent("25");
    expect(screen.getByTestId("end.day")).toHaveTextContent("12");
  });

  it("commits exactly one change for a typed date", async () => {
    const onChange = vi.fn();
    render(
      <I18nProvider locale="en" timeZone="UTC">
        <DateField
          testId="date"
          label="Date"
          value="2026-11-11"
          min="2026-01-01"
          max="2026-12-31"
          onChange={onChange}
        />
      </I18nProvider>,
    );

    await typeDate("date", { year: "2026", month: "12", day: "25" });
    await userEvent.click(document.body);

    await waitFor(() => expect(onChange).toHaveBeenCalledWith("2026-12-25"));
    expect(onChange).toHaveBeenCalledTimes(1);
  });

  async function typeDate(testId: string, parts: { year: string; month: string; day: string }) {
    await userEvent.click(screen.getByTestId(`${testId}.year`));
    await userEvent.keyboard(parts.year);
    await userEvent.click(screen.getByTestId(`${testId}.month`));
    await userEvent.keyboard(parts.month);
    await userEvent.click(screen.getByTestId(`${testId}.day`));
    await userEvent.keyboard(parts.day);
  }

  it("converts a typed Buddhist Era entry to ISO Gregorian", async () => {
    const onChange = vi.fn();
    render(
      <I18nProvider locale="th" timeZone="Asia/Bangkok">
        <DateField
          testId="date"
          label="Date"
          value=""
          min="2026-01-01"
          max="2026-12-31"
          onChange={onChange}
        />
      </I18nProvider>,
    );

    await typeDate("date", { year: "2569", month: "11", day: "12" });
    await userEvent.click(document.body);

    await waitFor(() => expect(onChange).toHaveBeenLastCalledWith("2026-11-12"));
    expect(onChange).not.toHaveBeenCalledWith("1483-11-12");
  });

  it("refuses a Gregorian year typed under the Buddhist calendar", async () => {
    const onChange = vi.fn();
    render(
      <I18nProvider locale="th" timeZone="Asia/Bangkok">
        <DateField
          testId="date"
          label="Date"
          value=""
          min="2026-01-01"
          max="2026-12-31"
          onChange={onChange}
        />
      </I18nProvider>,
    );

    await typeDate("date", { year: "2026", month: "11", day: "11" });
    await userEvent.click(document.body);
    await new Promise((resolve) => setTimeout(resolve, 0));

    expect(onChange).not.toHaveBeenCalled();
  });

  it("refuses an impossible typed date", async () => {
    const onChange = vi.fn();
    render(
      <I18nProvider locale="th" timeZone="Asia/Bangkok">
        <DateField
          testId="date"
          label="Date"
          value="2026-11-11"
          min="2026-01-01"
          max="2026-12-31"
          onChange={onChange}
        />
      </I18nProvider>,
    );

    await userEvent.click(screen.getByTestId("date.month"));
    await userEvent.keyboard("02");
    await userEvent.click(screen.getByTestId("date.day"));
    await userEvent.keyboard("31");
    await userEvent.click(document.body);

    await waitFor(() => expect(screen.getByTestId("date.day")).toHaveTextContent("11"));
    expect(onChange).not.toHaveBeenCalled();
  });

  it("commits a corrected value after an impossible entry", async () => {
    const onChange = vi.fn();
    render(
      <I18nProvider locale="en" timeZone="UTC">
        <DateField
          testId="date"
          label="Date"
          value="2026-11-11"
          min="2026-01-01"
          max="2026-12-31"
          onChange={onChange}
        />
      </I18nProvider>,
    );

    await userEvent.click(screen.getByTestId("date.month"));
    await userEvent.keyboard("02");
    await userEvent.click(screen.getByTestId("date.day"));
    await userEvent.keyboard("31");
    await userEvent.click(screen.getByTestId("date.day"));
    await userEvent.keyboard("{Backspace}{Backspace}12");
    await userEvent.click(document.body);

    await waitFor(() => expect(onChange).toHaveBeenCalledWith("2026-02-12"));
  });

  it("does not submit a changed date when a segment is cleared", async () => {
    const onChange = vi.fn();
    render(
      <I18nProvider locale="en" timeZone="UTC">
        <DateField
          testId="date"
          label="Date"
          value="2026-11-11"
          min="2026-01-01"
          max="2026-12-31"
          onChange={onChange}
        />
      </I18nProvider>,
    );

    await userEvent.click(screen.getByTestId("date.day"));
    await userEvent.keyboard("{Backspace}{Backspace}");
    await userEvent.click(document.body);

    expect(onChange).not.toHaveBeenCalled();
    expect(screen.getByTestId("date.day")).toHaveTextContent("11");
  });

  it("keeps keyboard focus on the next control after an invalid entry", async () => {
    render(
      <I18nProvider locale="en" timeZone="UTC">
        <DateField
          testId="date"
          label="Date"
          value="2026-11-11"
          min="2026-01-01"
          max="2026-12-31"
          onChange={() => {}}
        />
        <button type="button" data-testid="after">
          After
        </button>
      </I18nProvider>,
    );

    await userEvent.click(screen.getByTestId("date.day"));
    await userEvent.keyboard("{Backspace}{Backspace}");
    await userEvent.click(screen.getByTestId("after"));

    await waitFor(() => expect(screen.getByTestId("after")).toHaveFocus());
  });

  it("selects a calendar date after an empty-field reset", async () => {
    const onChange = vi.fn();
    render(
      <I18nProvider locale="th" timeZone="Asia/Bangkok">
        <DateField
          testId="date"
          label="Date"
          value=""
          min="2026-01-01"
          max="2026-12-31"
          onChange={onChange}
        />
      </I18nProvider>,
    );

    await userEvent.click(screen.getByTestId("date.year"));
    await userEvent.keyboard("2026");
    await userEvent.click(document.body);
    await userEvent.click(screen.getByTestId("date.calendar"));
    await showCalendarMonth("date", "date.calendar.2026-11-12");
    await userEvent.click(screen.getByTestId("date.calendar.2026-11-12"));

    expect(onChange).toHaveBeenLastCalledWith("2026-11-12");
  });

  it("walks more than two years of months through the calendar's own bounds", async () => {
    const onChange = vi.fn();
    // A far-future "today" with a max more than 24 months after the target:
    // the walk must reach 2026-11-12 through the disabled edges, not a fixed
    // click count (this window is 2026-01-01..2028-12-31).
    vi.setSystemTime(new Date("2030-06-15T12:00:00Z"));
    render(
      <I18nProvider locale="en" timeZone="UTC">
        <DateField
          testId="future"
          label="Date"
          value=""
          min="2026-01-01"
          max="2028-12-31"
          onChange={onChange}
        />
      </I18nProvider>,
    );

    await userEvent.click(screen.getByTestId("future.calendar"));
    await showCalendarMonth("future", "future.calendar.2026-11-12");
    await userEvent.click(screen.getByTestId("future.calendar.2026-11-12"));

    expect(onChange).toHaveBeenLastCalledWith("2026-11-12");
  });

  it("rejects an invalid min or max", () => {
    expect(() =>
      render(
        <I18nProvider locale="en" timeZone="UTC">
          <DateField
            testId="date"
            label="Date"
            value="2026-11-11"
            min="not-a-date"
            max="2026-12-31"
            onChange={() => {}}
          />
        </I18nProvider>,
      ),
    ).toThrow("valid ISO min and max");
  });

  it("rejects min after max", () => {
    expect(() =>
      render(
        <I18nProvider locale="en" timeZone="UTC">
          <DateField
            testId="date"
            label="Date"
            value="2026-11-11"
            min="2026-12-31"
            max="2026-01-01"
            onChange={() => {}}
          />
        </I18nProvider>,
      ),
    ).toThrow("valid ISO min and max");
  });

  it("gives each segment a unique test id and names the calendar buttons", async () => {
    render(
      <I18nProvider locale="en" timeZone="UTC">
        <DateField
          testId="date"
          label="Date"
          value="2026-11-11"
          min="2026-01-01"
          max="2026-12-31"
          onChange={() => {}}
        />
      </I18nProvider>,
    );

    const ids = screen
      .getAllByTestId(/^date\.(year|month|day|literal)/)
      .map((element) => element.getAttribute("data-testid"));
    expect(new Set(ids).size).toBe(ids.length);
    expect(screen.getByTestId("date.year")).toHaveTextContent("2026");
    expect(screen.getAllByTestId(/^date\.literal/)).toHaveLength(2);

    await userEvent.click(screen.getByTestId("date.calendar"));
    expect(await screen.findByTestId("date.calendar.previous")).toHaveAccessibleName(
      catalogText("en", "date_field.previous_month"),
    );
    expect(screen.getByTestId("date.calendar.next")).toHaveAccessibleName(
      catalogText("en", "date_field.next_month"),
    );
  });

  it("translates the calendar button names", async () => {
    render(
      <I18nProvider locale="th" timeZone="Asia/Bangkok">
        <DateField
          testId="date"
          label="Date"
          value="2026-11-11"
          min="2026-01-01"
          max="2026-12-31"
          onChange={() => {}}
        />
      </I18nProvider>,
    );

    await userEvent.click(screen.getByTestId("date.calendar"));
    expect(await screen.findByTestId("date.calendar.previous")).toHaveAccessibleName(
      catalogText("th", "date_field.previous_month"),
    );
    expect(screen.getByTestId("date.calendar.next")).toHaveAccessibleName(
      catalogText("th", "date_field.next_month"),
    );
  });

  it("rejects an impossible calendar date", () => {
    render(
      <I18nProvider locale="en" timeZone="UTC">
        <DateField
          testId="date"
          label="Date"
          value="2026-02-31"
          min="2026-01-01"
          max="2026-12-31"
          onChange={() => {}}
        />
      </I18nProvider>,
    );

    expect(screen.getByTestId("date.year")).toHaveTextContent("yyyy");
    expect(screen.getByTestId("date.month")).toHaveTextContent("mm");
    expect(screen.getByTestId("date.day")).toHaveTextContent("dd");
  });

  it("marks the date field invalid, shows its error and receives focus on a failed submit", () => {
    render(
      <I18nProvider locale="en" timeZone="UTC">
        <DateField
          testId="date"
          label="Date"
          value="2026-11-11"
          min="2026-01-01"
          max="2026-12-31"
          onChange={() => {}}
          isRequired
          error="Pick a date"
        />
      </I18nProvider>,
    );

    const invalid = screen.getByTestId("date.month");
    expect(invalid).toHaveAttribute("aria-invalid", "true");
    expect(screen.getByTestId("date.day")).toHaveAttribute("aria-invalid", "true");
    expect(screen.getByTestId("date.error")).toHaveTextContent("Pick a date");
    expect(screen.getByTestId("date.year").closest("[data-required]")).not.toBeNull();

    focusFirstError();

    expect(invalid).toHaveFocus();
  });

  it("leaves the date field valid without an error", () => {
    render(
      <I18nProvider locale="en" timeZone="UTC">
        <DateField
          testId="date"
          label="Date"
          value="2026-11-11"
          min="2026-01-01"
          max="2026-12-31"
          onChange={() => {}}
        />
      </I18nProvider>,
    );

    expect(screen.getByTestId("date.year")).not.toHaveAttribute("aria-invalid");
    expect(screen.getByTestId("date.month")).not.toHaveAttribute("aria-invalid");
    expect(screen.getByTestId("date.day")).not.toHaveAttribute("aria-invalid");
    expect(screen.queryByTestId("date.error")).toBeNull();
  });

  it("lets a form submit with an empty required date field", () => {
    const onSubmit = vi.fn((event: React.FormEvent<HTMLFormElement>) => event.preventDefault());
    render(
      <form onSubmit={onSubmit}>
        <I18nProvider locale="en" timeZone="UTC">
          <DateField
            testId="date"
            label="Date"
            name="date"
            value=""
            min="2026-01-01"
            max="2026-12-31"
            onChange={() => {}}
            isRequired
          />
        </I18nProvider>
        <button type="submit" data-testid="save">
          Save
        </button>
      </form>,
    );

    const form = screen.getByTestId("save").closest("form") as HTMLFormElement;
    form.requestSubmit();

    expect(onSubmit).toHaveBeenCalledTimes(1);
    expect(screen.getByTestId("date.year").closest("[data-required]")).not.toBeNull();
  });
});
