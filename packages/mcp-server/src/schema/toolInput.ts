import { z } from "zod";

export function toolInput<T extends Record<string, z.ZodType>>(shape: T) {
  // Zod 4 omits this flag for input schemas. Keep stripping unknown keys before dispatch.
  return z.object(shape).meta({ additionalProperties: false });
}
