import {useEffect,useState} from 'react'
import {db} from './supabase'
import {youtubeId} from './site-utils.mjs'
export type SiteHome={title:string;body:string;youtube_id:string|null}
export const defaultHome:SiteHome={title:'Chaque effort compte.',body:'Bienvenue sur ZeChallenge sportif! Relève des défis sportifs, accumule des points et partage tes efforts avec ton équipe.',youtube_id:null}
export async function fetchHome():Promise<SiteHome>{if(!db)return defaultHome;const {data,error}=await db.rpc('get_site_home');if(error)throw error;return data as SiteHome}
export function Landing({content,connected,onContinue}:{content:SiteHome;connected:boolean;onContinue:()=>void}){
 const [photoMissing,PhotoMissing]=useState(false)
 return <div className="landing"><section className={'hero landing-hero landing-split'+(photoMissing?' landing-no-photo':'')}><div className="landing-copy"><small>ZECHALLENGE SPORTIF</small><h1>{content.title}</h1><p className="landing-body">{content.body}</p><button className="hero-action" onClick={onContinue}>{connected?'Voir mes événements':'Connexion'}</button></div>{!photoMissing&&<figure className="landing-photo"><img src={import.meta.env.BASE_URL+'accueil-aviron.webp'} alt="Rameur dans un skiff sur un lac, par une journée ensoleillée" width={1440} height={1080} fetchPriority="high" onError={()=>PhotoMissing(true)}/></figure>}</section></div>
}
export function LandingVideo({content}:{content:SiteHome}){
 const [play,P]=useState(false)
 useEffect(()=>P(false),[content.youtube_id])
 return <>{content.youtube_id&&<section className="landing-video"><h2>Découvrir le challenge en vidéo</h2><div className="video-frame">{play?<iframe title="Vidéo de présentation de ZeChallenge sportif" src={'https://www.youtube-nocookie.com/embed/'+content.youtube_id} allow="encrypted-media; picture-in-picture; fullscreen" allowFullScreen referrerPolicy="strict-origin-when-cross-origin"/>:<div className="video-placeholder"><button onClick={()=>P(true)}>Afficher la vidéo YouTube</button><small>La vidéo ne se lance que si tu cliques ici.</small></div>}</div><p><a href={'https://www.youtube.com/watch?v='+content.youtube_id} target="_blank" rel="noreferrer">Regarder sur YouTube</a></p></section>}</>
}
export function HomeEditor({onSaved}:{onSaved:()=>Promise<void>}){
 const [content,C]=useState<SiteHome|null>(null),[retry,Retry]=useState(0),[url,U]=useState(''),[busy,B]=useState(false),[message,M]=useState(''),[error,E]=useState('')
 useEffect(()=>{let live=true;E('');fetchHome().then(x=>{if(live){C(x);U(x.youtube_id?'https://www.youtube.com/watch?v='+x.youtube_id:'')}}).catch(e=>{if(live)E(String(e?.message??e))});return()=>{live=false}},[retry])
 if(!content)return <p role={error?'alert':'status'}>{error||'Chargement de la page générale…'} {error&&<button type="button" className="link" onClick={()=>Retry(v=>v+1)}>Réessayer</button>}</p>
 return <form onSubmit={async e=>{e.preventDefault();B(true);E('');M('');try{if(!db)throw Error('Supabase non configuré');const id=youtubeId(url);const {error}=await db.rpc('admin_save_site_home',{p_title:content.title,p_body:content.body,p_youtube_id:id});if(error)throw error;await onSaved();M('Page générale enregistrée.')}catch(e){E(e instanceof Error?e.message:typeof e==='object'&&e&&'message' in e?String(e.message):String(e))}finally{B(false)}}}><h3>Page d’accueil générale</h3><p>Ce contenu est public, même sans compte. Ne publie pas d’informations privées.</p><label>Titre<input required maxLength={120} value={content.title} onChange={e=>C({...content,title:e.target.value})}/></label><label>Texte de présentation<textarea rows={8} maxLength={12000} value={content.body} onChange={e=>C({...content,body:e.target.value})}/></label><label>Lien YouTube (facultatif)<input value={url} onChange={e=>U(e.target.value)} placeholder="https://www.youtube.com/watch?v=…"/></label><button disabled={busy}>Enregistrer la page</button>{message&&<p role="status" className="notice">{message}</p>}{error&&<p role="alert" className="admin-error">{error}</p>}</form>
}
