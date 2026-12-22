/* eslint react-hooks/gating: ["error", { "dynamicGating": { "source": "x" } }] -- canary */
export function Widget(): React.JSX.Element {
  "use memo if(foo-bar)";
  return <div />;
}
