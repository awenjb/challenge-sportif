// Fit a tooltip to the visible viewport, preferring above the selected card.
export function medalTooltipPosition(anchor, tooltip, viewport, margin = 8, gap = 6) {
  const width = Math.max(0, viewport.width - 2 * margin),
    height = Math.max(0, viewport.height - 2 * margin)
  const w = Math.min(tooltip.width, width),
    h = Math.min(tooltip.height, height)
  const below = viewport.height - margin - anchor.bottom - gap,
    above = anchor.top - gap - margin
  const top = above >= h || above >= below ? anchor.top - gap - h : anchor.bottom + gap
  return {
    left: Math.max(
      margin,
      Math.min(anchor.left + (anchor.width - w) / 2, viewport.width - margin - w)
    ),
    top: Math.max(margin, Math.min(top, viewport.height - margin - h))
  }
}
