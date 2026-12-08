export function Icon({ id }: { id: string }): React.JSX.Element {
  return (
    <svg>
      <use xlinkHref={`/icons/${id}`} />
    </svg>
  );
}
