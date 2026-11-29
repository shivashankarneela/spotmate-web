import {createClient} from 'npm:@supabase/supabase-js@2.49.8';

const url = Deno.env.get('SUPABASE_URL')!;
const options = {auth:{persistSession:false,autoRefreshToken:false}};
const admin = createClient(url, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, options);
const headers = {'Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'apikey, authorization, content-type, x-client-info','Access-Control-Allow-Methods':'POST, OPTIONS','Cache-Control':'no-store'};
const reply = (body: object, status=200) => Response.json(body,{status,headers});
const denied = () => reply({ok:false});
Deno.serve(async req => {
  if(req.method==='OPTIONS') return new Response(null,{headers});
  if(req.method!=='POST') return reply({},405);
  try {
    const data = await req.json();
    const auth = createClient(url,Deno.env.get('SUPABASE_ANON_KEY')!,options).auth;
    if(data.mode==='password'){
      if(typeof data.handle!=='string'||data.handle.length>100||typeof data.password!=='string'||data.password.length>1024) return denied();
      const {data:email,error} = await admin.rpc('orbyx_recovery_email',{handle:data.handle});
      if(error) return reply({},503);
      const result = await auth.signInWithPassword({email:email||'unknown@invalid.invalid',password:data.password});
      return email && result.data.session ? reply({refresh:result.data.session.refresh_token}) : denied();
    }
    if(!/^[0-9]{6}$/.test(data.pin)||typeof data.device!=='string'||!/^[a-f0-9]{64}$/.test(data.device)) return denied();
    const digest = Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(data.device))), b=>b.toString(16).padStart(2,'0')).join('');
    const {data:id,error} = await admin.rpc('verify_orbyx_device',{device_digest:digest,entered_key:data.pin});
    if(error) return reply({},503);
    if(!id) return denied();
    const {data:{user}} = await admin.auth.admin.getUserById(id);
    if(!user?.email || !user.email_confirmed_at || user.factors?.some(f=>f.status==='verified')) return denied();
    const link = await admin.auth.admin.generateLink({type:'magiclink',email:user.email});
    if(link.data?.user?.id!==id || !link.data.properties?.hashed_token) return denied();
    const result = await auth.verifyOtp({type:'magiclink', token_hash:link.data.properties.hashed_token});
    return result.data.user?.id===id && result.data.session ? reply({refresh:result.data.session.refresh_token}) : denied();
  } catch {return reply({},503);}
});
