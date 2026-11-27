type Props = {
  src: string;
  alt: string;
  fill?: boolean;
  sizes?: string;
  className?: string;
  unoptimized?: boolean;
  width?: number;
  height?: number;
};

/** Minimal stand-in for next/image (jsdom has no optimiser). */
export default function Image({ src, alt, className }: Props) {
  // eslint-disable-next-line @next/next/no-img-element
  return <img src={src} alt={alt} className={className} />;
}
