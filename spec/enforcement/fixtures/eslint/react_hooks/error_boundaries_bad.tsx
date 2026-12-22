export function Widget(): React.JSX.Element {
  try {
    return <div />;
  } catch {
    return <span />;
  }
}
