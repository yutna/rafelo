import type { Href } from "@design_system/safe_url";

import { ComponentCatalogContainer } from "@/containers/component_catalog/component_catalog_container";

export function ComponentCatalogScreen({ downloadHref }: { downloadHref: Href }) {
  return <ComponentCatalogContainer downloadHref={downloadHref} />;
}
