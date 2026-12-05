import './globals.css';
import RefCapture from './ref-capture';
import SwRegister from './sw-register';
const siteUrl='https://novaphoto-ai.webflow.io';
const title='NovaPhoto AI — Retouche photo par IA, des photos pro en un clic';
const description='Améliorez vos photos avec l’IA : portrait naturel, upscale 4K, suppression d’arrière-plan, fichier prêt pour t-shirt et retouche manuelle. 20 crédits offerts à l’inscription.';
export const metadata={
 metadataBase:new URL(siteUrl),
 title:{default:title,template:'%s · NovaPhoto AI'},
 description,
 applicationName:'NovaPhoto AI',
 keywords:['retouche photo IA','amélioration photo','upscale 4K','supprimer arrière-plan','PNG transparent','photo t-shirt','retouche portrait','NovaPhoto AI'],
 icons:{icon:'/icon.svg',shortcut:'/icon.svg',apple:'/icons/apple-touch-icon.png'},
 appleWebApp:{capable:true,title:'NovaPhoto',statusBarStyle:'black-translucent'},
 alternates:{canonical:'/'},
 openGraph:{title,description,url:siteUrl,siteName:'NovaPhoto AI',locale:'fr_FR',type:'website',images:[{url:'/og-image.jpg',width:1200,height:628,alt:'NovaPhoto AI — des photos pro en un seul clic'}]},
 twitter:{card:'summary_large_image',title,description,images:['/og-image.jpg']},
 robots:{index:true,follow:true},
};
export const viewport={themeColor:'#070914'};
export default function RootLayout({children}:{children:React.ReactNode}){return <html lang="fr"><body><RefCapture/><SwRegister/>{children}</body></html>}
