export function Total({ amount }: { amount: string }): React.JSX.Element {
  return (
    <p>
      {amount}
      {" — "}
      {amount}
    </p>
  );
}
