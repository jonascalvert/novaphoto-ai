import type {MetadataRoute} from 'next';

export default function manifest():MetadataRoute.Manifest{
 return {
  id:'/',
  name:'NovaPhoto AI — Retouche photo par IA',
  short_name:'NovaPhoto',
  description:'Améliorez vos photos avec l’IA : portrait naturel, upscale 4K, suppression d’arrière-plan et retouche manuelle.',
  start_url:'/',
  scope:'/',
  display:'standalone',
  orientation:'portrait',
  background_color:'#070914',
  theme_color:'#070914',
  lang:'fr',
  categories:['photo','productivity'],
  icons:[
   {src:'/icons/icon-192.png',sizes:'192x192',type:'image/png',purpose:'any'},
   {src:'/icons/icon-512.png',sizes:'512x512',type:'image/png',purpose:'any'},
   {src:'/icons/maskable-192.png',sizes:'192x192',type:'image/png',purpose:'maskable'},
   {src:'/icons/maskable-512.png',sizes:'512x512',type:'image/png',purpose:'maskable'}
  ]
 };
}
