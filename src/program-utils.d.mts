export type ProgramSessionInput = {
  id?: string
  session_date: string
  starts_at: string | null
  title: string
  sport: string
  unit: string
  target: number | null
  description: string
  intensity: string
  video_url: string
  is_rest: boolean
  cancelled: boolean
}
export type ProgramSession = ProgramSessionInput & {
  id: string
  quantity?: number | null
  declared_at?: string | null
  locked?: boolean
}
export type ProgramStats = {
  planned: number
  completed: number
  partial: number
  adherence: number | null
}
export type ProgramRank = ProgramStats & { user_id: string; name: string; rank: number | null }
export function addDays(date: string, days: number): string
export function monday(date: string): string
export function programCalendarWeeks(
  sessions: ProgramSession[],
  startsOn: string,
  visibleThrough: string
): { week: string; end: string; sessions: ProgramSession[] }[]
export function dateLabel(date: string, options?: Intl.DateTimeFormatOptions): string
export function sessionProgress(session: ProgramSession): number | null
export function applyProgramDeclaration(
  sessions: ProgramSession[],
  sessionId: string,
  quantity: number | null
): ProgramSession[]
export function programStats(
  sessions: ProgramSession[],
  today: string,
  start?: string,
  end?: string
): ProgramStats
export function programWeeks(
  sessions: ProgramSession[],
  today: string
): (ProgramStats & { week: string; completeWeek: boolean })[]
export function programAchievements(
  sessions: ProgramSession[],
  today: string,
  endsOn: string,
  stats?: ProgramStats,
  weeks?: ReturnType<typeof programWeeks>
): { title: string; detail: string; icon: string; earned: boolean }[]
export const programColumns: string[]
export function sessionRow(s: ProgramSessionInput, includeId?: boolean): (string | number)[]
export function parseProgramDate(value: string | number, date1904?: boolean): string
export function validateProgramRows(
  rows: (string | number)[][],
  startsOn: string,
  endsOn: string,
  date1904?: boolean
): { sessions: ProgramSessionInput[]; errors: string[] }

export function programExportSections(
  sessionCount: number,
  participantCount: number,
  activeSessionCount: number,
  declarationCount: number
): { includeMatrix: boolean; includeDeclarations: boolean }

export function displayAdherence(value: number | null): number | null
