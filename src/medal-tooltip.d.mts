export function medalTooltipPosition(
  anchor: { left: number; top: number; bottom: number; width: number },
  tooltip: { width: number; height: number },
  viewport: { width: number; height: number },
  margin?: number,
  gap?: number
): { left: number; top: number }
