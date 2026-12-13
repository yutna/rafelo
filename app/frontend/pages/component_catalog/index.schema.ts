import { definePage } from "@core/contracts/page_props.schema";
import { hrefSchema } from "@design_system/safe_url";
import { z } from "zod";

export const pageSchema = definePage({
  data: z.object({ downloadHref: hrefSchema }),
  query: z.object({}),
  can: [] as const,
  paginated: false,
});
