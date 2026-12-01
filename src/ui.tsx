import {useEffect,useState} from 'react'
import type {ReactNode} from 'react'
type IconName='home'|'activity'|'trophy'|'team'|'rules'|'settings'|'sun'|'moon'|'plus'|'refresh'|'copy'|'bolt'|'calendar'|'logout'|'check'
const paths:Record<IconName,ReactNode>={
 home:<><path d="m3 10 9-7 9 7v10a1 1 0 0 1-1 1h-5v-7H9v7H4a1 1 0 0 1-1-1z"/></>,
 activity:<path d="M2 12h5l3-8 4 16 3-8h5"/>,
 trophy:<><path d="M8 3h8v5a4 4 0 0 1-8 0zM8 5H4v2a4 4 0 0 0 4 4m8-6h4v2a4 4 0 0 1-4 4M12 12v5m-5 4h10m-8-4h6l2 4H7z"/></>,
 team:<><circle cx="9" cy="8" r="3"/><path d="M3 20v-3a6 6 0 0 1 12 0v3M16 5a3 3 0 0 1 0 6m2 3a5 5 0 0 1 3 5"/></>,
 rules:<><rect x="5" y="3" width="14" height="18" rx="2"/><path d="M9 8h6M9 12h6m-6 4h4"/></>,
 settings:<><circle cx="12" cy="12" r="3"/><path d="m10 3-.7 2.7-2.5 1.5-2.7-.7L2 10l2 2-2 2 2.1 3.5 2.7-.7 2.5 1.5L10 21h4l.7-2.7 2.5-1.5 2.7.7L22 14l-2-2 2-2-2.1-3.5-2.7.7-2.5-1.5L14 3z"/></>,
 sun:<><circle cx="12" cy="12" r="4"/><path d="M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1.5 1.5m11 11L19 19M5 19l1.5-1.5m11-11L19 5"/></>,
 moon:<path d="M20.9 13.4A9 9 0 0 1 10.6 3.1 9 9 0 1 0 20.9 13.4Z"/>,
 plus:<path d="M12 5v14M5 12h14"/>,
 refresh:<><path d="M20 7v5h-5M4 17v-5h5M5 9a8 8 0 0 1 13-4l2 3M19 15a8 8 0 0 1-13 4l-2-3"/></>,
 copy:<><rect x="8" y="8" width="12" height="12" rx="2"/><path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2"/></>,
 bolt:<path d="m13 2-9 12h7l-1 8 10-12h-7z"/>,
 calendar:<><rect x="3" y="5" width="18" height="16" rx="2"/><path d="M7 3v4m10-4v4M3 10h18"/></>,
 logout:<><path d="M10 17l5-5-5-5m5 5H3m10-8h6a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-6"/></>,
 check:<path d="m5 12 4 4L19 6"/>
}
export function Glyph({name,size=20}:{name:IconName;size?:number}){return <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" focusable="false">{paths[name]}</svg>}
export function Brand(){return <div className="brand"><span className="brand-mark"><Glyph name="bolt" size={24}/></span><span className="brand-text">Challenge<span> sportif</span><small>CHAQUE EFFORT COMPTE</small></span></div>}
type Theme='light'|'dark'
function initialTheme():Theme{
 try{const saved=localStorage.getItem('challenge-theme');if(saved==='light'||saved==='dark')return saved}catch{}
 return typeof window!=='undefined'&&window.matchMedia('(prefers-color-scheme: dark)').matches?'dark':'light'
}
export function useTheme(){
 const [theme,setTheme]=useState<Theme>(initialTheme)
 useEffect(()=>{document.documentElement.dataset.theme=theme;try{localStorage.setItem('challenge-theme',theme)}catch{};document.querySelector('meta[name="theme-color"]')?.setAttribute('content',theme==='dark'?'#101d29':'#f3f6f8')},[theme])
 return {theme,toggle:()=>setTheme(t=>t==='dark'?'light':'dark')}
}
export function MainNav({tab,isAdmin,onChange}:{tab:string;isAdmin:boolean;onChange:(name:string)=>void}){
 const tabs:{name:string;icon:IconName}[]=[{name:'Accueil',icon:'home'},{name:'Activités',icon:'activity'},{name:'Classements',icon:'trophy'},{name:'Équipe',icon:'team'},{name:'Barèmes',icon:'rules'}]
 if(isAdmin)tabs.push({name:'Administration',icon:'settings'})
 return <nav className="main-nav" aria-label="Navigation principale">{tabs.map(t=><button key={t.name} type="button" className={tab===t.name?'selected':''} aria-current={tab===t.name?'page':undefined} onClick={()=>onChange(t.name)}><Glyph name={t.icon}/><span>{t.name}</span></button>)}</nav>
}
export function Status({status,archived}:{status:string;archived?:boolean}){
 const label=archived?'Archivé':status==='draft'?'Brouillon':status==='closed'?'Clôturé':status==='published'?'Publié':status
 return <span className={'status-chip '+(archived||status==='closed'?'inactive':status==='published'?'published':'draft')}><span className="status-dot"/>{label}</span>
}
export function Empty({title,description}:{title:string;description?:string}){return <div className="empty-state"><span className="empty-icon"><Glyph name="activity" size={24}/></span><strong>{title}</strong>{description&&<p>{description}</p>}</div>}
export function Progress({value,limit,label}:{value:number;limit:number;label:string}){
 const percent=limit>0?Math.min(100,Math.max(0,value/limit*100)):100
 return <div className="progress-track" role="progressbar" aria-label={label} aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(percent)}><div className={percent>=100?'progress-fill complete':'progress-fill'} style={{width:percent+'%'}}/></div>
}
type Rank={name:string;points:number;weekly_points:number}
const fmt=(n:number)=>new Intl.NumberFormat('fr-CA',{maximumFractionDigits:2}).format(n)
export function Ranking({rows,mode}:{rows:Rank[];mode:string}){
 const score=(r:Rank)=>Number(mode==='week'?r.weekly_points:r.points)
 const sorted=[...rows].sort((a,b)=>score(b)-score(a)||a.name.localeCompare(b.name,'fr'))
 if(!sorted.length)return <Empty title="Aucun résultat pour le moment" description="Les participants apparaîtront ici après leur inscription."/>
 const top=sorted.slice(0,3)
 return <><div className="podium" aria-label="Les trois premiers du classement">{top.map((r,i)=><div key={i} className={'podium-card podium-'+(i+1)}><span className="podium-position">{i+1}</span><span className="podium-name">{r.name}</span><strong>{fmt(score(r))}</strong><small>pts</small></div>)}</div><div className="scroll"><table className="ranking-table"><thead><tr><th>Rang</th><th>Nom</th><th className={mode==='week'?'active-score':''}>Semaine</th><th className={mode==='total'?'active-score':''}>Total</th></tr></thead><tbody>{sorted.map((r,i)=><tr key={i}><td><span className={'rank-num rank-'+(i+1)}>{i+1}</span></td><td>{r.name}</td><td className={mode==='week'?'active-score':''}>{fmt(Number(r.weekly_points))}</td><td className={mode==='total'?'active-score':''}>{fmt(Number(r.points))}</td></tr>)}</tbody></table></div></>
}
