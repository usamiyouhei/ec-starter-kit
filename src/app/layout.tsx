import type { Metadata } from "next";
import "./globals.scss";

export const metadata: Metadata = {
  title: "EC Starter Kit",
  description: "Reusable e-commerce platform",
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="ja">
      <body>{children}</body>
    </html>
  );
}
