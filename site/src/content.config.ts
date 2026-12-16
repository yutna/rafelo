import { defineCollection } from "astro:content";
import { docsLoader } from "@astrojs/starlight/loaders";
import { docsSchema } from "@astrojs/starlight/schema";
import { z } from "astro/zod";

export const collections = {
  docs: defineCollection({
    loader: docsLoader(),
    schema: docsSchema({
      extend: z.object({
        home: z.boolean().optional(),
        group: z.string().optional(),
        step: z.number().int().positive().optional(),
        slug: z.string().optional(),
        time: z.string().optional(),
        level: z.number().int().min(0).max(4).optional(),
        needs: z.string().optional(),
        outcome: z.string().optional(),
      }),
    }),
  }),
};
