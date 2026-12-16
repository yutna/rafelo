import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";

import { ComboBox } from "./combobox";
import { focusFirstError } from "./focus_first_error";
import { Menu } from "./menu";
import { Select } from "./select";
import { Tabs } from "./tabs";
import { TextField } from "./text_field";

const items = [
  { id: "open", label: "Open" },
  { id: "paid", label: "Paid" },
];

describe("design-system primitives", () => {
  it("selects an option from the select and shows its label when uncontrolled", async () => {
    const onSelectionChange = vi.fn();
    render(
      <Select testId="status" label="Status" items={items} onSelectionChange={onSelectionChange} />,
    );

    await userEvent.click(screen.getByTestId("status"));
    await userEvent.click(await screen.findByTestId("status.option.paid"));

    expect(onSelectionChange).toHaveBeenCalledWith("paid");
    expect(screen.getByTestId("status")).toHaveTextContent("Paid");
  });

  it("shows the controlled selection in the select", () => {
    render(<Select testId="status" label="Status" items={items} selectedKey="open" />);

    expect(screen.getByTestId("status")).toHaveTextContent("Open");
  });

  it("marks the select required and invalid on its trigger, shows its error and receives focus on a failed submit", () => {
    render(
      <Select testId="status" label="Status" items={items} isRequired error="Choose a status" />,
    );

    const trigger = screen.getByTestId("status");
    expect(trigger).toHaveAttribute("aria-required", "true");
    expect(trigger).toHaveAttribute("aria-invalid", "true");
    expect(trigger).not.toHaveAttribute("required");
    expect(screen.getByTestId("status.error")).toHaveTextContent("Choose a status");

    focusFirstError();

    expect(trigger).toHaveFocus();
  });

  it("leaves the select valid and not required without an error", () => {
    render(<Select testId="status" label="Status" items={items} />);

    const trigger = screen.getByTestId("status");
    expect(trigger).not.toHaveAttribute("aria-invalid");
    expect(trigger).not.toHaveAttribute("aria-required");
    expect(screen.queryByTestId("status.error")).toBeNull();
  });

  it("runs the chosen menu action", async () => {
    const onAction = vi.fn();
    render(<Menu testId="actions" label="Actions" items={items} onAction={onAction} />);

    await userEvent.click(screen.getByTestId("actions"));
    await userEvent.click(await screen.findByTestId("actions.item.open"));

    expect(onAction).toHaveBeenCalledWith("open");
  });

  it("selects an option from the combobox and shows its label when uncontrolled", async () => {
    const onSelectionChange = vi.fn();
    render(
      <ComboBox testId="owner" label="Owner" items={items} onSelectionChange={onSelectionChange} />,
    );

    await userEvent.click(screen.getByTestId("owner.toggle"));
    await userEvent.click(await screen.findByTestId("owner.option.open"));

    expect(onSelectionChange).toHaveBeenCalledWith("open");
    expect(screen.getByTestId("owner")).toHaveValue("Open");
  });

  it("shows the controlled selection in the combobox", () => {
    render(<ComboBox testId="owner" label="Owner" items={items} selectedKey="paid" />);

    expect(screen.getByTestId("owner")).toHaveValue("Paid");
  });

  it("marks the combobox invalid, shows its error and receives focus on a failed submit", () => {
    render(
      <ComboBox testId="owner" label="Owner" items={items} isRequired error="Pick an owner" />,
    );

    expect(screen.getByTestId("owner")).toHaveAttribute("aria-invalid", "true");
    expect(screen.getByTestId("owner.error")).toHaveTextContent("Pick an owner");
    expect(screen.getByTestId("owner").closest("[data-required]")).not.toBeNull();

    focusFirstError();

    expect(screen.getByTestId("owner")).toHaveFocus();
  });

  it("leaves the combobox valid without an error", () => {
    render(<ComboBox testId="owner" label="Owner" items={items} />);

    expect(screen.getByTestId("owner")).not.toHaveAttribute("aria-invalid");
    expect(screen.queryByTestId("owner.error")).toBeNull();
  });

  it("lets a form submit with empty required fields so the form model and server decide", () => {
    const onSubmit = vi.fn((event: React.FormEvent<HTMLFormElement>) => event.preventDefault());
    render(
      <form onSubmit={onSubmit}>
        <TextField testId="customer" label="Customer" name="customerName" isRequired />
        <Select testId="status" label="Status" items={items} isRequired />
        <ComboBox testId="owner" label="Owner" items={items} isRequired />
        <button type="submit" data-testid="save">
          Save
        </button>
      </form>,
    );

    const form = screen.getByTestId("save").closest("form") as HTMLFormElement;
    form.requestSubmit();

    expect(onSubmit).toHaveBeenCalledTimes(1);
    expect(screen.getByTestId("customer")).toHaveAttribute("aria-required", "true");
    expect(screen.getByTestId("customer")).not.toHaveAttribute("required");
    expect(screen.getByTestId("owner")).toHaveAttribute("aria-required", "true");
    expect(screen.getByTestId("status")).toHaveAttribute("aria-required", "true");
    expect(screen.getByTestId("status")).not.toHaveAttribute("required");
  });

  it("reports the selected tab and renders its panel", async () => {
    const onSelectionChange = vi.fn();
    const { rerender } = render(
      <Tabs
        testId="sections"
        label="Sections"
        tabs={[
          { id: "one", label: "One", content: "First" },
          { id: "two", label: "Two", content: "Second" },
        ]}
        selectedKey="one"
        onSelectionChange={onSelectionChange}
      />,
    );

    expect(screen.getByTestId("sections.panel.one")).toHaveTextContent("First");

    await userEvent.click(screen.getByTestId("sections.tab.two"));

    expect(onSelectionChange).toHaveBeenCalledWith("two");

    rerender(
      <Tabs
        testId="sections"
        label="Sections"
        tabs={[
          { id: "one", label: "One", content: "First" },
          { id: "two", label: "Two", content: "Second" },
        ]}
        selectedKey="two"
        onSelectionChange={onSelectionChange}
      />,
    );

    expect(screen.getByTestId("sections.panel.two")).toHaveTextContent("Second");
  });

  it("selects the first tab when no selectedKey is supplied", () => {
    render(
      <Tabs
        testId="sections"
        label="Sections"
        tabs={[
          { id: "one", label: "One", content: "First" },
          { id: "two", label: "Two", content: "Second" },
        ]}
      />,
    );

    expect(screen.getByTestId("sections.panel.one")).toHaveTextContent("First");
    expect(screen.getByTestId("sections.tab.one")).toHaveAttribute("aria-selected", "true");
  });
});
