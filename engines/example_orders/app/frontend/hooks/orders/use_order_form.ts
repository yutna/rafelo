import type { Href } from "@design_system/safe_url";

// Example-local. `example_orders` has two containers (new and edit) with the
// same form state, so the example shares it here. A product module keeps the
// generated container shape inline and does not copy this file into a second
// engine: that copy is a cross-engine clone (ARCH-05). Two engines that need
// the shape follow the ARCH-05 ladder in add-write-action.
import { useUiState } from "@core/lib/use_ui_state";
import { focusFirstError } from "@design_system/focus_first_error";
import {
  initialOrderForm,
  orderFormPayload,
  type OrderFormValues,
} from "@example_orders/forms/orders/order_form";
import { useForm } from "@inertiajs/react";
import { useEffect, useRef } from "react";

type Options = {
  mode: "create" | "edit";
  action: Href;
  meta: { formToken: string };
  errors: Record<string, string>;
  initial?: Partial<OrderFormValues>;
  version?: number;
};

export function useOrderForm({ mode, action, meta, errors, initial, version }: Options) {
  const form = useForm<OrderFormValues>(initialOrderForm(initial));
  const formRef = useRef<HTMLFormElement>(null);
  const formErrors: Record<string, string> = { ...errors, ...form.errors };
  const errorSignature = JSON.stringify(formErrors);
  const [submitState, setSubmitState] = useUiState({ attempt: 0 });

  useEffect(() => {
    if (errorSignature !== "{}") focusFirstError(formRef.current ?? undefined);
  }, [errorSignature, submitState.attempt]);

  function submit() {
    if (form.processing) return;

    setSubmitState({ attempt: submitState.attempt + 1 });
    form.transform((values) => ({
      ...orderFormPayload(values, mode === "edit" ? version : undefined),
      token: meta.formToken,
    }));
    const options = {
      onError: () => setTimeout(() => focusFirstError(formRef.current ?? undefined), 0),
    };
    if (mode === "edit") form.patch(action, options);
    else form.post(action, options);
  }

  return { form, formRef, formErrors, submit };
}
