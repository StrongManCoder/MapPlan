import type { Metadata } from "next";

import "./globals.css";

export const metadata: Metadata = {
  title: "MapPlanPro Camera Console",
  description: "MapPlanPro 摄像头数据管理后台"
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="zh-CN" suppressHydrationWarning>
      <body>{children}</body>
    </html>
  );
}
