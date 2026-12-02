import type { InputHTMLAttributes } from "react";
import { cn } from "@/lib/cn";

export function Input({ className, ...props }: InputHTMLAttributes<HTMLInputElement>) {
  return (
    <input
      className={cn(
        "w-full min-h-touch rounded-control border border-border bg-surface px-3 text-body text-text",
        "aria-invalid:border-danger-text",
        className,
      )}
      {...props}
    />
  );
}
