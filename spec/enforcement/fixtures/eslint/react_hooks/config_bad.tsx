/* eslint react-hooks/config: ["error", { "environment": { "moduleTypeProvider": "x" } }] -- canary */
import { useThing } from "unknown-lib";

export function Widget(): React.JSX.Element {
  const value = useThing();
  return <div>{String(value)}</div>;
}
