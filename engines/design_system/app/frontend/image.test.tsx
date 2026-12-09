import { render } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { Image } from "./image";

describe("Image", () => {
  it("renders an http(s) or app-relative source", () => {
    const remote = render(<Image src="https://cdn.example.test/a.png" alt="A" />);
    expect(remote.container.firstElementChild).toHaveAttribute(
      "src",
      "https://cdn.example.test/a.png",
    );

    const local = render(<Image src="/images/a.png" alt="A" />);
    expect(local.container.firstElementChild).toHaveAttribute("src", "/images/a.png");
  });

  it("rejects contact and unsafe sources", () => {
    for (const src of [
      "mailto:support@example.test",
      "tel:+66812345678",
      "javascript:alert(1)",
      "data:text/html,x",
      "//evil.test/a.png",
    ]) {
      const { container } = render(<Image src={src} alt="A" />);
      expect(container).toBeEmptyDOMElement();
    }
  });
});
