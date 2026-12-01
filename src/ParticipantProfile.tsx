import {useEffect,useState} from 'react'
import {db} from './supabase'
import {SportIcon} from './ui'
type Profile={name:string;team:string|null;points:number;weekly_points:number;total:number;rows:{id:string;activity_date:string;label:string;unit:string;quantity:number;is_group:boolean}[];bonus_rows:{id:string;activity_date:string;label:string;points:number;kind:'group'|'qr'}[];bonus_total:number}
const fmt=(n:number)=>new Intl.NumberFormat('fr-CA',{maximumFractionDigits:2}).format(n)
export default function ParticipantProfile({cid,userId,week}:{cid:string;userId:string;week:string}){
 const [data,D]=useState<Profile|null>(null),[offset,O]=useState(0),[error,E]=useState(''),[loading,L]=useState(true)
 useEffect(()=>{let alive=true;L(true);E('');D(null);if(db)db.rpc('participant_profile',{p_challenge:cid,p_user:userId,p_week:week,p_offset:offset}).then(({data,error})=>{if(!alive)return;if(error)E(error.message);else if(!data)E('Profil non accessible.');else D(data);L(false)});return()=>{alive=false}},[cid,userId,week,offset])
 return <section>{loading?<p>Chargement du profil…</p>:error?<p role="alert" className="admin-error">{error}</p>:data&&<>
 <h2>{data.name}</h2><p>{data.team??'Sans équipe'}</p><div className="profile-scores"><div><small>Points cumulés</small><strong>{fmt(data.points)} pts</strong></div><div><small>Semaine sélectionnée</small><strong>{fmt(data.weekly_points)} pts</strong></div></div>
 <h3>Activités ({data.total})</h3><p className="sub">Historique visible par les utilisateurs connectés ayant accès à cette édition.</p>
 {data.rows.length?<div className="scroll"><table><thead><tr><th>Date</th><th>Sport</th><th>Quantité</th></tr></thead><tbody>{data.rows.map(r=><tr key={r.id}><td>{r.activity_date}</td><td><span className="sport-name"><SportIcon label={r.label}/>{r.label}</span>{r.is_group&&<small className="group-tag">En groupe</small>}</td><td>{fmt(r.quantity)} {r.unit}</td></tr>)}</tbody></table></div>:<p>Aucune activité sportive.</p>}
 {data.total>50&&<div className="admin-actions"><button className="outline" disabled={offset===0} onClick={()=>O(v=>Math.max(0,v-50))}>Précédent</button><small>{offset+1}–{Math.min(offset+50,data.total)} / {data.total}</small><button className="outline" disabled={offset+50>=data.total} onClick={()=>O(v=>v+50)}>Suivant</button></div>}
 <div className="profile-bonus"><div className="section-heading"><h3>Points bonus ({data.bonus_rows?.length??0})</h3><strong className="group-tag">+{fmt(data.bonus_total??0)} pts</strong></div>
 {data.bonus_rows?.length?<div className="scroll"><table className="profile-bonus-table"><thead><tr><th>Date</th><th>Bonus</th><th>Type</th><th>Points</th></tr></thead><tbody>{data.bonus_rows.map(b=><tr key={b.kind+'|'+b.id}><td>{b.activity_date}</td><td>{b.label}</td><td>{b.kind==='group'?'Groupe':'QR code'}</td><td>+{fmt(b.points)} pts</td></tr>)}</tbody><tfoot><tr><th colSpan={3}>Total des bonus</th><th>+{fmt(data.bonus_total)} pts</th></tr></tfoot></table></div>:<p>Aucun bonus obtenu.</p>}
 <small>Ces points sont déjà inclus dans les scores du profil. Le bonus de groupe n’est affiché qu’une fois par semaine, à la date de la première activité admissible.</small></div></>}</section>
}
