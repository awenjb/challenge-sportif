export type ProfileStatistics={starts_on:string;ends_on:string;days:{activity_date:string;sport_points:number;bonus_points:number;activities:number}[];sports:{rule_id:string;label:string;unit:string;quantity:number;points:number;activities:number}[]}
export function addDays(d:string,n:number):string;
export function elapsedDays(start:string,end:string):number;
export function summarizeStats(stats:ProfileStatistics):{activeDays:number;elapsed:number;current:number;best:number;weekly:Map<string,number>;bestWeek:[string,number]|null;total:number};
export function progression(stats:ProfileStatistics):{date:string;points:number}[];
export function monthCells(month:string):(string|null)[];
export function shiftMonth(month:string,delta:number):string;
export function weekWindow(stats:ProfileStatistics,offset?:number,size?:number):{date:string;points:number}[];
