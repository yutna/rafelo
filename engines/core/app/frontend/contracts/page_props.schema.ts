import "@core/lib/zod_config";
import { z } from "zod";

import { appPathSchema } from "./app_path.schema";
import { localeSchema } from "./locales.generated";

export const capabilitySchema = z.strictObject({
  allowed: z.boolean(),
  reason: z.string().nullable(),
});

export const moneySchema = z.object({
  minor: z.int(),
  currency: z.string().length(3),
  exponent: z.int().min(0).max(4),
});

export const paginationSchema = z.discriminatedUnion("kind", [
  z.object({
    kind: z.literal("offset"),
    page: z.number().int().min(1),
    perPage: z.number().int().min(1),
    total: z.number().int().min(0),
    pageCount: z.number().int().min(0),
  }),
  z.object({
    kind: z.literal("cursor"),
    perPage: z.number().int().min(1),
    next: z.string().nullable(),
    prev: z.string().nullable(),
  }),
]);

export const chartPointSchema = z.object({
  label: z.string(),
  value: z.number(),
  // CT-02: a chart point's date is a calendar date. The additive release
  // accepted an upstream timestamp beside it; this release keeps only the
  // date, so a timestamp is a contract error.
  date: z.iso.date().optional(),
});

export const chartSeriesSchema = z.object({
  name: z.string(),
  type: z.enum(["pie", "donut", "rose"]),
  data: z.array(chartPointSchema),
});

export const chartSchema = z.object({ series: z.array(chartSeriesSchema) });

export const flashSchema = z.strictObject({
  notice: z.string().min(1).optional(),
  alert: z.string().min(1).optional(),
});

// Intl.DateTimeFormat cannot be called outside design_system's formatters
// (FE-20), so validate against Intl's canonical zone list plus the TZInfo
// identifiers it omits, which are the names Rails' Time.zone.tzinfo.name
// sends (FE-14).
const extraTimeZones = new Set<string>([
  "UTC",
  "Etc/UTC",
  "Africa/Asmara",
  "Africa/Timbuktu",
  "America/Argentina/Buenos_Aires",
  "America/Argentina/Catamarca",
  "America/Argentina/Cordoba",
  "America/Argentina/Jujuy",
  "America/Argentina/Mendoza",
  "America/Atikokan",
  "America/Atka",
  "America/Ensenada",
  "America/Indiana/Indianapolis",
  "America/Kentucky/Louisville",
  "America/Montreal",
  "America/Nipigon",
  "America/Nuuk",
  "America/Pangnirtung",
  "America/Porto_Acre",
  "America/Rainy_River",
  "America/Santa_Isabel",
  "America/Shiprock",
  "America/Thunder_Bay",
  "America/Virgin",
  "America/Yellowknife",
  "Asia/Chongqing",
  "Asia/Harbin",
  "Asia/Ho_Chi_Minh",
  "Asia/Istanbul",
  "Asia/Kashgar",
  "Asia/Kathmandu",
  "Asia/Kolkata",
  "Asia/Tel_Aviv",
  "Asia/Yangon",
  "Atlantic/Faroe",
  "Atlantic/Jan_Mayen",
  "Australia/Canberra",
  "Australia/Currie",
  "Australia/Yancowinna",
  "Etc/GMT",
  "Etc/GMT+0",
  "Etc/GMT+1",
  "Etc/GMT+10",
  "Etc/GMT+11",
  "Etc/GMT+12",
  "Etc/GMT+2",
  "Etc/GMT+3",
  "Etc/GMT+4",
  "Etc/GMT+5",
  "Etc/GMT+6",
  "Etc/GMT+7",
  "Etc/GMT+8",
  "Etc/GMT+9",
  "Etc/GMT-0",
  "Etc/GMT-1",
  "Etc/GMT-10",
  "Etc/GMT-11",
  "Etc/GMT-12",
  "Etc/GMT-13",
  "Etc/GMT-14",
  "Etc/GMT-2",
  "Etc/GMT-3",
  "Etc/GMT-4",
  "Etc/GMT-5",
  "Etc/GMT-6",
  "Etc/GMT-7",
  "Etc/GMT-8",
  "Etc/GMT-9",
  "Etc/GMT0",
  "Etc/Greenwich",
  "Etc/UCT",
  "Etc/Universal",
  "Etc/Zulu",
  "Europe/Belfast",
  "Europe/Kyiv",
  "Europe/Nicosia",
  "Europe/Tiraspol",
  "GMT",
  "Pacific/Chuuk",
  "Pacific/Johnston",
  "Pacific/Kanton",
  "Pacific/Pohnpei",
  "Pacific/Samoa",
  "Pacific/Yap",
]);
const validTimeZone = (value: string): boolean =>
  extraTimeZones.has(value) || Intl.supportedValuesOf("timeZone").includes(value);

export const timeZoneSchema = z.string().refine(validTimeZone, {
  message: "Expected an IANA time zone identifier",
});

export const sharedPropsSchema = z.object({
  auth: z.object({ viewer: z.object({ id: z.string(), name: z.string() }).nullable() }),
  trace: z.object({ requestId: z.string(), traceId: z.string() }),
  app: z.object({
    name: z.string(),
    locale: localeSchema,
    locales: z.array(localeSchema),
    localeHrefs: z.array(z.object({ locale: localeSchema, href: appPathSchema })),
    homeHref: appPathSchema,
    signInHref: appPathSchema,
    timeZone: timeZoneSchema,
  }),
  nav: z.array(
    z.object({
      key: z.string(),
      label: z.string(),
      path: appPathSchema,
      icon: z.string(),
      current: z.boolean(),
    }),
  ),
  errors: z.record(z.string(), z.string()),
});

const emptyMeta = z.strictObject({});

function canSchema<const K extends readonly string[]>(keys: K) {
  const shape = Object.fromEntries(keys.map((key) => [key, capabilitySchema]));
  return z.strictObject(shape as Record<K[number], typeof capabilitySchema>);
}

type PaginationFor<P extends boolean> = P extends false
  ? z.ZodNull
  : z.ZodNullable<typeof paginationSchema>;

export function definePage<
  D extends z.ZodType,
  Q extends z.ZodType,
  const C extends readonly string[],
  M extends z.ZodType = typeof emptyMeta,
  P extends boolean = true,
>(parts: { data: D; query: Q; can: C; meta?: M; paginated?: P }) {
  const pagination = parts.paginated === false ? z.null() : paginationSchema.nullable();
  return z.object({
    ...sharedPropsSchema.shape,
    data: parts.data,
    meta: (parts.meta ?? emptyMeta) as M,
    query: parts.query,
    pagination: pagination as PaginationFor<P>,
    can: canSchema(parts.can),
  });
}
