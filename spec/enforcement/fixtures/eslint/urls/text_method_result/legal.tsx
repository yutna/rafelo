export function Labels({ done }: { done: number }): React.JSX.Element {
  const ratio = "/" + done;
  return (
    <span>
      {ratio.toString()} {ratio.charAt(0)} {ratio.repeat(2)} {ratio.at(0)}{" "}
      {ratio.toLocaleLowerCase()} {ratio.toLocaleUpperCase()} {ratio.valueOf()}{" "}
      {ratio.toWellFormed()}
    </span>
  );
}
