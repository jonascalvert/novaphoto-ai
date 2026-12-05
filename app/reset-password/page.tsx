'use client';
import Link from 'next/link';
import {FormEvent,useEffect,useState} from 'react';
import {supabase} from '../../lib/supabase';

export default function ResetPassword(){
 const [ready,setReady]=useState(false),[checking,setChecking]=useState(true),[password,setPassword]=useState(''),[confirm,setConfirm]=useState(''),[msg,setMsg]=useState(''),[loading,setLoading]=useState(false),[done,setDone]=useState(false);
 useEffect(()=>{
  const p=new URLSearchParams(location.hash.slice(1)),q=new URLSearchParams(location.search);
  const err=p.get('error_description')||q.get('error_description');
  if(err){setMsg('Ce lien n’est plus valide. Demandez un nouveau lien depuis la page de connexion.');setChecking(false);return}
  const {data:l}=supabase.auth.onAuthStateChange((e,s)=>{if(s&&(e==='PASSWORD_RECOVERY'||e==='SIGNED_IN')){setReady(true);setChecking(false)}});
  supabase.auth.getSession().then(({data})=>{if(data.session)setReady(true);setChecking(false)});
  return()=>l.subscription.unsubscribe();
 },[]);
 async function submit(e:FormEvent){
  e.preventDefault();setMsg('');
  if(password.length<6)return setMsg('Le mot de passe doit contenir au moins 6 caractères.');
  if(password!==confirm)return setMsg('Les deux mots de passe ne correspondent pas.');
  setLoading(true);const {error}=await supabase.auth.updateUser({password});setLoading(false);
  if(error)return setMsg(/different from the old/i.test(error.message)?'Choisissez un mot de passe différent de l’ancien.':'Impossible de changer le mot de passe : '+error.message);
  setDone(true);setTimeout(()=>{location.href='/dashboard'},1500);
 }
 return <main className="auth-shell"><section className="auth-card"><Link href="/" className="auth-logo">✦ NovaPhoto <span>AI</span></Link><div className="eyebrow">ESPACE CLIENT SÉCURISÉ</div><h1>Nouveau mot de passe</h1>
 {done?<p>Mot de passe modifié. Redirection vers votre espace…</p>
 :checking?<p>Vérification du lien…</p>
 :ready?<><p>Choisissez votre nouveau mot de passe.</p><form onSubmit={submit} style={{display:'grid',gap:13}}><input type="password" placeholder="Nouveau mot de passe" minLength={6} value={password} onChange={e=>setPassword(e.target.value)} required autoComplete="new-password"/><input type="password" placeholder="Confirmer le mot de passe" minLength={6} value={confirm} onChange={e=>setConfirm(e.target.value)} required autoComplete="new-password"/><button className="primary" disabled={loading}>{loading?'Enregistrement…':'Enregistrer le mot de passe'}</button></form></>
 :<p>{msg||'Ce lien n’est plus valide. Demandez un nouveau lien depuis la page de connexion.'}</p>}
 {msg&&ready&&!done&&<div className="auth-msg">{msg}</div>}
 <Link href="/login" className="auth-switch" style={{display:'block',textAlign:'center'}}>Retour à la connexion</Link></section></main>;
}
