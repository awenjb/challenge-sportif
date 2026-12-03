type Event={id:string;status:string;archived?:boolean;starts_on:string;ends_on:string}
export function formatEventDates(start:string,end:string):string
export function eventProgress(e:Event,today:string):{day:number;total:number;finished:boolean}|null
export function eventFilter(e:Event,today:string,f:string):boolean
export function sortPortalEvents<T extends Event>(events:T[],today:string):T[]
