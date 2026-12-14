export function eventLifecycle(
  event: { status: string; archived?: boolean; starts_on: string; ends_on: string },
  today: string
): { label: string; style: 'closed' | 'draft' | 'published' }
