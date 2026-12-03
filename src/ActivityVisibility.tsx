import {useState} from 'react'
import {db} from './supabase'
type Visibility='all'|'team'|'private'
const options:{value:Visibility;label:string;description:string}[]=[
 {value:'all',label:'Tout le monde',description:'Tous les participants de l’événement.'},
 {value:'team',label:'Mon équipe uniquement',description:'Seulement toi et tes coéquipiers.'},
 {value:'private',label:'Moi uniquement',description:'Ton historique sportif reste privé.'}
]
export function ActivityVisibility({value,onSaved}:{value:Visibility;onSaved:(value:Visibility)=>void}){
 const [open,O]=useState(false),[choice,C]=useState(value),[busy,B]=useState(false),[error,E]=useState('')
 async function save(){if(!db||busy||choice===value)return;B(true);E('');try{const {error}=await db.rpc('set_my_activity_visibility',{p_visibility:choice});if(error)throw error;onSaved(choice);O(false)}catch(e){E(e instanceof Error?e.message:typeof e==='object'&&e&&'message' in e?String(e.message):String(e))}finally{B(false)}}
 return <div className="activity-privacy"><div className="section-heading"><h3>Confidentialité des activités</h3><button type="button" className="link" aria-expanded={open} disabled={busy} onClick={()=>{C(value);E('');O(v=>!v)}}>{open?'Fermer':'Modifier'}</button></div><p className="sub">{options.find(o=>o.value===value)?.label} · Tous mes événements</p>{open&&<form onSubmit={e=>{e.preventDefault();void save()}}><fieldset disabled={busy}><legend>Qui peut voir mes activités?</legend>{options.map(o=><label className="activity-privacy-option" key={o.value}><input type="radio" name="activity-visibility" checked={choice===o.value} onChange={()=>C(o.value)}/><span><strong>{o.label}</strong><small>{o.description}</small></span></label>)}</fieldset><p className="sub">Tes points, tes classements et tes succès restent visibles, quel que soit ton choix.</p>{error&&<p role="alert" className="admin-error">{error}</p>}<button disabled={busy||choice===value}>{busy?'Enregistrement…':'Enregistrer'}</button></form>}</div>
}
