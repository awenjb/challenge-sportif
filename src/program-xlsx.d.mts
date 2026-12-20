export type ExcelCell = string | number
export type ExcelSheet = { name: string; rows: ExcelCell[][] }
export function zipStore(files: Record<string, string | Uint8Array>): Uint8Array
export function openZip(input: ArrayBuffer | Uint8Array): {
  has(name: string): boolean
  read(name: string): Promise<string>
}
export function buildWorkbook(sheets: ExcelSheet[]): Uint8Array
export function readWorkbook(
  input: ArrayBuffer | Uint8Array
): Promise<{ rows: ExcelCell[][]; date1904: boolean }>
export function downloadWorkbook(name: string, sheets: ExcelSheet[]): void
