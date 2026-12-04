import {supabase} from './supabase';

const KEY='novaphoto_ref';
const MAX_AGE=30*24*60*60*1000;
const FINAL_REASONS=['INVALID_CODE','SELF','TOO_LATE','ALREADY_REFERRED','ALREADY_CUSTOMER'];

export type ReferralStats={
 ok:boolean;code:string;invited:number;pending:number;rewarded:number;credits_earned:number;
 settings:{referrer_reward:number;referred_bonus:number;max_rewarded:number;claim_window_days:number};
 referrals:{email:string;status:'pending'|'rewarded'|'capped';created_at:string}[];
};

export function captureReferral(){
 try{
  const code=new URLSearchParams(location.search).get('ref');
  if(code&&/^[A-Za-z0-9]{4,12}$/.test(code))localStorage.setItem(KEY,JSON.stringify({code:code.toUpperCase(),at:Date.now()}));
 }catch{}
}

export function pendingReferral():string|null{
 try{
  const raw=localStorage.getItem(KEY);if(!raw)return null;
  const v=JSON.parse(raw);
  if(!v?.code||Date.now()-Number(v.at||0)>MAX_AGE){localStorage.removeItem(KEY);return null}
  return String(v.code);
 }catch{return null}
}

function clearReferral(){try{localStorage.removeItem(KEY)}catch{}}

let applying:Promise<{bonus:number;credits:number}|null>|null=null;

// Applique le code d'invitation après l'inscription. Renvoie le bonus si le parrainage vient d'être validé.
export function applyPendingReferral(){
 if(applying)return applying;
 applying=(async()=>{
  const code=pendingReferral();if(!code)return null;
  const {data,error}=await supabase.rpc('claim_referral',{p_code:code});
  if(error||!data)return null;
  if(data.ok){clearReferral();return {bonus:Number(data.bonus)||0,credits:Number(data.credits)||0}}
  if(FINAL_REASONS.includes(data.reason))clearReferral();
  return null;
 })().finally(()=>{applying=null});
 return applying;
}

export async function getMyReferral():Promise<ReferralStats|null>{
 const {data,error}=await supabase.rpc('get_my_referral');
 if(error||!data?.ok)return null;
 return data as ReferralStats;
}

export function referralLink(code:string){
 return (typeof location!=='undefined'?location.origin:'https://novaphoto-ai.webflow.io')+'/?ref='+encodeURIComponent(code);
}
