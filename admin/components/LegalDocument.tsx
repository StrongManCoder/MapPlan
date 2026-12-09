import Link from "next/link";
import type { ReactNode } from "react";

type LegalDocumentProps = Readonly<{
  eyebrow: string;
  title: string;
  meta: string;
  children: ReactNode;
}>;

export default function LegalDocument({ eyebrow, title, meta, children }: LegalDocumentProps) {
  return (
    <main className="legal-shell">
      <article className="legal-panel">
        <header className="legal-header">
          <p className="eyebrow">{eyebrow}</p>
          <h1>{title}</h1>
          <p className="legal-meta">
            {meta.split(" · ").map((part, index) => (
              <span key={part}>
                {index > 0 ? "· " : null}
                {part}
              </span>
            ))}
          </p>
        </header>
        <div className="legal-body">{children}</div>
        <footer className="legal-footer">
          <Link href="/">返回 MapPlanPro</Link>
        </footer>
      </article>
    </main>
  );
}
