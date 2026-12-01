export function weeklyPoints(quantity:number,unitsPerPoint:number,fullRateLimit:number|null,excessRate?:number):number;
export function weekStart(date:string):string;

export function rulePoints(q:number,r:{units_per_point:number;full_rate_limit:number|null;excess_rate:number;second_rate_limit?:number|null;final_rate?:number;weekly_points_cap?:number|null;rounding?:'none'|'floor'|'nearest'}):number;
