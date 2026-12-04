'use client';
import Link from 'next/link';
import {useEffect,useState} from 'react';
import {supabase} from '../../lib/supabase';
import {getMyReferral,referralLink,type ReferralStats} from '../../lib/referral';

const statusLabel:Record<string,string>={pending:'En attente du 1er achat',rewarded:'+50 crédits gagnés',capped:'Plafond atteint'};

export default function Parrainage(){
 const [state,setState]=useState<'loading'|'guest'|'ready'|'unavailable'>('loading');
 const [stats,setStats]=useState<ReferralStats|null>(null);
 const [copied,setCopied]=useState('');

 useEffect(()=>{(async()=>{
  const {data:{user}}=await supabase.auth.getUser();
  if(!user){setState('guest');return}
  const s=await getMyReferral();
  if(!s){setState('unavailable');return}
  setStats(s);setState('ready');
 })()},[]);

 const reward=stats?.settings.referrer_reward??50,bonus=stats?.settings.referred_bonus??20,max=stats?.settings.max_rewarded??20;
 const link=stats?referralLink(stats.code):'';
 const message=`Je retouche mes photos avec NovaPhoto AI. Inscris-toi avec mon lien et reçois ${bonus} crédits offerts en plus : ${link}`;

 async function copy(text:string,what:string){
  try{await navigator.clipboard.writeText(text)}catch{const t=document.createElement('textarea');t.value=text;document.body.appendChild(t);t.select();document.execCommand('copy');t.remove()}
  setCopied(what);setTimeout(()=>setCopied(''),2200);
 }
 async function share(){
  if(navigator.share){try{await navigator.share({title:'NovaPhoto AI',text:message,url:link});return}catch{}}
  copy(message,'message');
 }

 return <main className="page-shell referral-page">
  <div className="page-head"><div><Link href="/dashboard">← Mon espace</Link><div className="eyebrow" style={{marginTop:18}}>PARRAINAGE</div><h1>Invitez vos amis, gagnez des crédits</h1><p className="ref-lead">Chaque ami qui s’inscrit avec votre lien reçoit <b>{bonus} crédits offerts</b>. Dès son premier achat, vous recevez <b>{reward} crédits</b>.</p></div></div>

  <div className="ref-steps">
   <article className="stat-card"><span>1</span><h3>Partagez votre lien</h3><p>Envoyez-le sur WhatsApp, Facebook, TikTok ou par message.</p></article>
   <article className="stat-card"><span>2</span><h3>Votre ami s’inscrit</h3><p>Il reçoit {bonus} crédits bonus en plus de ses 20 crédits gratuits.</p></article>
   <article className="stat-card"><span>3</span><h3>Vous gagnez {reward} crédits</h3><p>Dès son premier achat de crédits ou d’abonnement.</p></article>
  </div>

  {state==='loading'&&<p style={{color:'#9299ad'}}>Chargement…</p>}

  {state==='guest'&&<section className="stat-card ref-box"><h2>Connectez-vous pour obtenir votre lien</h2><p>Votre lien de parrainage personnel apparaît ici une fois connecté.</p><Link href="/login"><button className="primary">Se connecter ou créer un compte</button></Link></section>}

  {state==='unavailable'&&<section className="stat-card ref-box"><h2>Le parrainage arrive très bientôt</h2><p>Votre lien personnel sera disponible ici dans quelques instants. Revenez un peu plus tard.</p></section>}

  {state==='ready'&&stats&&<>
   <section className="stat-card ref-box">
    <div className="eyebrow">VOTRE LIEN PERSONNEL</div>
    <div className="ref-link-row"><input readOnly value={link} onFocus={e=>e.currentTarget.select()} aria-label="Votre lien de parrainage"/><button className="primary" onClick={()=>copy(link,'link')}>{copied==='link'?'✓ Copié':'Copier le lien'}</button></div>
    <div className="ref-share">
     <a className="ref-btn whatsapp" href={'https://wa.me/?text='+encodeURIComponent(message)} target="_blank" rel="noopener noreferrer">WhatsApp</a>
     <a className="ref-btn facebook" href={'https://www.facebook.com/sharer/sharer.php?u='+encodeURIComponent(link)} target="_blank" rel="noopener noreferrer">Facebook</a>
     <button className="ref-btn" onClick={share}>{copied==='message'?'✓ Message copié':'Partager…'}</button>
     <span className="ref-code">Code : <b>{stats.code}</b></span>
    </div>
   </section>

   <div className="stat-grid">
    <article className="stat-card"><h3>{stats.invited}</h3><p>Amis inscrits</p></article>
    <article className="stat-card"><h3>{stats.rewarded}<small> / {max}</small></h3><p>Parrainages récompensés</p></article>
    <article className="stat-card"><h3>{stats.credits_earned}</h3><p>Crédits gagnés</p></article>
   </div>

   <section style={{marginTop:30}}>
    <div className="eyebrow">VOS FILLEULS</div>
    {!stats.referrals.length?<p style={{color:'#9299ad'}}>Personne ne s’est encore inscrit avec votre lien. Partagez-le pour commencer à gagner des crédits.</p>:
    <div className="ref-list">{stats.referrals.map((r,i)=><div className="ref-row" key={i}><span>{r.email}</span><small>{new Date(r.created_at).toLocaleDateString('fr-FR')}</small><b className={'ref-status '+r.status}>{statusLabel[r.status]||r.status}</b></div>)}</div>}
   </section>
  </>}

  <section className="ref-rules">
   <h3>Règles du parrainage</h3>
   <ul>
    <li>Le filleul doit être un nouveau client : son compte doit avoir été créé via votre lien il y a moins de {stats?.settings.claim_window_days??7} jours.</li>
    <li>Le filleul reçoit {bonus} crédits bonus une seule fois, à l’inscription.</li>
    <li>Le parrain reçoit {reward} crédits au premier achat de crédits ou d’abonnement de chaque filleul.</li>
    <li>Jusqu’à {max} filleuls récompensés par compte. Se parrainer soi-même ou créer de faux comptes est interdit.</li>
    <li>Les crédits de parrainage n’ont pas de valeur monétaire et ne sont pas remboursables. Voir les <Link href="/terms">CGU / CGV</Link>.</li>
   </ul>
  </section>
 </main>
}
