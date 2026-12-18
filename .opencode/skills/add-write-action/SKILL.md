---
name: add-write-action
description: Use when adding a new, edit, create, or update action that changes data through a form, or when a page needs a write slice.
---

# Add a write action

## Inputs to collect

- The product module, the resource, and the write actions (`new,edit` implies
  `create,update`).
- The upstream endpoint, the fields the viewer may submit, and which of them
  the viewer may see again.
- The validation rules, the 303/error/notice behavior, and every locale's copy.

## Generate

For a new resource:

```sh
bin/rails generate rafelo:page <module> <resource> --actions=new,edit
```

Use `--actions=new` or `--actions=edit` for one write action.

For an existing resource, add the write slice by hand: route, controller
actions, policy methods, form object, props objects, page schema, copy,
permission keys, request spec, and upstream fixture.

## Fill in

- The form object under
  `engines/<module>/app/forms/<app>/<module>/<resource>_form.rb`; the Ruby form
  checks input with ActiveModel `valid?`/`errors`, never exceptions (BE-13). A
  frontend `forms/` model reports `issues()` instead (OOP-03); both follow the
  same field rules.
- The controller `new`, `create`, `edit`, and `update` actions; a successful
  write redirects with 303, and so does a validation failure, with the translated errors.
- The idempotency claim and form token; do not use a cache for idempotency.
- The policy methods and permission keys for `create` and `update`.
- The `new`/`edit` props, frontend pages/screens/containers/components, and the
  page schema under
  `engines/<module>/app/frontend/pages/<resources>/{new,edit}.schema.ts`; run
  `npm run contracts:generate` to write
  `engines/<module>/config/contracts/pages/<resources>/` (never edit that
  generated JSON by hand).
- The form state in the generated `new_container.tsx`/`edit_container.tsx`:
  Inertia's `useForm`, the merged `{ ...errors, ...form.errors }`,
  `useUiState({ attempt })`, the effect that moves focus on the error
  signature, and the submit handler that sets the token (and the edit
  version) at submit time. Keep that shape inline in the container. A second
  container in the same engine may share it through that engine's `hooks/`.
  Do not copy the example's `use_order_form` hook into another engine: it is
  example-local, and a copy is exactly what the cross-engine clone guard
  reports (ARCH-05). If two engines really need the shape, follow the ARCH-05
  ladder (the owning engine's public surface, a domain engine, or core for
  domain-free code) and declare the dependency.
- Copy in every configured locale and the request spec for success,
  validation failure, permission refusal, and replay.
- The upstream fixture under
  `engines/<module>/spec/fixtures/upstream/<upstream>/<resources>/` (the
  upstream the gateway calls, `api` by default; the generator names the folder
  after the upstream and resource; keep that shape); the gateway remains the
  only upstream caller.

## Rules that apply

GEN-02; BE-01; BE-03; BE-06; BE-13; BE-15; BE-16; BE-17; BE-20; CT-01; CT-08;
CT-10; OOP-03; OOP-04; OOP-05; TS-02; TS-04; ARCH-05; FE-04; FE-07; FE-09;
FE-13; SEC-02.

## Check

- `bin/check <module>`
- `bin/ci`

## Design skills

Load `oo-design` before shaping the form and props objects; `oo-ruby` for
plain Ruby value objects, `oo-typescript` for the framework-free form classes,
and `oo-working-within-a-framework` for the Ruby form, props object, gateway,
controller, and React form. Load
`oo-reviewing-object-design` when reviewing the diff. A rule or ADR wins over
the pack.

## Done when

The write is authorized, validated by the Ruby form (and the frontend
`issues()` where a form model exists), idempotent, redirects with 303 and the
translated errors, has copy in every configured locale, and `bin/ci` is green.
