import React from "react";
import { Button } from "@/components/ui/button";

interface PaginationControlsProps {
  page: number;
  totalPages: number;
  onPageChange: (nextPage: number) => void;
  pageSize?: number;
  pageSizeOptions?: number[];
  onPageSizeChange?: (nextSize: number) => void;
}

export const PaginationControls: React.FC<PaginationControlsProps> = ({
  page,
  totalPages,
  onPageChange,
  pageSize,
  pageSizeOptions,
  onPageSizeChange,
}) => {
  const safeTotal = Math.max(1, totalPages);
  const safePage = Math.min(Math.max(0, page), safeTotal - 1);

  return (
    <div className="flex flex-wrap items-center gap-2 font-mono text-xs text-inkMuted">
      {pageSize !== undefined &&
        pageSizeOptions &&
        pageSizeOptions.length > 0 &&
        onPageSizeChange && (
          <select
            value={pageSize}
            onChange={(e) => onPageSizeChange(Number(e.target.value))}
            aria-label="Rows per page"
            className="h-8 rounded-lg border border-hairline bg-surface px-2 text-xs text-ink focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent/40"
          >
            {pageSizeOptions.map((opt) => (
              <option key={opt} value={opt}>
                {opt} / page
              </option>
            ))}
          </select>
        )}
      <Button
        variant="outline"
        size="sm"
        disabled={safePage === 0}
        onClick={() => onPageChange(Math.max(0, safePage - 1))}
      >
        Prev
      </Button>
      <span className="tabular-nums">
        Page {safePage + 1} / {safeTotal}
      </span>
      <Button
        variant="outline"
        size="sm"
        disabled={safePage + 1 >= safeTotal}
        onClick={() => onPageChange(Math.min(safeTotal - 1, safePage + 1))}
      >
        Next
      </Button>
    </div>
  );
};
