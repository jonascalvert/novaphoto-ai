// Digital Asset Links: proves the Play Store app (com.novaphoto.ai) belongs to this site,
// so the app opens full screen without the browser address bar.
const links=[{
 relation:['delegate_permission/common.handle_all_urls'],
 target:{
  namespace:'android_app',
  package_name:'com.novaphoto.ai',
  sha256_cert_fingerprints:['A8:68:EC:4F:87:AB:88:7F:CE:87:5A:58:B0:64:79:85:CC:D9:F5:6E:93:D8:71:2F:63:5B:DF:06:0B:17:A6:3C'],
 },
}];

export const dynamic='force-static';

export function GET(){
 return Response.json(links,{headers:{'Cache-Control':'public, max-age=3600'}});
}
