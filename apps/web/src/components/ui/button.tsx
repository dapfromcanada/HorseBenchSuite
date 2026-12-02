import { Slot } from "@radix-ui/react-slot";
import { cva, type VariantProps } from "class-variance-authority";
import type { ButtonHTMLAttributes } from "react";
import { cn } from "@/lib/cn";

/**
 * Buttons (GUI_Standards.md §4): words only, verb first. `main` is the one main button a
 * screen may have, in the primary colour; `neutral` is every other button. `link` is a plain
 * text link for the spec's "Forgot password?" style links.
 */
const buttonVariants = cva(
  "inline-flex items-center justify-center gap-2 rounded-control text-body font-medium " +
    "min-h-touch px-4 border disabled:opacity-60 disabled:cursor-not-allowed cursor-pointer",
  {
    variants: {
      variant: {
        main: "bg-primary text-on-primary border-primary",
        neutral: "bg-surface text-text border-border",
        link: "border-transparent bg-transparent px-0 text-text underline underline-offset-4",
      },
    },
    defaultVariants: { variant: "neutral" },
  },
);

export type ButtonProps = ButtonHTMLAttributes<HTMLButtonElement> &
  VariantProps<typeof buttonVariants> & { asChild?: boolean };

export function Button({ className, variant, asChild = false, type = "button", ...props }: ButtonProps) {
  const Comp = asChild ? Slot : "button";
  return (
    <Comp
      className={cn(buttonVariants({ variant }), className)}
      {...(asChild ? {} : { type })}
      {...props}
    />
  );
}
