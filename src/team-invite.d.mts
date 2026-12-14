export type TeamInvitation = { edition: string; code: string }
export function teamInvitation(url: string): TeamInvitation | null
export function teamInvitationLink(url: string, edition: string, code: string): string
export function clearTeamInvitation(url: string): string
