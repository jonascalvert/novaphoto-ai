'use client';
import {useEffect} from 'react';

// Registers the service worker so the site installs as an app (PWA / Play Store TWA).
export default function SwRegister(){
 useEffect(()=>{
  if('serviceWorker' in navigator)navigator.serviceWorker.register('/sw.js').catch(()=>{});
 },[]);
 return null;
}
