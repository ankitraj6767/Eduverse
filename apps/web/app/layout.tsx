import type { Metadata } from 'next';
import './styles.css';

export const metadata: Metadata = {
  title: { default: 'Eduverse', template: '%s · Eduverse' },
  description: 'A shared workspace and public websites for schools on Eduverse.',
};

export default function Layout({ children }: Readonly<{ children: React.ReactNode }>) {
  return <html lang="en"><body><a className="skip" href="#content">Skip to content</a>{children}</body></html>;
}
