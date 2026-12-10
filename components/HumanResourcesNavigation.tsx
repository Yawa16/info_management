"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";

export default function HumanResourcesNavigation({
  sections,
}: {
  sections: Array<{ href: string; label: string }>;
}) {
  const pathname = usePathname();

  return (
    <nav aria-label="Human Resources sections" className="hr-module-nav">
      {sections.map((section) => (
        <Link
          aria-current={pathname === section.href ? "page" : undefined}
          className={pathname === section.href ? "is-current" : undefined}
          href={section.href}
          key={section.href}
        >
          {section.label}
        </Link>
      ))}
    </nav>
  );
}
