export function Widget(): React.JSX.Element {
  function Inner(): React.JSX.Element {
    return <div />;
  }
  return <Inner />;
}
