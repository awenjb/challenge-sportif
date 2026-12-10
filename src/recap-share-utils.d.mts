export type ShareFormat='square'|'story'
export type ShareSport={label:string;unit:string;quantity:number;points:number;activities:number}
export function recapSharePalette(theme?:string):{background:string;end:string;accent:string}
export function recapShareLayout(format:ShareFormat):{width:number;height:number;header:number;label:number;title:number;date:number;name:number;hero:number;heroH:number;metrics:number;metricH:number;favorite:number;favoriteH:number;footer:number}
export function recapShareNumber(value:number):string
export function recapShareRank(rank:number|null,count:number):string
export function recapShareFavorite<T extends ShareSport>(sports:T[]):T|null
export function recapShareLines(value:string,limit?:number,maxLines?:number):string[]
export function recapShareFilename(event:string,format:ShareFormat):string
