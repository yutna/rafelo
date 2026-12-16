import { useEffect, useRef } from "react";
import {
  Button as AriaButton,
  FieldError,
  Label,
  ListBox,
  ListBoxItem,
  Popover,
  Select as AriaSelect,
  SelectValue,
} from "react-aria-components";

import { useLocale } from "./i18n_provider";

type SelectItem = { id: string; label: string };

type SelectProps = {
  testId: string;
  label: string;
  items: SelectItem[];
  selectedKey?: string | null;
  onSelectionChange?: (key: string) => void;
  placeholder?: string;
  error?: string;
  isRequired?: boolean;
};

export function Select({
  testId,
  label,
  items,
  selectedKey,
  onSelectionChange,
  placeholder,
  error,
  isRequired,
}: SelectProps) {
  const { t } = useLocale();
  const buttonRef = useRef<HTMLButtonElement>(null);

  // React Aria's Select trigger drops aria-invalid from its props; set it on
  // the button so assistive tech and focusFirstError see the invalid field.
  useEffect(() => {
    if (!buttonRef.current) return;
    if (error) buttonRef.current.setAttribute("aria-invalid", "true");
    else buttonRef.current.removeAttribute("aria-invalid");
  }, [error]);

  return (
    <AriaSelect
      {...(selectedKey === undefined ? {} : { selectedKey })}
      validationBehavior="aria"
      isInvalid={Boolean(error)}
      isRequired={isRequired}
      onSelectionChange={(key) => {
        if (key != null) onSelectionChange?.(String(key));
      }}
      placeholder={placeholder ?? t("select.placeholder")}
      className="block text-sm font-medium text-slate-700"
    >
      <Label>{label}</Label>
      <AriaButton
        ref={buttonRef}
        data-testid={testId}
        className="mt-1 flex w-full items-center justify-between rounded-card border border-slate-300 px-3 py-2 text-left outline-offset-2 focus-visible:outline-2"
      >
        <SelectValue />
        <span aria-hidden="true">▼</span>
      </AriaButton>
      <FieldError data-testid={`${testId}.error`} className="mt-1 block text-danger">
        {error}
      </FieldError>
      <Popover className="rounded-card border border-slate-200 bg-surface shadow-card">
        <ListBox items={items} className="p-1">
          {(item: SelectItem) => (
            <ListBoxItem
              id={item.id}
              data-testid={`${testId}.option.${item.id}`}
              className="cursor-pointer rounded-card px-3 py-2 outline-offset-2 focus-visible:outline-2"
            >
              {item.label}
            </ListBoxItem>
          )}
        </ListBox>
      </Popover>
    </AriaSelect>
  );
}
