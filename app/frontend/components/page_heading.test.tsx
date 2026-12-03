import "@testing-library/jest-dom/vitest";
import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { i18nName } from "@/lib/test_i18n";

import { PageHeading } from "./page_heading";

describe("PageHeading", () => {
  it("renders the title as the page heading", () => {
    const title = i18nName("page_heading.title");
    render(<PageHeading title={title} />);

    const heading = screen.getByRole("heading", {
      level: 1,
      name: i18nName("page_heading.title"),
    });
    expect(heading).toHaveTextContent(title);
  });
});
